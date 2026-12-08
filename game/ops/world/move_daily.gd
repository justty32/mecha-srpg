extends RefCounted
const JsValue = preload("res://game/core/js_value.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Move = preload("res://game/ops/world/move.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")

static func _wild_encounter(s: Dictionary, ctx: Dictionary, depth: String, rift: String) -> Dictionary:
	var docked := Move.is_safely_docked(s, ctx)
	if not Result.is_ok(docked):
		return docked
	if docked.value or s.log.any(func(e: Dictionary) -> bool: return e.type == "CampaignEnd") or s.get("pendingEncounter") or depth == "" or rift == "" or s.flags.get("blightEncounterDay") == s.clock.day:
		return Result.success(null)
	s.flags["blightEncounterDay"] = s.clock.day
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	if Rng.next_float(s.rng) >= rules.value.grid.blightEncounter[depth]:
		return Result.success(null)
	var source: Variant = s.rifts.get(rift); var family: Variant = null
	if source != null:
		family = ctx.world.get_def("rift", source.family)
		if family == null:
			for f in ctx.world.all("rift"):
				if f.family == source.family:
					family = f; break
	var cloned := Clone.clone_value(s.ship.pos)
	if not Result.is_ok(cloned): return cloned
	var input := {"kind": "swarm", "at": cloned.value, "flags": ["temporary"]}
	if source != null:
		input["swarm"] = {"rift": rift, "family": family.family if family != null else source.family, "grades": family.gradeByWidth.get(source.width, [source.width]) if family != null else [source.width]}
	var actor: Dictionary = load("res://game/ops/world/actors.gd").spawn_actor(s, ctx, input)
	if not Result.is_ok(actor):
		return actor
	if actor.value != null:
		actor.value["temporary"] = true; actor.value["expires"] = s.clock.day + 1
		return load("res://game/ops/world/encounter.gd").check_actor_contacts(s, ctx, actor.value.id)
	return Result.success(null)

static func run(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if s.get("pendingEncounter") or s.get("pendingBattle") or not s.pendingChoices.is_empty() or not s.ship.get("path"):
		return Result.success(null)
	var path: Dictionary = s.ship.path; var encounters: GDScript = load("res://game/ops/world/encounter.gd"); var loc: GDScript = load("res://game/ops/war/loc.gd")
	if path.to.has("actor"):
		var actor: Variant = s.actors.get(path.to.actor)
		if actor == null:
			Move.stop(s); return _emit(ctx, "TravelBlocked", {"reason": "unknown-actor"})
		var contacts: Dictionary = encounters.check_actor_contacts(s, ctx, actor.id)
		if not Result.is_ok(contacts):
			return contacts
		if s.get("pendingEncounter") or not s.ship.get("path"):
			return Result.success(null)
		var current := Move.shortest_path(s, ctx, s.ship.pos, actor.pos)
		if not Result.is_ok(current):
			return current
		if current.value == null:
			Move.stop(s); return _emit(ctx, "TravelBlocked", {"reason": "no-route"})
		path["legs"] = current.value.legs; path["cells"] = current.value.legs[0].cells if not current.value.legs.is_empty() else []; s["pendingTicks"] = current.value.days
	if path.legs.is_empty():
		return Move.arrived(s, ctx)
	var leg: Dictionary = path.legs[0]; path["cells"] = leg.cells
	if leg.cells.is_empty() and leg.get("lane"):
		return _lane(s, ctx, path, leg)
	var moving := Move.ship_mover(s, ctx)
	if not Result.is_ok(moving):
		return moving
	var map := Grid.grid_of(ctx.world, leg.map)
	if not Result.is_ok(map):
		return map
	var cost_for_cell := Move.cost_at(s, ctx, leg.map)
	if not Result.is_ok(cost_for_cell):
		return cost_for_cell
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var daily_fuel: float = 0 if s.ship.hull.cur <= 0 else rules.value.travel.fuelPerDay
	var mp: float = moving.value.mp + s.ship.mpCarry; var moved := false; var depth := ""; var rift := ""
	while not leg.cells.is_empty():
		var cell: Dictionary = leg.cells[0]
		var cost := Grid.step_cost(map.value, moving.value, s.ship.pos.cell, cell, cost_for_cell.value)
		if not Result.is_ok(cost):
			return cost
		if cost.value == null:
			Move.stop(s)
			var e := _emit(ctx, "TravelBlocked", {"loc": s.ship.pos})
			if not Result.is_ok(e):
				return e
			break
		if cost.value > mp:
			break
		var at: Dictionary = loc.loc_at(ctx, leg.map, cell)
		if not Result.is_ok(at):
			return at
		var b := Blight.blight_at(s, ctx, at.value)
		if not Result.is_ok(b):
			return b
		var fuel: float = daily_fuel * (2 if depth != "" and depth != "shallow" or b.value != null and b.value.depth != "shallow" else 1)
		if Move.available_fuel(s) < fuel:
			Move.stop(s); s.ship["drifting"] = true; break
		mp -= float(cost.value); s.ship["pos"] = at.value; leg.cells.pop_front(); moved = true; Move.record_ship_movement(s)
		while not path.via.is_empty() and path.via[0].map == s.ship.pos.map and Grid.cell_key(path.via[0].cell) == Grid.cell_key(cell):
			path.via.pop_front()
		if b.value != null and (depth == "" or rules.value.grid.blightEncounter[b.value.depth] > rules.value.grid.blightEncounter[depth]):
			depth = b.value.depth; rift = b.value.rift
		if path.legs.size() == 1 and path.via.is_empty() and path.to.has("place"):
			var here: Dictionary = loc.place_at(s, ctx, s.ship.pos)
			if not Result.is_ok(here):
				return here
			if here.value == path.to.place:
				var arrived := Move.arrived(s, ctx)
				if not Result.is_ok(arrived):
					return arrived
				var checked: Dictionary = encounters.check_actor_contacts(s, ctx)
				if not Result.is_ok(checked):
					return checked
				break
		var contacts: Dictionary = encounters.check_actor_contacts(s, ctx)
		if not Result.is_ok(contacts):
			return contacts
		if s.get("pendingEncounter") or not s.ship.get("path"):
			break
	if moved:
		var spent := Move.spend_fuel(s, ctx, daily_fuel * (2 if depth != "" and depth != "shallow" else 1))
		if not Result.is_ok(spent):
			return spent
	if s.ship.get("path") and not s.get("pendingEncounter"):
		if leg.cells.is_empty() and not leg.get("lane"):
			path.legs.pop_front(); path["cells"] = path.legs[0].cells if not path.legs.is_empty() else []
		if path.legs.is_empty():
			var arrived := Move.arrived(s, ctx)
			if not Result.is_ok(arrived):
				return arrived
		else:
			s.ship["mpCarry"] = mp if not leg.cells.is_empty() else 0
	return _wild_encounter(s, ctx, depth, rift) if moved else Result.success(null)

static func _emit(ctx: Dictionary, type: String, payload: Dictionary) -> Dictionary:
	var e: Dictionary = ctx.emit.call(type, payload)
	return Result.success(null) if Result.is_ok(e) else e

static func _lane(s: Dictionary, ctx: Dictionary, path: Dictionary, leg: Dictionary) -> Dictionary:
	var lane: Dictionary = ctx.world.require_def("lane", leg.lane.id)
	if not Result.is_ok(lane):
		return lane
	if not path.get("lane") and not lane.value.get("departDays", []).is_empty() and not JsValue.includes(lane.value.departDays, s.clock.dom):
		s.ship["mpCarry"] = 0; return _emit(ctx, "Waiting", {"lane": lane.value.id})
	var fuel: float = lane.value.get("fuelPerDay", 0)
	if Move.available_fuel(s) < fuel:
		Move.stop(s); s.ship["drifting"] = true; return Result.success(null)
	if not path.has("lane"):
		path["lane"] = {"id": lane.value.id, "daysLeft": lane.value.days}
	Move.record_ship_movement(s)
	var spent := Move.spend_fuel(s, ctx, fuel)
	if not Result.is_ok(spent):
		return spent
	path.lane["daysLeft"] -= 1; s.ship["mpCarry"] = 0
	if path.lane.daysLeft <= 0:
		var cloned := Clone.clone_value(leg.lane.to)
		if not Result.is_ok(cloned): return cloned
		s.ship["pos"] = cloned.value
		var fare: Dictionary = load("res://game/ops/content/cond.gd").eval_ops_num(s, ctx, lane.value.get("fare", 0))
		if not Result.is_ok(fare):
			return fare
		var e: Dictionary = ctx.emit.call("LaneFare", {"lane": lane.value.id, "amount": fare.value})
		if not Result.is_ok(e):
			return e
		var posted := Ledger.post(s, ctx, {"account": "cash", "delta": -fare.value, "reason": "lane-fare", "ref": Events.event_ref(e.value)})
		if not Result.is_ok(posted):
			return posted
		path.erase("lane"); path.legs.pop_front(); path["cells"] = path.legs[0].cells if not path.legs.is_empty() else []
		if path.cells.is_empty() and (path.legs.is_empty() or not path.legs[0].get("lane")):
			return Move.arrived(s, ctx)
	return Result.success(null)
