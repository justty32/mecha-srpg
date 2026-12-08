extends RefCounted
const Result = preload("res://game/core/result.gd")
const Move = preload("res://game/ops/world/move.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")

static func _overload(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var cargo := 0.0
	for c in s.inventory.components:
		var d: Dictionary = ctx.db.require_def("component", c.def)
		if not Result.is_ok(d):
			return d
		cargo += float(d.value.size)
	var count := 0
	for id in s.hangar.bays:
		if id:
			count += 1
	for id in s.hangar.dormant:
		if id not in s.hangar.bays:
			count += 1
	return Result.success(cargo > s.ship.capacity.cargo or s.roster.persons.size() > s.ship.capacity.berths or count > s.ship.capacity.mechBays)

static func cmd_sail(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	if s.get("pendingEncounter") or s.get("pendingBattle") or not s.pendingChoices.is_empty():
		return {"ok": false, "error": "pending-encounter"}
	if s.ship.get("path", {}).get("lane"):
		return {"ok": false, "error": "in-transit"}
	var overloaded := _overload(s, ctx)
	if not Result.is_ok(overloaded):
		return overloaded
	if overloaded.value:
		return {"ok": false, "error": "overloaded"}
	var loc: GDScript = load("res://game/ops/war/loc.gd")
	var actor: Variant = s.actors.get(cmd.to.actor) if cmd.to is Dictionary and cmd.to.has("actor") else null
	var target: Dictionary = Result.success(actor.pos if actor != null else null) if cmd.to is Dictionary and cmd.to.has("actor") else Move.resolve_loc(s, ctx, cmd.to) if cmd.to is String else loc.loc_at(ctx, s.ship.pos.map, cmd.to)
	if not Result.is_ok(target):
		return target
	var moving := Move.ship_mover(s, ctx)
	if not Result.is_ok(moving):
		return moving
	if actor != null and actor.mp >= moving.value.mp:
		return {"ok": false, "error": "cannot-catch"}
	if target.value == null:
		return {"ok": false, "error": "unknown-actor" if cmd.to is Dictionary else "unknown-place"}
	var via: Array = []
	for p in cmd.get("via", []):
		var point: Dictionary = Move.resolve_loc(s, ctx, p) if p is String else loc.loc_at(ctx, s.ship.pos.map, p)
		if not Result.is_ok(point):
			return point
		if point.value == null:
			return {"ok": false, "error": "no-route"}
		via.append(point.value)
	var from: Dictionary = s.ship.pos; var path := {"legs": [], "days": 0, "fuel": 0}
	for waypoint in via + [target.value]:
		var part := Move.shortest_path(s, ctx, from, waypoint, path.days)
		if not Result.is_ok(part):
			return part
		if part.value == null:
			return {"ok": false, "error": "no-route"}
		for leg in part.value.legs:
			var last: Variant = path.legs.back() if not path.legs.is_empty() else null
			if last != null and not last.get("lane") and last.map == leg.map:
				last.cells.append_array(leg.cells)
				if leg.has("lane"):
					last["lane"] = leg.lane
			else:
				path.legs.append(leg)
		path["days"] += part.value.days; path["fuel"] += part.value.fuel; from = waypoint
	var estimate_from: Dictionary = s.ship.pos
	path["days"] = 0; path["fuel"] = 0
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	for leg in path.legs:
		var map := Grid.grid_of(ctx.world, leg.map)
		if not Result.is_ok(map):
			return map
		var cost := Move.cost_at(s, ctx, leg.map)
		if not Result.is_ok(cost):
			return cost
		var total := 0.0; var previous: Dictionary = estimate_from.cell
		for cell in leg.cells:
			var step := Grid.step_cost(map.value, moving.value, previous, cell, cost.value)
			if not Result.is_ok(step):
				return step
			if step.value == null:
				return {"ok": false, "error": "no-route"}
			total += float(step.value); previous = cell
		var days: float = ceil(total / moving.value.mp)
		path["days"] += days; path["fuel"] += days * (0 if s.ship.hull.cur <= 0 else rules.value.travel.fuelPerDay)
		if leg.get("lane"):
			var lane: Dictionary = ctx.world.require_def("lane", leg.lane.id)
			if not Result.is_ok(lane):
				return lane
			var wait := Move.wait_days(s, ctx, lane.value.get("departDays", []), path.days + 1)
			if not Result.is_ok(wait):
				return wait
			path["days"] += wait.value + lane.value.days; path["fuel"] += lane.value.days * lane.value.get("fuelPerDay", 0); estimate_from = leg.lane.to
		else:
			var at: Dictionary = loc.loc_at(ctx, leg.map, previous)
			if not Result.is_ok(at):
				return at
			estimate_from = at.value
	var here: Dictionary = loc.place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(here):
		return here
	var def: Variant = Places.place_def(s, ctx, cmd.to) if cmd.to is String else null
	if not path.legs.any(func(l: Dictionary) -> bool: return not l.cells.is_empty() or bool(l.get("lane"))) or via.is_empty() and cmd.to is String and def != null and here.value == def.id:
		return {"ok": false, "error": "already-there"}
	if Move.available_fuel(s) < path.fuel:
		return {"ok": false, "error": "insufficient-fuel"}
	var to: Dictionary = {"place": def.id} if cmd.to is String else {"actor": cmd.to.actor} if cmd.to.has("actor") else target.value
	s.ship["path"] = {"cells": path.legs[0].cells, "legs": path.legs, "to": to, "via": via}; s.ship["mpCarry"] = 0; s.ship["drifting"] = false; s["pendingTicks"] = path.days
	var payload := {"loc": s.ship.pos, "to": def.id if cmd.to is String else "%s:%s" % [target.value.map, Grid.cell_key(target.value.cell)], "days": path.days}
	if here.value != null:
		payload["node"] = here.value; payload["place"] = here.value
	var event: Dictionary = ctx.emit.call("Sailed", payload)
	return {"ok": true} if Result.is_ok(event) else event
