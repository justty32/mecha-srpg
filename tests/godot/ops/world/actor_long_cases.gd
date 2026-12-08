extends RefCounted
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Fog = preload("res://game/ops/world/fog.gd")
const Invariants = preload("res://game/ops/sim/invariants.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Json = preload("res://game/core/js_json.gd")
const Result = preload("res://game/core/result.gd")

static func _away(t: RefCounted, f: Dictionary) -> bool:
	var at := Loc.loc_at(f.ctx, f.s.ship.pos.map, {"x": 0, "y": 0})
	if not F.ok(t, at, "actor long ship location"): return false
	f.s.ship["pos"] = at.value
	return true

static func _daily(t: RefCounted, f: Dictionary, day: int) -> bool:
	print("OPS_ACTOR_DAY ", day)
	return F.ok(t, Fixture.day(f.s, f.ctx, day), "actor day clock") and F.ok(t, Actors.actors_daily2c(f.s, f.ctx), "actor stage two") and F.ok(t, Actors.actors_daily3(f.s, f.ctx), "actor stage three")

static func _terrain(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "actor terrain original fixture"): return false
	var f: Dictionary = made.value
	if not _away(t, f): return false
	for day: int in range(1, 36):
		if not _daily(t, f, day) or not F.ok(t, Fog.refresh_fog(f.s, f.ctx), "actor day fog"): return false
		for actor: Dictionary in f.s.actors.values():
			var passable := Actors.actor_passable(f.s, f.ctx, actor, actor.pos.cell)
			if not F.ok(t, passable, "actor passability query"): return false
			t.ok(passable.value, "actor never enters impassable terrain " + actor.id)
		var invariants := Invariants.check_invariants(f.s, loaded.world)
		if not F.ok(t, invariants, "actor terrain invariants query"): return false
		t.eq(invariants.value, [], "35 day actor terrain invariants")
	var ground: Array = f.s.actors.values().filter(func(actor: Dictionary) -> bool: return actor.layer == "ground")
	t.ok(not ground.is_empty(), "ground actor available for negative invariants")
	if ground.is_empty(): return false
	var actor: Dictionary = ground[0]
	var map := Grid.grid_of(loaded.world, actor.pos.map)
	var original := Clone.clone_value(actor.pos)
	if not F.ok(t, map, "ground actor map") or not F.ok(t, original, "ground position snapshot"): return false
	var sea: Variant = null
	for index: int in range(map.value.width * map.value.height):
		var cell := {"x": index % int(map.value.width), "y": int(index / int(map.value.width))}
		var terrain := Grid.terrain_at(map.value, cell)
		if not terrain.ok: return false
		if terrain.value.groundCost == null: sea = cell; break
	t.ok(sea != null, "real map has impassable sea")
	if sea == null: return false
	actor.pos["cell"] = sea
	var invalid := Invariants.check_invariants(f.s, loaded.world)
	if not F.ok(t, invalid, "impassable sea invariant query"): return false
	t.ok(invalid.value.any(func(error: String) -> bool: return "actor impassable" in error), "sea mutation rejects ground actor")
	actor["pos"] = original.value
	var key := Grid.cell_key(actor.pos.cell)
	f.s.maps[actor.pos.map].blight[key] = {"patch": "test-deep", "rift": "test-rift"}
	f.s.patches["test-deep"] = {"id": "test-deep", "rift": "test-rift", "map": actor.pos.map, "cells": [actor.pos.cell], "sinceDay": -1000}
	f.s.rifts["test-rift"] = {"id": "test-rift", "site": "", "at": actor.pos, "family": "insect", "width": "D", "phase": "anchored", "openedDay": 0, "anchorAge": 3, "patches": ["test-deep"], "fedCount": 0, "nextCheck": 100}
	invalid = Invariants.check_invariants(f.s, loaded.world)
	if not F.ok(t, invalid, "deep ground invariant query"): return false
	t.ok(invalid.value.any(func(error: String) -> bool: return "actor impassable" in error), "deep mutation rejects ground actor")
	return true

static func _stuck(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded, 1)
	if not F.ok(t, made, "actor stuck original seed one fixture"): return false
	var f: Dictionary = made.value; var history: Dictionary = {}
	if not F.ok(t, Actors.init_actors(f.s, f.ctx), "repeat original init actors"): return false
	t.ok(f.s.actors.size() >= 40, "initial actor count at least forty")
	if not _away(t, f): return false
	for day: int in range(1, 36):
		if not _daily(t, f, day): return false
		t.ok(f.s.actors.size() >= 40 and f.s.actors.size() <= 200, "actor daily population forty through two hundred")
		for actor: Dictionary in f.s.actors.values():
			var wire := Json.stringify([actor.goal, actor.pos])
			if not F.ok(t, wire, "actor stuck original JSON fingerprint"): return false
			var before: Dictionary = history.get(actor.id, {})
			var days: int = before.days + 1 if before.get("value") == wire.value else 0
			t.ok(days < 10, "actor not stuck ten days " + actor.id + " " + wire.value)
			history[actor.id] = {"value": wire.value, "days": days}
	return true

static func _replay_run(t: RefCounted, loaded: Dictionary) -> Dictionary:
	var made := Fixture.create(loaded, 2)
	if not F.ok(t, made, "actor repeat seed two fixture"): return made
	var f: Dictionary = made.value
	if not _away(t, f): return Result.failure("actor ship location")
	for day: int in range(1, 15):
		if not _daily(t, f, day): return Result.failure("actor replay daily")
	var actor: Dictionary = f.s.actors.values()[0]
	var before := Clone.clone_value(actor); var rng := Clone.clone_value(f.s.rng)
	if not F.ok(t, before, "actor original actor clone") or not F.ok(t, rng, "actor original RNG clone"): return Result.failure("actor replay clone")
	var plan := Actors.plan_actor(actor, f.s, f.ctx, rng.value)
	if not F.ok(t, plan, "actor already planned same day"): return plan
	F.same(t, plan.value, actor, "same day plan returns unchanged actor")
	F.same(t, rng.value, f.s.rng, "same day plan consumes no RNG")
	F.same(t, actor, before.value, "same day plan leaves input actor unchanged")
	return Result.success({"actors": f.s.actors, "rng": f.s.rng, "events": f.s.log})

static func _replay(t: RefCounted, loaded: Dictionary) -> bool:
	var first := _replay_run(t, loaded); var second := _replay_run(t, loaded)
	if not first.ok or not second.ok: return false
	F.same(t, first.value, second.value, "fourteen day same seed actor and event replay")
	return true

static func _cap(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "actor cap original fixture"): return false
	var f: Dictionary = made.value
	while f.s.actors.size() < 200:
		var spawned := Actors.spawn_actor(f.s, f.ctx, {"kind": "swarm", "at": f.s.ship.pos})
		if not F.ok(t, spawned, "spawn real swarm up to cap"): return false
		t.ok(spawned.value != null, "swarm exists below cap")
		if spawned.value == null: return false
	var capped := Actors.spawn_actor(f.s, f.ctx, {"kind": "swarm", "at": f.s.ship.pos})
	if not F.ok(t, capped, "actor exact cap query"): return false
	t.eq(capped.value, null, "two hundredth real actor prevents further spawn")
	return true

static func run(t: RefCounted, _base: Dictionary, loaded: Dictionary) -> bool:
	var cases := {"terrain": _terrain, "stuck": _stuck, "replay": _replay, "cap": _cap}
	var selected: Array = []
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--ops-actor-case="): selected.append(argument.trim_prefix("--ops-actor-case="))
	for name: String in selected:
		if not cases.has(name): t.ok(false, "known actor case " + name); return false
	for name: String in cases:
		if not selected.is_empty() and name not in selected: continue
		print("OPS_ACTOR_CASE ", name)
		if not cases[name].call(t, loaded): return false
	return true
