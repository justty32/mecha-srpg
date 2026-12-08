extends RefCounted
const Result = preload("res://game/core/result.gd")
const Num = preload("res://game/core/numexpr.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const OPS_REF_ROOTS := ["campaign", "rift", "faction", "person", "mech", "place", "calendar", "debt", "ledger", "inventory", "ship", "restraint", "contract", "flags", "operation", "relation", "targetFaction"]
const GRADES := ["D", "C", "B", "A", "S", "SS", "SSS"]

static func ops_eval_ctx(s: Dictionary, ctx: Dictionary, scope: Dictionary = {}) -> Dictionary:
	scope = normalized_scope(scope)
	var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(cal):
		return cal
	var rift: Variant = s.rifts.get(scope.get("rift", "")); var faction: Variant = s.factions.get(scope.get("faction", ""))
	var person: Variant = s.roster.persons.get(scope.get("person", "")); var mech: Variant = s.mechs.get(scope.get("mech", ""))
	var place: Variant = scope.get("place", scope.get("node"))
	if place == null:
		var here: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
		if not Result.is_ok(here):
			return here
		place = here.value
	var node: Variant = s.places.get(place if place != null else "")
	var debt: float = s.ledger.balances.debt; var principal := 0.0
	for e in s.ledger.entries:
		if e.account == "debt":
			principal = float(e.delta); break
	var days: int = cal.value.daysPerMonth
	for day in cal.value.spring:
		var offset: int = posmod(int(day) - int(s.clock.dom), int(cal.value.daysPerMonth))
		days = mini(days, offset if offset != 0 else int(cal.value.daysPerMonth))
	var rel: Variant = null
	if scope.get("faction") and scope.get("targetFaction"):
		rel = load("res://game/ops/war/relations.gd").relation(s, scope.faction, scope.targetFaction)
	var calendar: Dictionary = s.clock.duplicate(); calendar["daysPerMonth"] = cal.value.daysPerMonth; calendar["daysToNextSpring"] = days
	var restraint: Dictionary = s.restraint.duplicate()
	var free := 0; var wear := 0.0
	for id in s.restraint.slots:
		if id == null:
			free += 1
	for b in s.restraint.beasts.values():
		wear = maxf(wear, float(b.wear))
	restraint["freeSlots"] = free; restraint["beastCount"] = s.restraint.beasts.size(); restraint["beastWear"] = wear
	var roots := {"operation": s.get("operations", {}).get(scope.get("operation", "")), "relation": rel, "targetFaction": s.factions.get(scope.get("targetFaction", "")), "campaign": s, "calendar": calendar, "debt": {"balance": debt, "principal": principal, "ratio": debt / principal if principal > 0 else 0}, "ledger": s.ledger, "inventory": s.inventory, "ship": s.ship, "restraint": restraint, "flags": s.flags, "rift": null, "faction": null, "person": null, "mech": mech, "node": node, "place": node, "contract": s.contracts.get(scope.get("contract", ""))}
	if rift != null:
		roots["rift"] = rift.duplicate(); roots.rift["widthIndex"] = GRADES.find(rift.width) + 1
	if faction != null:
		var f: Dictionary = faction.duplicate()
		if faction.get("forces"):
			var forces: GDScript = load("res://game/ops/war/forces.gd")
			f["strength"] = forces.strength(faction.forces, forces.model_power(ctx)); f["supply"] = faction.forces.supply; f["operationCount"] = faction.get("ops", []).size()
		var nearby := 0
		var rifts: Array = s.rifts.keys(); rifts.sort()
		for id in rifts:
			var found := false
			for n in faction.territoryNow:
				var p := Places.require_place(s, ctx, n)
				if not Result.is_ok(p):
					return p
				var fp := Grid.footprint_of(p.value)
				if not Result.is_ok(fp):
					return fp
				for cell in fp.value:
					if s.maps.get(p.value.map, {}).get("blight", {}).get(Grid.cell_key(cell), {}).get("rift") == id:
						found = true
			if found:
				nearby += 1
		f["threatNearby"] = nearby; roots["faction"] = f
	if person != null:
		roots["person"] = person.duplicate(); roots.person["attrs"] = person.attrsBase; roots.person["mood"] = s.roster.employment.get(person.id, {}).get("mood", 0)
	var tags: Array = scope.get("tags", []).duplicate()
	if node != null:
		tags.append_array(node.flags)
		var p := Places.require_place(s, ctx, node.def)
		if not Result.is_ok(p):
			return p
		tags.append_array(p.value.tags)
	for pair in [[person, "person"], [mech, "frame"]]:
		if pair[0] == null:
			continue
		var d: Dictionary = ctx.db.require_def(pair[1], pair[0].def if pair[1] == "person" else pair[0].frame)
		if not Result.is_ok(d):
			return d
		tags.append_array(d.value.tags)
	var flags: Array = s.flags.keys(); flags.sort()
	for id in flags:
		if s.flags[id]:
			tags.append(id)
	if s.clock.get("stage"):
		tags.append("tide:%s" % s.clock.stage)
	var ref := Num.object_refs(roots)
	return Result.success({"ref": func(path: String) -> Dictionary:
		if path.get_slice(".", 0) not in OPS_REF_ROOTS:
			return Result.failure("未知營運 ref 根：%s" % path)
		if path.begins_with("flags."):
			return Result.success(s.flags.get(path.substr(6), 0))
		return ref.call(path),
		"hasTag": func(tag: String) -> bool: return tag in tags})

static func eval_ops_num(s: Dictionary, ctx: Dictionary, expr: Variant, scope: Dictionary = {}) -> Dictionary:
	if expr is int or expr is float:
		return Result.success(expr)
	var ev := ops_eval_ctx(s, ctx, scope)
	return Num.eval_num(expr, ev.value) if Result.is_ok(ev) else ev

static func eval_ops_cond(s: Dictionary, ctx: Dictionary, cond: Dictionary, scope: Dictionary = {}) -> Dictionary:
	if cond.size() == 1:
		if cond.get("all") is Array and cond.all.is_empty():
			return Result.success(true)
		if cond.get("any") is Array and cond.any.is_empty():
			return Result.success(false)
	var ev := ops_eval_ctx(s, ctx, scope)
	return Num.eval_cond(cond, ev.value) if Result.is_ok(ev) else ev

static func normalized_scope(scope: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in scope:
		if not Undefined.is_undefined(scope[key]): result[key] = scope[key]
	return result
