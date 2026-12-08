extends RefCounted
const JsValue = preload("res://game/core/js_value.gd")
const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const E = preload("res://game/ops/world/encounter.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Move = preload("res://game/ops/world/move.gd")
const Places = preload("res://game/ops/world/places.gd")
const Blight = preload("res://game/ops/world/blight.gd")

static func _collation_37(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0

static func _begin_battle(s: Dictionary, ctx: Dictionary, actor: Dictionary, ambush: bool = false) -> Dictionary:
	var others: Array = []
	for a in s.actors.values():
		if a.id == actor.id: continue
		var contact := E.in_ship_contact(s, ctx, a)
		if not Result.is_ok(contact): return contact
		if contact.value: others.append(a)
	Collation.stable_sort(others, _collation_37)
	var place: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(place): return place
	s.ship.erase("path"); s.ship["mpCarry"] = 0
	var id := Ids.next_id(s, "sortie")
	if not Result.is_ok(id): return id
	var cloned := Clone.clone_value(s.ship.pos)
	if not Result.is_ok(cloned): return cloned
	var battle := {"id": id.value, "day": s.clock.day, "trigger": "ambush" if ambush else "intercept", "loc": cloned.value, "actors": [actor.id] + others.map(func(a: Dictionary) -> String: return a.id), "ambush": ambush, "units": [], "supplies": {"airstrikeTickets": 0, "restraintRounds": 0, "shipOverhead": s.ship.hull.cur > 0}, "injected": []}
	if place.value != null: battle["place"] = place.value
	if actor.get("swarm"): battle["rift"] = actor.swarm.rift
	s["pendingBattle"] = battle
	var helpless := E.settle_helpless_encounter(s, ctx)
	if not Result.is_ok(helpless): return helpless
	if not helpless.value:
		var event: Dictionary = ctx.emit.call("Intercepted", {"actor": actor.id, "sortie": id.value, "ambush": 1 if ambush else 0})
		if not Result.is_ok(event): return event
	return Result.success(null)

static func _escape_contact(s: Dictionary, ctx: Dictionary, actor: Dictionary) -> Dictionary:
	var map := Grid.grid_of(ctx.world, s.ship.pos.map)
	if not Result.is_ok(map): return map
	var moving := Move.ship_mover(s, ctx)
	if not Result.is_ok(moving): return moving
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	var origin: Dictionary = s.ship.pos.cell.duplicate(); var costs: Array = []
	for t in map.value.terrains:
		var c: Variant = t.airCost if moving.value.layer == "air" else t.groundCost
		if c != null and c > 0: costs.append(c)
	var radius: float = floor(moving.value.mp / costs.min()) if not costs.is_empty() else 0
	var loc: GDScript = load("res://game/ops/war/loc.gd")
	var candidates: Array = []; var depths: Dictionary = {}
	for c in Grid.cells_within(map.value, origin, radius):
		if Grid.chebyshev(c, actor.pos.cell) <= maxf(E.actor_contact(ctx, actor), rules.value.grid.contact[moving.value.layer]): continue
		var at: Dictionary = loc.loc_at(ctx, map.value.id, c)
		if not Result.is_ok(at): return at
		var b := Blight.blight_at(s, ctx, at.value)
		if not Result.is_ok(b): return b
		depths[Grid.cell_key(c)] = b.value; candidates.append(c)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: int = 1 if depths[Grid.cell_key(a)] != null else 0; var db: int = 1 if depths[Grid.cell_key(b)] != null else 0
		if da != db: return da < db
		da = Grid.chebyshev(a, origin); db = Grid.chebyshev(b, origin)
		return da < db or da == db and (a.y < b.y or a.y == b.y and a.x < b.x))
	var cost := Move.cost_at(s, ctx, map.value.id)
	if not Result.is_ok(cost): return cost
	for cell in candidates:
		var path := Grid.find_path(map.value, origin, cell, moving.value, cost.value)
		if not Result.is_ok(path): return path
		if path.value == null or path.value.cost > moving.value.mp: continue
		for step in path.value.cells:
			var at: Dictionary = loc.loc_at(ctx, map.value.id, step)
			if not Result.is_ok(at): return at
			s.ship["pos"] = at.value; Move.record_ship_movement(s)
			var checked := E.check_actor_contacts(s, ctx)
			if not Result.is_ok(checked): return checked
			if s.get("pendingEncounter") or s.flags.get("lastPlunderDay") == s.clock.day: break
		return Result.success(null)
	return Result.success(null)

static func choose(s: Dictionary, ctx: Dictionary, choice: Variant) -> Dictionary:
	var pending: Variant = s.get("pendingEncounter"); var actor: Variant = s.actors.get(pending.actor) if pending != null else null
	if pending == null or actor == null or not (choice is int or choice is float) or floor(float(choice)) != choice or choice < 1 or choice > 4: return {"ok": false, "error": "invalid-choice"}
	var helpless := E.settle_helpless_encounter(s, ctx)
	if not Result.is_ok(helpless): return helpless
	if helpless.value: return {"ok": true}
	var options := E.encounter_options(s, ctx)
	if not Result.is_ok(options): return options
	if options.value[int(choice) - 1].get("disabled"): return {"ok": false, "error": "choice-disabled"}
	s.erase("pendingEncounter")
	if JsValue.includes([1, 2], choice):
		var moving := Move.ship_mover(s, ctx)
		if not Result.is_ok(moving): return moving
		if choice == 1:
			var rules := Places.world_rules(ctx)
			if not Result.is_ok(rules): return rules
			var spent := Move.spend_fuel(s, ctx, 0 if s.ship.hull.cur <= 0 else rules.value.travel.fuelPerDay * 2)
			if not Result.is_ok(spent): return spent
		var success := E.speed_check(s, ctx, moving.value.mp, actor.mp)
		if not Result.is_ok(success): return success
		if choice == 1 and not success.value or choice == 2 and success.value:
			var battle := _begin_battle(s, ctx, actor, choice == 1)
			if not Result.is_ok(battle): return battle
		elif choice == 1:
			s.ship.erase("path"); s.ship["mpCarry"] = 0; s.ship["drifting"] = true; s["pendingTicks"] = 0
			var escaped := _escape_contact(s, ctx, actor)
			if not Result.is_ok(escaped): return escaped
			var e: Dictionary = ctx.emit.call("Evaded", {"actor": actor.id, "loc": s.ship.pos})
			return {"ok": true, "days": 1} if Result.is_ok(e) else e
		else:
			var map := Grid.grid_of(ctx.world, actor.pos.map)
			if not Result.is_ok(map): return map
			for i in 2:
				var cells: Array = []
				for c in Grid.neighbors(map.value, actor.pos.cell):
					var cost := Grid.step_cost(map.value, {"layer": actor.get("layer", "ground"), "mp": actor.mp}, actor.pos.cell, c)
					if not Result.is_ok(cost): return cost
					if cost.value == null: continue
					var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, map.value.id, c)
					if not Result.is_ok(at): return at
					var b := Blight.blight_at(s, ctx, at.value)
					if not Result.is_ok(b): return b
					if actor.get("layer") == "air" or b.value == null or b.value.depth not in ["deep", "core"]: cells.append(c)
				cells.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
					var da := Grid.chebyshev(a, s.ship.pos.cell); var db := Grid.chebyshev(b, s.ship.pos.cell)
					return da > db or da == db and (a.y < b.y or a.y == b.y and a.x < b.x))
				if not cells.is_empty():
					var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, map.value.id, cells[0])
					if not Result.is_ok(at): return at
					actor["pos"] = at.value
			actor.erase("path")
			var e: Dictionary = ctx.emit.call("Evaded", {"actor": actor.id, "by": "actor", "loc": actor.pos})
			if not Result.is_ok(e): return e
	elif choice == 3:
		var def: Dictionary = ctx.world.require_def("actor", actor.get("def", "actor/%s" % actor.kind))
		if not Result.is_ok(def): return def
		var cloned := Clone.clone_value(def.value.parley)
		if not Result.is_ok(cloned): return cloned
		s.pendingChoices.append({"text": "對方接通了通訊，等待你的答覆。", "choices": cloned.value, "faction": actor.faction})
	else:
		var battle := _begin_battle(s, ctx, actor)
		if not Result.is_ok(battle): return battle
	return {"ok": true}
