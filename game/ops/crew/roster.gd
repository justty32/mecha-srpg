extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Shared = preload("res://game/ops/crew/shared.gd")

static func leave(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	if not s.roster.persons.has(id): return Result.success(null)
	Shared.detach(s, id)
	s.inventory["components"] = s.inventory.components.filter(func(c: Dictionary) -> bool: return c.get("boundTo") != id)
	var rooms: Array = s.ship.rooms.keys(); rooms.sort()
	for room: String in rooms: s.ship.rooms[room]["persons"] = s.ship.rooms[room].persons.filter(func(p: String) -> bool: return p != id)
	s.roster.persons.erase(id); s.roster.employment.erase(id)
	var rt: Variant = Shared.peek_crew(s)
	if rt != null: rt.rentals.erase(id); rt.companions.erase(id)
	var emitted: Dictionary = ctx.emit.call("Left", {"person": id})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func register_death(s: Dictionary, ctx: Dictionary, id: String, cause: String) -> Dictionary:
	if not s.roster.persons.has(id): return Result.success(null)
	for d: Dictionary in s.roster.dead:
		if d.person == id: return Result.success(null)
	s.roster.dead.append({"person": id, "day": s.clock.day, "cause": cause})
	var rt: Variant = Shared.peek_crew(s)
	var mechs: Array = rt.bonds.keys() if rt != null else []; mechs.sort()
	for mech: String in mechs:
		if rt.bonds[mech].person != id: continue
		if not s.hangar.dormant.has(mech): s.hangar.dormant.append(mech)
		s.flags["grudge:" + mech] = 1; s.mechs[mech]["controlMode"] = "none"; rt.bonds.erase(mech)
	Shared.detach(s, id)
	var keys: Array = s.roster.employment.keys(); keys.sort()
	for key: String in keys:
		if key != id: Shared.mood(s, key, -1)
	keys = s.ship.rooms.keys(); keys.sort()
	for room: String in keys: s.ship.rooms[room]["persons"] = s.ship.rooms[room].persons.filter(func(p: String) -> bool: return p != id)
	s.roster.persons.erase(id); s.roster.employment.erase(id)
	if rt != null: rt.rentals.erase(id); rt.companions.erase(id)
	var emitted: Dictionary = ctx.emit.call("Died", {"person": id, "cause": cause})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func prepare_growth(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var p: Dictionary = s.roster.persons[id]
	var def: Dictionary = ctx.db.require_def("person", p.def)
	if not Result.is_ok(def): return def
	if not def.value.growth.has("xpCurve") or s.get("crew", {}).get("growth", {}).has(id): return Result.success(null)
	var curve: Dictionary = ctx.db.require_def("curve", def.value.growth.xpCurve)
	if not Result.is_ok(curve): return curve
	var rolls: Dictionary = {}
	var attrs: Array = def.value.growth.levelDice.keys(); attrs.sort()
	for attr: String in attrs:
		var dice: Array = def.value.growth.levelDice[attr]
		rolls[attr] = []
		for _point: Variant in curve.value.points:
			if dice.is_empty(): rolls[attr].append(0)
			else:
				var draw: Dictionary = Rng.next_int(s.rng, dice.size())
				if not Result.is_ok(draw): return draw
				rolls[attr].append(dice[draw.value])
	Shared.crew(s).growth[id] = rolls
	return Result.success(null)

static func roster_return(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var ids: Array = s.roster.persons.keys(); ids.sort()
	for id: String in ids:
		var p: Dictionary = s.roster.persons[id]
		var def: Dictionary = ctx.db.require_def("person", p.def)
		if not Result.is_ok(def): return def
		if p.pools.has("hp") and p.pools.hp.cur <= 0:
			var died: Dictionary = register_death(s, ctx, id, "battle")
			if not Result.is_ok(died): return died
			continue
		if not def.value.growth.has("xpCurve"): continue
		var prepared: Dictionary = prepare_growth(s, ctx, id)
		if not Result.is_ok(prepared): return prepared
		var curve: Dictionary = ctx.db.require_def("curve", def.value.growth.xpCurve)
		if not Result.is_ok(curve): return curve
		while p.level < curve.value.points.size() and p.xp >= curve.value.points[p.level]:
			var growth: Dictionary = Shared.crew(s).growth[id]
			var attrs: Array = growth.keys(); attrs.sort()
			for attr: String in attrs: p.attrsBase[attr] = p.attrsBase.get(attr, 0) + (growth[attr][p.level] if p.level < growth[attr].size() else 0)
			p["level"] += 1
			if def.value.growth.perkPointsAt.has(p.level): Shared.crew(s).perkPoints[id] = Shared.crew(s).perkPoints.get(id, 0) + 1
			var emitted: Dictionary = ctx.emit.call("Levelled", {"person": id, "level": p.level})
			if not Result.is_ok(emitted): return emitted
	return Result.success(null)

static func roster_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if s.clock.phase != "neap": return Result.success(null)
	var ids: Array = s.roster.employment.keys(); ids.sort()
	for id: String in ids:
		if s.roster.employment[id].mood > -3: continue
		var bound: bool = false
		for bond: Dictionary in s.get("crew", {}).get("bonds", {}).values():
			if bond.person == id: bound = true; break
		if bound: continue
		var cfg: Dictionary = Shared.rules(ctx)
		if not Result.is_ok(cfg): return cfg
		if Rng.chance(s.rng, cfg.value.leaveChance):
			var left: Dictionary = leave(s, ctx, id)
			if not Result.is_ok(left): return left
	return Result.success(null)

static func apply_person_trait(s: Dictionary, ctx: Dictionary, person: String, effect: String) -> Dictionary:
	return load("res://game/ops/content/opseffect.gd").apply_ops_effect(s, ctx, {"applyEffect": {"target": "person", "id": person, "effect": effect}}, {"person": person})
