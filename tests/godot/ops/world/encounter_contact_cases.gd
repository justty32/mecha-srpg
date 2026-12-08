extends RefCounted
const Fixture = preload("res://tests/godot/ops/world/encounter_fixture.gd")
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const E = preload("res://game/ops/world/encounter.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Move = preload("res://game/ops/world/move.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func patrol(t: RefCounted, loaded: Dictionary) -> bool:
	for vector: Array in [[0, "neutral", false], [-29, "hostile", false], [-30, "neutral", true], [0, "war", true]]:
		var made := Fixture.create(loaded)
		if not F.ok(t, made, "patrol original encounter fixture"): return false
		var f: Dictionary = made.value
		var player: Variant = Relations.faction_id(f.s, f.ctx, "faction/migrant-crew")
		var factions: Array = f.s.factions.keys().filter(func(id: String) -> bool: return id != player)
		f.actor["faction"] = factions[0]; f.s.factions[f.actor.faction]["rep"] = vector[0]
		f.s.relations[Relations.relation_key(f.actor.faction, player)] = {"a": f.actor.faction, "b": player, "state": vector[1], "value": 0, "baseline": 0, "treaties": [], "grievances": [], "weariness": 0, "since": 0}
		var pos := Fixture.snapshot(f.s.ship.pos)
		if not F.ok(t, pos, "patrol position clone"): return false
		f.actor["pos"] = pos.value
		if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "patrol contact"): return false
		t.eq(F.truthy(f.s.get("pendingEncounter")), vector[2], "patrol reputation diplomacy threshold " + str(vector))
		t.eq(f.s.log.any(func(event: Dictionary) -> bool: return event.type == "Sighted" and event.payload.get("actor") == f.actor.id), not vector[2], "patrol sighted versus intercept " + str(vector))
	return true

static func wary(t: RefCounted, loaded: Dictionary) -> bool:
	for kind: String in ["caravan", "band"]:
		var made := Fixture.create(loaded)
		if not F.ok(t, made, "wary original encounter fixture"): return false
		var f: Dictionary = made.value
		f.actor["kind"] = kind; f.actor["stance"] = "wary"; f.actor.pos["cell"] = {"x": 3, "y": 1}; f.s.ship["drifting"] = true
		if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "wary sighting"): return false
		t.eq(F.undefined_field(f.s, "pendingEncounter"), true, "wary does not stop ship")
		t.eq(f.s.log.filter(func(event: Dictionary) -> bool: return event.type == "Sighted" and event.payload.get("actor") == f.actor.id).size(), 1, "wary sighted once")
		var rng := Fixture.snapshot(f.s.rng)
		if not F.ok(t, rng, "wary planning RNG clone"): return false
		var planned := Actors.plan_actor(f.actor, f.s, f.ctx, rng.value)
		if not F.ok(t, planned, "wary plans around ship"): return false
		t.eq(planned.value.goal.type, "flee", "wary flee goal")
		t.ok(not planned.value.get("path", []).is_empty(), "wary route exists")
		t.ok(planned.value.get("path", []).all(func(cell: Dictionary) -> bool: return Grid.chebyshev(cell, f.s.ship.pos.cell) > 2), "wary route avoids contact radius")
		f.actor["stance"] = "hostile"; f.actor["flags"] = []
		if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "hostile after wary contact"): return false
		t.eq(f.s.get("pendingEncounter", {}).get("actor"), f.actor.id, "stance changes to interception")
	return true

static func movement(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "contact movement fixture"): return false
	var f: Dictionary = made.value
	if not F.ok(t, Move.cmd_sail(f.s, f.ctx, {"v": "sail", "to": {"x": 35, "y": 1}}), "sail across contact"): return false
	var ticks: Variant = f.s.pendingTicks
	if not F.ok(t, Move.move_daily3(f.s, f.ctx), "per-cell contact stops sailing"): return false
	t.eq(f.s.get("pendingEncounter", {}).get("actor"), f.actor.id, "intercepted actor ID")
	F.same(t, f.s.ship.pos.cell, {"x": 4, "y": 1}, "contact stops at exact cell")
	t.eq(f.s.pendingTicks, ticks, "contact retains pending ticks")
	var before := Fixture.snapshot(f.s.ship)
	if not F.ok(t, before, "pending ship snapshot") or not F.ok(t, Move.move_daily3(f.s, f.ctx), "pending movement frozen"): return false
	F.same(t, f.s.ship, before.value, "pending encounter preserves complete ship")
	f.s.erase("pendingEncounter")
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "same day contact again"): return false
	t.eq(F.undefined_field(f.s, "pendingEncounter"), true, "same actor pair only once per day")
	f.s.clock["day"] += 1
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "next day continuous contact"): return false
	t.eq(F.undefined_field(f.s, "pendingEncounter"), true, "continuous proximity does not reopen encounter")
	f.actor.pos.cell["x"] = 20
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "leave contact radius"): return false
	f.actor.pos.cell["x"] = 6
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "reenter next day contact"): return false
	t.eq(f.s.get("pendingEncounter", {}).get("actor"), f.actor.id, "new contact after separation")
	f.s.erase("pendingEncounter"); f.s.ship.erase("path"); f.actor["lastContactDay"] = Undefined.value(); f.actor["flags"] = []
	var cell := Fixture.snapshot(f.s.ship.pos.cell)
	if not cell.ok: return false
	f.s.patches["ended"] = {"id": "ended", "rift": "ended-rift", "map": f.s.ship.pos.map, "cells": [cell.value], "sinceDay": f.s.clock.day}
	f.s.maps[f.s.ship.pos.map].blight[Grid.cell_key(f.s.ship.pos.cell)] = {"rift": "ended-rift", "patch": "ended"}
	for drifting: bool in [false, true]:
		f.s.ship["drifting"] = drifting
		before = Fixture.snapshot(f.s)
		if not F.ok(t, before, "stationary blight snapshot") or not F.ok(t, Move.move_daily3(f.s, f.ctx), "stationary blight no encounter"): return false
		F.same(t, f.s, before.value, "docked or drifting without path consumes nothing")
	var next_cell := {"x": f.s.ship.pos.cell.x + 1, "y": f.s.ship.pos.cell.y}
	var next_loc := Loc.loc_at(f.ctx, f.s.ship.pos.map, next_cell)
	if not next_loc.ok: return false
	f.s.maps[f.s.ship.pos.map].blight[Grid.cell_key(next_cell)] = {"rift": "ended-rift", "patch": "ended"}
	f.s.patches.ended.cells.append(next_cell)
	f.s.ship["path"] = {"cells": [next_cell], "legs": [{"map": f.s.ship.pos.map, "cells": [next_cell]}], "to": next_loc.value, "via": []}
	f.s.ship.fuel["cur"] = 0; f.s.ledger.balances["stock:fuel"] = 0
	before = Fixture.snapshot({"pos": f.s.ship.pos, "rng": f.s.rng, "actors": f.s.actors})
	if not before.ok or not F.ok(t, Move.move_daily3(f.s, f.ctx), "no fuel no wild encounter"): return false
	F.same(t, {"pos": f.s.ship.pos, "rng": f.s.rng, "actors": f.s.actors}, before.value, "fuel-less ship keeps position RNG actors")
	t.eq(F.undefined_field(f.s.flags, "blightEncounterDay"), true, "fuel-less movement no blight contact day")
	t.eq(F.undefined_field(f.s, "pendingEncounter"), true, "fuel-less movement no prompt")
	if not F.ok(t, f.ctx.emit.call("CampaignEnd", {"reason": "ship-seized"}), "original campaign end event"): return false
	before = Fixture.snapshot(f.s)
	if not before.ok or not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "ended contact") or not F.ok(t, Move.move_daily3(f.s, f.ctx), "ended movement"): return false
	F.same(t, f.s, before.value, "ended contact and movement leave entire state unchanged")
	return true

static func speed(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "speed encounter fixture"): return false
	var f: Dictionary = made.value; var before := Fixture.snapshot(f.s.rng)
	if not before.ok: return false
	t.eq(E.speed_check(f.s, f.ctx, 72, 60).value, true, "exact 1.2 escape speed succeeds")
	F.same(t, f.s.rng, before.value, "automatic escape consumes no RNG")
	if not F.ok(t, E.speed_check(f.s, f.ctx, 71.999, 60), "subthreshold escape roll"): return false
	t.ok(f.s.rng != before.value, "subthreshold escape consumes RNG")
	var pos := Fixture.snapshot(f.s.ship.pos)
	if not pos.ok: return false
	f.actor["pos"] = pos.value
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "escape original contact"): return false
	var fuel: Variant = f.s.ship.fuel.cur
	var float_input := Fixture.snapshot(f.s)
	if not F.ok(t, float_input, "JSON number choice input clone"): return false
	var float_ctx: Dictionary = load("res://game/ops/content/start.gd").create_ops_ctx(float_input.value, f.ctx.db, f.ctx.world)
	var float_result := E.choose_encounter(float_input.value, float_ctx, 1.0)
	F.same(t, E.choose_encounter(f.s, f.ctx, 1), {"ok": true, "days": 1}, "evade exact source command result")
	F.same(t, float_result, {"ok": true, "days": 1}, "JSON float choice follows exact original escape branch")
	F.same(t, float_input.value, f.s, "int and JSON float choices produce identical full state")
	t.eq(f.s.ship.fuel.cur, fuel - 2, "evade uses double fuel")
	t.eq(F.undefined_field(f.s, "pendingEncounter"), true, "evade clears encounter")
	t.eq(F.undefined_field(f.s, "pendingBattle"), true, "successful evade no battle")
	t.eq(f.s.log[-1].type, "Evaded", "successful evade event")
	return true

static func chase(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "chase encounter fixture"): return false
	var f: Dictionary = made.value; var mover := Move.ship_mover(f.s, f.ctx)
	if not mover.ok: return false
	f.actor.pos["cell"] = {"x": 35, "y": 1}; f.actor["mp"] = mover.value.mp
	var before := Fixture.snapshot(f.s)
	if not before.ok: return false
	F.same(t, Move.cmd_sail(f.s, f.ctx, {"v": "sail", "to": {"actor": f.actor.id}}), {"ok": false, "error": "cannot-catch"}, "equal speed target cannot be caught")
	F.same(t, f.s, before.value, "cannot catch command atomic")
	f.actor["mp"] = 60
	if not F.ok(t, Move.cmd_sail(f.s, f.ctx, {"v": "sail", "to": {"actor": f.actor.id}}), "slower target chase starts"): return false
	f.actor.pos["cell"] = {"x": 1, "y": 35}
	if not F.ok(t, Move.move_daily3(f.s, f.ctx), "chase first moved target"): return false
	t.eq(f.s.ship.pos.cell.x, 1, "chase new target x"); t.ok(f.s.ship.pos.cell.y > 1, "chase new target y")
	f.actor.pos["cell"] = {"x": 35, "y": 35}; f.s.clock["day"] += 1
	if not F.ok(t, Move.move_daily3(f.s, f.ctx), "chase second moved target"): return false
	t.ok(f.s.ship.pos.cell.x > 1, "daily chase replans to new location")
	return true
