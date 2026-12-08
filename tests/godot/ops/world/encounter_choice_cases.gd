extends RefCounted
const Fixture = preload("res://tests/godot/ops/world/encounter_fixture.gd")
const WorldFixture = preload("res://tests/godot/ops/world/fixture.gd")
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const E = preload("res://game/ops/world/encounter.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Move = preload("res://game/ops/world/move.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Start = preload("res://game/ops/content/start.gd")
const Commands = preload("res://game/ops/time/commands.gd")
const Policies = preload("res://game/ops/sim/policies.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func docked(t: RefCounted, loaded: Dictionary) -> bool:
	var made := WorldFixture.create(loaded, 3)
	if not F.ok(t, made, "docked original seed three fixture"): return false
	var f: Dictionary = made.value
	var place := Loc.place_at(f.s, f.ctx, f.s.ship.pos)
	if not F.ok(t, place, "docked original port"): return false
	var bands: Array = f.s.actors.values().filter(func(actor: Dictionary) -> bool: return actor.kind == "band")
	t.ok(not bands.is_empty(), "original hunting band exists")
	if bands.is_empty(): return false
	var actor: Dictionary = bands[0]; var pos := Fixture.snapshot(f.s.ship.pos); var target := Fixture.snapshot(f.s.ship.pos)
	if not pos.ok or not target.ok: return false
	actor["stance"] = "hostile"; actor["pos"] = pos.value; actor["str"] = 10000
	actor["goal"] = {"type": "hunt", "target": target.value}; actor["flags"] = ["hunting-player"]; actor["lastPlanDay"] = Undefined.value(); f.s["actors"] = {actor.id: actor}
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "safe port hostile contact"): return false
	t.eq(F.undefined_field(f.s, "pendingEncounter"), true, "safe port suppresses encounter")
	var rng := Fixture.snapshot(f.s.rng)
	if not rng.ok: return false
	var planned := Actors.plan_actor(actor, f.s, f.ctx, rng.value)
	if not F.ok(t, planned, "safe port actor plan"): return false
	t.eq("hunting-player" in planned.value.flags, false, "AI does not hunt safely docked ship")
	var destination := Fixture.snapshot(f.s.ship.pos)
	if not destination.ok: return false
	var rift_at := Loc.loc_at(f.ctx, destination.value.map, {"x": destination.value.cell.x - 2, "y": destination.value.cell.y})
	if not rift_at.ok or not F.ok(t, WorldFixture.add_rift(f.s, f.ctx, {"site": place.value, "at": rift_at.value}), "docked arrival crossing rift"): return false
	f.s.ship.pos.cell["x"] -= 3; f.s["actors"] = {}
	var cells: Array = [rift_at.value.cell, {"x": destination.value.cell.x - 1, "y": destination.value.cell.y}]
	f.s.ship["path"] = {"cells": cells, "legs": [{"map": destination.value.map, "cells": cells}], "to": {"place": place.value}, "via": []}
	rng = Fixture.snapshot(f.s.rng)
	if not rng.ok or not F.ok(t, Move.move_daily3(f.s, f.ctx), "arrive after crossing blight"): return false
	t.eq(F.undefined_field(f.s.ship, "path"), true, "arrival clears path")
	t.eq(F.undefined_field(f.s, "pendingEncounter"), true, "arrival prevents wild encounter")
	F.same(t, f.s.rng, rng.value, "arrival prevents wild RNG")
	t.eq(F.undefined_field(f.s.flags, "blightEncounterDay"), true, "arrival no blight encounter day")
	f.s["actors"] = {actor.id: actor}
	var insects: Dictionary = loaded.db.require_def("faction", "faction/rift-insects")
	if not insects.ok: return false
	f.s.places[place.value]["ownerOverride"] = insects.value.id
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "fallen port hostile contact"): return false
	t.eq(f.s.get("pendingEncounter", {}).get("actor"), actor.id, "fallen city loses safe dock protection")
	rng = Fixture.snapshot(f.s.rng)
	if not rng.ok: return false
	planned = Actors.plan_actor(actor, f.s, f.ctx, rng.value)
	if not F.ok(t, planned, "fallen port actor plan"): return false
	t.ok("hunting-player" in planned.value.flags, "AI hunts ship in fallen city")
	return true

static func prompt(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "prompt original encounter fixture"): return false
	var f: Dictionary = made.value; var pos := Fixture.snapshot(f.s.ship.pos)
	if not pos.ok: return false
	f.actor["pos"] = pos.value
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "prompt contact"): return false
	f.s.pendingEncounter["aiChoice"] = "fight"
	var screen: Dictionary = load("res://game/ops/text/render.gd").render(f.s, [], f.ctx.world, f.ctx.db)
	if not F.ok(t, screen, "real four option prompt render"): return false
	t.eq(screen.value.prompt.choices.size(), 4, "prompt has four encounter choices")
	t.ok(bool(screen.value.prompt.choices[1].get("disabled")), "pursue prompt explains disabled")
	F.same(t, E.choose_encounter(f.s, f.ctx, 2), {"ok": false, "error": "choice-disabled"}, "disabled pursuit rejection")
	var greedy := Policies.greedy(f.s, f.ctx); var random := Policies.random(f.s, f.ctx)
	if not F.ok(t, greedy, "greedy encounter choice") or not F.ok(t, random, "random encounter choice"): return false
	t.eq(greedy.value.v, "choose", "greedy resolves encounter prompt")
	t.eq(random.value.v, "choose", "random resolves encounter prompt")
	var options := E.encounter_options(f.s, f.ctx)
	if not options.ok: return false
	if random.value.v == "choose": t.eq(F.undefined_field(options.value[int(random.value.choice) - 1], "disabled"), true, "policy only chooses enabled option")
	F.same(t, load("res://game/ops/text/parse.gd").parse('航 "@巡邏隊 test"', f.s, f.ctx.world), {"v": "sail", "to": {"actor": f.actor.id}}, "actor display name parses")
	if not F.ok(t, E.choose_encounter(f.s, f.ctx, 3), "parley opens content prompt"): return false
	t.eq(f.s.pendingChoices[0].get("faction"), f.actor.faction, "parley reads actor faction")
	var resolved := Commands.apply_command(f.s, f.ctx.db, f.ctx.world, {"v": "choose", "choice": 1})
	t.ok(resolved.result.ok, "parley content choice resolves transactionally")
	return true

static func ambush(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "ambush original encounter fixture"): return false
	var f: Dictionary = made.value; var pos := Fixture.snapshot(f.s.ship.pos)
	if not pos.ok: return false
	f.actor["kind"] = "swarm"; f.actor["mp"] = 1000; f.actor["pos"] = pos.value
	var full := E.estimate_ship_strength(f.s, f.ctx); var damaged := Fixture.snapshot(f.s)
	if not full.ok or not damaged.ok: return false
	t.ok(full.value > 0, "crewed ship strength positive")
	for mech: Dictionary in damaged.value.mechs.values():
		for part: Dictionary in mech.parts.values():
			for layer: Dictionary in part.layers: layer["hp"] *= 0.5
	var reduced := E.estimate_ship_strength(damaged.value, f.ctx)
	if not reduced.ok: return false
	t.ok(reduced.value < full.value, "damaged hull lowers ship strength")
	damaged.value.roster["persons"] = {}
	t.eq(E.estimate_ship_strength(damaged.value, f.ctx).value, 0, "uncrewed ship strength zero")
	if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "weighted swarm contact"): return false
	t.ok(f.s.pendingEncounter.aiChoice in ["pursue", "fight"], "swarm choices follow table weights")
	t.ok(bool(E.encounter_options(f.s, f.ctx).value[2].get("disabled")), "swarm parley disabled")
	if not F.ok(t, E.choose_encounter(f.s, f.ctx, 1), "failed evasion accepted"): return false
	t.eq(f.s.pendingBattle.trigger, "ambush", "failed escape creates ambush")
	F.same(t, f.s.pendingBattle.actors, [f.actor.id], "ambush actor identity")
	f.s.roster["persons"] = {}; f.s.ship.fuel["cur"] = 0; f.s.ledger.balances["stock:fuel"] = 0
	pos = Fixture.snapshot(f.s.ship.pos)
	if not pos.ok: return false
	var cash: Variant = f.s.ledger.balances.cash
	var settled := Commands.apply_command(f.s, f.ctx.db, f.ctx.world, {"v": "drift"})
	t.ok(settled.result.ok, "helpless pending battle settles on drift")
	if not settled.result.ok: return false
	t.eq(F.undefined_field(settled.state, "pendingBattle"), true, "helpless battle cleared")
	F.same(t, settled.state.ship.pos, pos.value, "plunder never moves ship")
	t.eq(settled.state.ship.fuel.cur, 0, "plunder never gifts fuel")
	t.eq(settled.state.ledger.balances.cash, cash * 0.9, "plunder ten percent cash")
	t.eq(f.s.ledger.balances.cash, cash, "transaction original cash unchanged")
	t.eq(settled.events.filter(func(event: Dictionary) -> bool: return event.type == "Plundered").size(), 1, "one transactional plunder event")
	t.eq(Ledger.check_ledger(settled.state).any(func(error: String) -> bool: return "cash" in error or "missing source" in error), false, "cash plunder ledger and source valid")
	var next: Dictionary = settled.state; var ctx := Start.create_ops_ctx(next, f.ctx.db, f.ctx.world)
	next.clock["day"] += 1; next.actors[f.actor.id]["lastContactDay"] = Undefined.value(); next.actors[f.actor.id]["flags"] = []
	if not F.ok(t, E.check_actor_contacts(next, ctx), "fresh helpless contact"): return false
	t.eq(F.undefined_field(next, "pendingEncounter"), true, "helpless new contact no prompt"); t.eq(F.undefined_field(next, "pendingBattle"), true, "helpless new contact no battle")
	F.same(t, next.ship.pos, pos.value, "fresh plunder ship stationary")
	t.eq(next.ledger.balances.cash, cash * 0.9 * 0.9, "fresh contact plunders again")
	t.eq(next.log.filter(func(event: Dictionary) -> bool: return event.type == "Plundered").size(), 2, "two source plunder events")
	next["pendingEncounter"] = {"actor": f.actor.id, "day": next.clock.day, "loc": pos.value, "aiChoice": "fight", "initiator": "actor"}
	t.eq(E.encounter_options(next, ctx).value[0].disabled, "燃料不足", "helpless escape reason")
	return true

static func replay(t: RefCounted, loaded: Dictionary) -> bool:
	var states: Array = []
	for repeat: int in range(2):
		var made := Fixture.create(loaded)
		if not F.ok(t, made, "encounter repeat fixture " + str(repeat)): return false
		var f: Dictionary = made.value; var pos := Fixture.snapshot(f.s.ship.pos)
		if not pos.ok: return false
		f.actor["pos"] = pos.value
		if not F.ok(t, E.check_actor_contacts(f.s, f.ctx), "replay contact") or not F.ok(t, E.choose_encounter(f.s, f.ctx, 1), "replay choice"): return false
		states.append(f.s)
	F.same(t, states[0], states[1], "same seed contact and four-choice full graph replay")
	return true
