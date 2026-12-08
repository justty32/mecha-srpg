extends RefCounted
const Start = preload("res://game/ops/content/start.gd")
const Loader = preload("res://game/ops/content/load.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Move = preload("res://game/ops/world/move.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func sea(base: Dictionary, loaded: Dictionary) -> Dictionary:
	var tables: Dictionary = {}
	for kind in Loader.WORLD_KINDS:
		tables[kind] = {}
		for d in loaded.world.all(kind):
			var cloned := Clone.clone_value(d)
			if not cloned.ok: return cloned
			tables[kind][d.id] = cloned.value
	for id in ["base:map/test-move", "base:map/test-other"]:
		var rows: Array = []
		for y in 20: rows.append(".20X.39" if y == 2 else ".60")
		tables.map[id] = {"id": id, "name": id, "width": 60, "height": 20, "cellKm": 40, "fog": "charted", "riftRate": 0, "legend": {".": "base:wterrain/plain", "X": "base:wterrain/test-wall"}, "base": {"rows": rows}}
	tables.wterrain["base:wterrain/test-wall"] = {"id": "base:wterrain/test-wall", "name": "wall", "glyph": "X", "airCost": null, "groundCost": null, "sight": 0, "encounter": 0, "riftAffinity": 0, "battlePool": [], "flavor": ""}
	var rules: Dictionary = tables.action["base:action/ops-world"].rules
	rules.grid["mpMods"] = {"damaged": 1, "spring": 1, "neap": 1}; rules.grid["blightEncounter"] = {"shallow": 0, "deep": 0, "core": 0}; rules.pressure["poissonScale"] = 0
	for row in [["base:place/test-port", "base:map/test-move", 2], ["base:place/test-exit", "base:map/test-other", 2], ["base:place/test-blight", "base:map/test-move", 4]]:
		tables.place[row[0]] = {"id": row[0], "map": row[1], "at": {"x": row[2], "y": 2}, "name": row[0], "kind": "port", "services": [], "tags": []}
	tables.lane["base:lane/test-cross"] = {"id": "base:lane/test-cross", "a": "base:place/test-port", "b": "base:place/test-exit", "kind": "orbital", "days": 3, "departDays": [7, 21], "fare": 10, "carriesShip": false, "hazards": [], "tags": []}
	var created := WorldDB.create_world_db(loaded.world.packs, tables)
	if not created.ok: return created
	var state_copy := Clone.clone_value(base.s)
	if not state_copy.ok: return state_copy
	var world: RefCounted = created.value; var s: Dictionary = state_copy.value; var ctx := Start.create_ops_ctx(s, loaded.db, world)
	for id in ["base:place/test-port", "base:place/test-exit", "base:place/test-blight"]: s.places[id] = {"def": id, "wreckage": [], "flags": []}
	for id in ["base:map/test-move", "base:map/test-other"]: s.maps[id] = {"blight": {}, "known": {}}
	var pos: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, "base:map/test-move", {"x": 1, "y": 2})
	if not pos.ok: return pos
	s.ship["pos"] = pos.value; s.clock["phase"] = "ordinary"
	return {"ok": true, "value": {"s": s, "ctx": ctx}}

static func finish(t: RefCounted, s: Dictionary, ctx: Dictionary) -> int:
	var days := 0
	while s.ship.get("path") and days < 50:
		var moved := Move.move_daily3(s, ctx); t.ok(moved.ok, "daily move succeeded")
		if not moved.ok: return -1
		days += 1
	t.eq(s.ship.has("path"), false, "travel completed")
	return days

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var fixture := sea(base, loaded); t.ok(fixture.ok, "sea fixture")
	if not fixture.ok: return false
	var s: Dictionary = fixture.value.s; var ctx: Dictionary = fixture.value.ctx
	var target: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, s.ship.pos.map, {"x": 28, "y": 14})
	var path := Move.shortest_path(s, ctx, s.ship.pos, target.value); t.ok(path.ok and path.value != null, "shortest travel path")
	if not path.ok or path.value == null: return false
	var map := Grid.grid_of(ctx.world, s.ship.pos.map); var from: Dictionary = s.ship.pos.cell; var total := 0.0
	for cell in path.value.legs[0].cells:
		var step := Grid.step_cost(map.value, {"layer": "air", "mp": 100}, from, cell); total += float(step.value); from = cell
	var fuel: float = s.ship.fuel.cur; var day: float = s.clock.day
	t.eq(Move.cmd_sail(s, ctx, {"v": "sail", "to": target.value.cell}), {"ok": true}, "sail accepts route")
	t.eq(s.clock.day, day, "sail does not tick"); t.eq(s.ship.fuel.cur, fuel, "sail does not spend fuel")
	t.eq(finish(t, s, ctx), ceil(total / 100), "movement days ceil summed cost")
	t.eq(Compare.first_difference(s.ship.pos, target.value), "", "travel destination")
	for deep in [false, true]:
		fixture = sea(base, loaded); s = fixture.value.s; ctx = fixture.value.ctx; fuel = s.ship.fuel.cur
		if deep:
			s.patches["test-patch"] = {"id": "test-patch", "rift": "test-rift", "map": s.ship.pos.map, "cells": [{"x": 6, "y": 2}], "sinceDay": -56}; t.ok(Blight.rebuild_blight_index(s).ok, "deep test index")
		t.eq(Move.cmd_sail(s, ctx, {"v": "sail", "to": {"x": 6, "y": 2}}), {"ok": true}, "sail fuel fixture")
		var before_entries: int = s.ledger.entries.size(); t.eq(finish(t, s, ctx), 1, "one move day")
		var entries: Array = s.ledger.entries.slice(before_entries).filter(func(e: Dictionary) -> bool: return e.reason == "travel")
		t.eq(entries.size(), 1, "one fuel debit per actual move day"); t.eq(entries[0].delta, -2 if deep else -1, "deep doubles fuel")
		t.eq(s.ship.fuel.cur, fuel - (2 if deep else 1), "fuel pool tracks ledger"); t.eq(Ledger.check_ledger(s), [], "travel ledger invariant")
		var moved_day: float = s.clock.day; s.clock["day"] += 1; Move.move_daily3(s, ctx); t.eq(s.flags.shipMovedDay, moved_day, "waiting does not count movement")
	fixture = sea(base, loaded); s = fixture.value.s; ctx = fixture.value.ctx
	var before_copy := Clone.clone_value(s)
	if not before_copy.ok: t.ok(false, "move before-state clone"); return false
	var before: Dictionary = before_copy.value
	t.eq(Move.cmd_sail(s, ctx, {"v": "sail", "to": {"x": 20, "y": 2}}).ok, false, "blocked target rejected")
	t.eq(Compare.first_difference(s, before), "", "no route leaves state RNG unchanged")
	t.eq(Move.cmd_sail(s, ctx, {"v": "sail", "to": {"actor": "missing"}}).error, "unknown-actor", "unknown actor rejected")
	t.eq(Move.cmd_dock(s, ctx, {"v": "dock"}).error, "no-place", "field cannot dock")
	t.eq(Move.cmd_sail(s, ctx, {"v": "sail", "to": {"x": 58, "y": 2}}).ok, true, "long route")
	s["pendingChoices"] = [{"text": "pending", "choices": []}]
	before_copy = Clone.clone_value(s)
	if not before_copy.ok: t.ok(false, "move pending-state clone"); return false
	before = before_copy.value; t.ok(Move.move_daily3(s, ctx).ok, "pending freezes move"); t.eq(Compare.first_difference(s, before), "", "pending choices freeze position fuel and RNG")
	s["pendingChoices"] = []; t.eq(Move.cmd_drift(s, ctx, {"v": "drift"}).ok, true, "drift stops"); t.eq(s.ship.mpCarry, 0, "stop clears carry")
	return true
