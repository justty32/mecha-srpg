extends RefCounted
const Result = preload("res://game/core/result.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")

static func available_fuel(s: Dictionary) -> float:
	return minf(s.ship.fuel.cur, s.ledger.balances.get("stock:fuel", 0))

static func is_docked(s: Dictionary, ctx: Dictionary, place: String = "") -> Dictionary:
	var here: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(here):
		return here
	var def: Variant = Places.place_def(s, ctx, place) if place != "" else null
	return Result.success(not s.ship.get("path") and not s.ship.drifting and here.value != null and (place == "" or def != null and def.id == here.value))

static func is_safely_docked(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var docked := is_docked(s, ctx)
	if not Result.is_ok(docked) or not docked.value:
		return docked
	var here: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(here):
		return here
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var faction: Dictionary = ctx.db.require_def("faction", rules.value.places.insectOwner)
	if not Result.is_ok(faction):
		return faction
	return Result.success(s.places.get(here.value, {}).get("ownerOverride") != faction.value.id)

static func ship_mover(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var cfg: Dictionary = rules.value.grid
	var mp: float = cfg.hulkMp if s.ship.hull.cur <= 0 else cfg.shipMp * (cfg.mpMods.damaged if s.ship.hull.cur < s.ship.hull.max / 2.0 else 1) * (cfg.mpMods.spring if s.clock.phase == "spring" else cfg.mpMods.neap if s.clock.phase == "neap" else 1)
	return Result.success({"layer": "ground" if s.ship.hull.cur <= 0 else "air", "mp": mp})

static func cost_at(s: Dictionary, ctx: Dictionary, map_id: String) -> Dictionary:
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	return Result.success(func(cell: Dictionary, cost: float) -> Dictionary:
		var b := Blight.blight_at(s, ctx, {"map": map_id, "cell": cell, "region": ""})
		if not Result.is_ok(b):
			return b
		if s.ship.hull.cur <= 0 and b.value != null and b.value.depth != "shallow":
			return Result.success(null)
		return Result.success(maxf(cost, rules.value.grid.blightCost[b.value.depth]) if b.value != null else cost))

static func resolve_loc(s: Dictionary, ctx: Dictionary, value: Variant) -> Dictionary:
	if not value is String:
		return Result.success(value)
	return load("res://game/ops/war/loc.gd").place_loc(s, ctx, value) if Places.place_def(s, ctx, value) != null else Result.success(null)

static func land_path(s: Dictionary, ctx: Dictionary, a: Dictionary, b: Dictionary) -> Dictionary:
	if a.map != b.map:
		return Result.success(null)
	var map := Grid.grid_of(ctx.world, a.map)
	if not Result.is_ok(map):
		return map
	var mover := ship_mover(s, ctx)
	if not Result.is_ok(mover):
		return mover
	var cost := cost_at(s, ctx, a.map)
	if not Result.is_ok(cost):
		return cost
	return Grid.find_path(map.value, a.cell, b.cell, mover.value, cost.value)

static func wait_days(s: Dictionary, ctx: Dictionary, days: Array, offset: float) -> Dictionary:
	if days.is_empty():
		return Result.success(0)
	var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(cal):
		return cal
	var month: int = cal.value.daysPerMonth; var dom: int = posmod(int(s.clock.dom - 1 + offset), month) + 1; var best: int = month
	for d in days:
		best = mini(best, posmod(int(d) - dom, month))
	return Result.success(best)

static func shortest_path(s: Dictionary, ctx: Dictionary, from: Variant, to: Variant, offset: float = 0) -> Dictionary:
	var a := resolve_loc(s, ctx, from)
	if not Result.is_ok(a):
		return a
	var b := resolve_loc(s, ctx, to)
	if not Result.is_ok(b):
		return b
	if a.value == null or b.value == null:
		return Result.success(null)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var daily_fuel: float = 0 if s.ship.hull.cur <= 0 else rules.value.travel.fuelPerDay
	var direct := land_path(s, ctx, a.value, b.value)
	if not Result.is_ok(direct):
		return direct
	var best: Variant = {"legs": [{"map": a.value.map, "cells": direct.value.cells}], "days": direct.value.days, "fuel": direct.value.days * daily_fuel} if direct.value != null else null
	for lane in ctx.world.all("lane"):
		for ends in [[lane.a, lane.b], [lane.b, lane.a]]:
			var port := resolve_loc(s, ctx, ends[0])
			if not Result.is_ok(port):
				return port
			var exit := resolve_loc(s, ctx, ends[1])
			if not Result.is_ok(exit):
				return exit
			if port.value == null or exit.value == null or port.value.map != a.value.map or exit.value.map != b.value.map:
				continue
			var before := land_path(s, ctx, a.value, port.value)
			if not Result.is_ok(before):
				return before
			var after := land_path(s, ctx, exit.value, b.value)
			if not Result.is_ok(after):
				return after
			if before.value == null or after.value == null:
				continue
			var waiting := wait_days(s, ctx, lane.get("departDays", []), offset + before.value.days + 1)
			if not Result.is_ok(waiting):
				return waiting
			var candidate := {"legs": [{"map": a.value.map, "cells": before.value.cells, "lane": {"id": lane.id, "to": exit.value}}, {"map": b.value.map, "cells": after.value.cells}], "days": before.value.days + waiting.value + lane.days + after.value.days, "fuel": (before.value.days + after.value.days) * daily_fuel + lane.days * lane.get("fuelPerDay", 0)}
			if best == null or candidate.days < best.days:
				best = candidate
	return Result.success(best)

static func spend_fuel(s: Dictionary, ctx: Dictionary, amount: float) -> Dictionary:
	if amount == 0:
		return Result.success(null)
	var e: Dictionary = ctx.emit.call("FuelUsed", {"loc": s.ship.pos, "amount": amount})
	if not Result.is_ok(e):
		return e
	var posted := Ledger.post(s, ctx, {"account": "stock:fuel", "delta": -amount, "reason": "travel", "ref": Events.event_ref(e.value)})
	if not Result.is_ok(posted):
		return posted
	s.ship.fuel["cur"] -= amount
	return Result.success(null)

static func record_ship_movement(s: Dictionary) -> void:
	s.flags["shipMovedDay"] = s.clock.day

static func stop(s: Dictionary) -> void:
	s.ship.erase("path"); s.ship["mpCarry"] = 0; s["pendingTicks"] = 0

static func arrived(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var place: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(place):
		return place
	if place.value != null:
		s.places[place.value]["lastVisit"] = s.clock.day
	stop(s)
	var payload := {"cell": s.ship.pos.cell, "loc": s.ship.pos}
	if place.value != null:
		payload["place"] = place.value; payload["node"] = place.value
	var e: Dictionary = ctx.emit.call("Arrived", payload)
	return Result.success(null) if Result.is_ok(e) else e

static func cmd_sail(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/move_commands.gd").cmd_sail(s, ctx, cmd)

static func cmd_dock(s: Dictionary, ctx: Dictionary, _cmd: Dictionary) -> Dictionary:
	if s.get("pendingEncounter") or s.get("pendingBattle") or not s.pendingChoices.is_empty():
		return {"ok": false, "error": "pending-encounter"}
	if s.ship.get("path", {}).get("lane"):
		return {"ok": false, "error": "in-transit"}
	var here: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(here):
		return here
	if here.value == null:
		return {"ok": false, "error": "no-place"}
	stop(s); s.ship["drifting"] = false
	return {"ok": true}

static func cmd_drift(s: Dictionary, ctx: Dictionary, _cmd: Dictionary) -> Dictionary:
	if s.get("pendingEncounter"):
		return {"ok": false, "error": "pending-encounter"}
	if not s.pendingChoices.is_empty():
		return {"ok": false, "error": "pending-choice"}
	if s.ship.get("path", {}).get("lane"):
		return {"ok": false, "error": "in-transit"}
	if s.get("pendingBattle") and s.pendingBattle.trigger != "ambush" and s.pendingBattle.get("actors", []).is_empty():
		return {"ok": false, "error": "pending-battle"}
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var cost: float = rules.value.travel.retreatFuel if s.get("pendingBattle") else 0
	if available_fuel(s) < cost:
		return {"ok": false, "error": "insufficient-fuel"}
	var spent := spend_fuel(s, ctx, cost)
	if not Result.is_ok(spent):
		return spent
	s.erase("pendingBattle"); stop(s); s.ship["drifting"] = true
	return {"ok": true}

static func cmd_map(_s: Dictionary, _ctx: Dictionary, _cmd: Dictionary) -> Dictionary:
	return {"ok": true}

static func move_daily3(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/move_daily.gd").run(s, ctx)
