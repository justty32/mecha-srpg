extends RefCounted
const Actors = preload("res://game/ops/world/actors.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Rng = preload("res://game/core/rng.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Files = preload("res://game/platform/content_files.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

static func run(t: RefCounted) -> bool:
	var recorded := Files.read_json("res://tests/godot/oracles/ops/foundation/actor-cache.json")
	t.ok(recorded.ok, "actor cache source vectors exist")
	if not recorded.ok: return false
	t.eq(recorded.value.codec, Codec.VALUE_CODEC_VERSION, "actor cache source codec")
	var fixture := Codec.decode(recorded.value.fixture); var expected := Codec.decode(recorded.value.rows)
	if not fixture.ok or not expected.ok: t.ok(false, "actor cache source decodes"); return false
	var created := WorldDB.create_world_db(fixture.value.packs, fixture.value.tables)
	if not created.ok: t.ok(false, "actor cache real WorldDB factory"); return false
	var world: RefCounted = created.value; var ctx := {"world": world, "db": null}
	var actor: Dictionary = fixture.value.actor; var map_id: String = actor.pos.map
	var a := _state(map_id); var b := _state(map_id); _patch(a, 0, map_id); _patch(b, -1000, map_id)
	var rows: Array = []
	if not _observe_cost(t, rows, "a-shallow-first", _cost(a, ctx, actor)): return false
	if not _observe_cost(t, rows, "b-deep-first", _cost(b, ctx, actor)): return false
	var retained := Actors.actor_cost(a, ctx, actor)
	if not retained.ok: t.ok(false, "actor retained closure"); return false
	a.patches.p["sinceDay"] = -1000
	if not _observe_cost(t, rows, "a-same-day-same-count-mutation-stale", _cost(a, ctx, actor)): return false
	if not _observe_cost(t, rows, "b-alternate-keeps-own-cache", _cost(b, ctx, actor)): return false
	if not _observe_cost(t, rows, "a-revisit-after-b-still-stale", _cost(a, ctx, actor)): return false
	a.clock["day"] = 1
	if not _observe_cost(t, rows, "a-day-change-refreshes", _cost(a, ctx, actor)): return false
	if not _observe_cost(t, rows, "old-cost-closure-retains-snapshot", retained.value.call({"x": 1, "y": 0}, 10)): return false
	a.patches.p["sinceDay"] = 1
	if not _observe_cost(t, rows, "a-same-day-shallow-mutation-still-deep", _cost(a, ctx, actor)): return false
	a.patches["unindexed"] = {"id": "unindexed"}
	if not _observe_cost(t, rows, "a-count-change-refreshes", _cost(a, ctx, actor)): return false
	b.patches.p["sinceDay"] = 0
	if not _observe_cost(t, rows, "b-same-day-count-still-deep", _cost(b, ctx, actor)): return false
	b.clock["day"] = 1
	if not _observe_cost(t, rows, "b-day-change-refreshes", _cost(b, ctx, actor)): return false
	var route_state := _state(map_id); route_state.actors["a"] = actor
	var first := _plan(actor, route_state, ctx)
	if not first.ok: t.ok(false, "actor initial route"); return false
	var baseline := Clone.clone_value(first.value.path)
	if not baseline.ok: t.ok(false, "actor route baseline clone"); return false
	first.value.path[0]["x"] = 99; first.value.path.append({"x": 99, "y": 99})
	var again := _plan(actor, route_state, ctx)
	if not again.ok: t.ok(false, "actor cached route"); return false
	rows.append({"label": "path-returned-copy-isolated", "value": {"path": again.value.path, "baseline": baseline.value,
		"arrayDistinct": not is_same(first.value.path, again.value.path), "firstCellDistinct": not is_same(first.value.path[0], again.value.path[0])}})
	_patch(route_state, -1000, map_id)
	var stale := _plan(actor, route_state, ctx)
	if not stale.ok: t.ok(false, "actor same-day route"); return false
	rows.append({"label": "route-same-day-patch-count-change-keeps-cached-path", "value": stale.value.path})
	route_state.clock["day"] = 1
	var fresh := _plan(actor, route_state, ctx)
	if not fresh.ok: t.ok(false, "actor cross-day route"); return false
	rows.append({"label": "route-day-change-recomputes-around-deep", "value": fresh.value.path})
	t.eq(rows.size(), 14, "actor original cache 14 observations retained")
	t.eq(Compare.first_difference(rows, expected.value), "", "actor original cache source graph parity")
	if not _release_cases(t, world, ctx, actor, a, b, retained.value, fixture.value): return false
	var no_target := Clone.clone_value(actor)
	if not no_target.ok: t.ok(false, "actor no-target fixture clone"); return false
	no_target.value.erase("destination"); no_target.value.goal["target"] = Undefined.value()
	var empty := _state(map_id); empty.actors["a"] = no_target.value
	var planned := _plan(no_target.value, empty, ctx)
	if not planned.ok: t.ok(false, "actor own undefined target planning"); return false
	t.ok(planned.value.goal.has("target") and Undefined.is_undefined(planned.value.goal.target), "actor goal retains own undefined target")
	t.eq(planned.value.path, [], "actor undefined target has no path")
	empty.clock["day"] = 1
	planned = _plan(planned.value, empty, ctx)
	t.ok(planned.ok and planned.value.goal.has("target") and Undefined.is_undefined(planned.value.goal.target), "actor next-day undefined target consumer safe")
	return true

static func _release_cases(t: RefCounted, world: RefCounted, ctx: Dictionary, actor: Dictionary, a: Dictionary, b: Dictionary, retained: Callable, fixture: Dictionary) -> bool:
	var a_route := Actors.actor_path(a, ctx, actor, actor.goal.target); var b_route := Actors.actor_path(b, ctx, actor, actor.goal.target)
	if not a_route.ok or not b_route.ok: t.ok(false, "actor release seeds both route caches"); return false
	var snapshots := Clone.clone_value([a, b])
	if not snapshots.ok: t.ok(false, "actor release snapshots"); return false
	t.eq(Actors.forget_state_cache(a, world), {"depth": 1, "route": 1}, "actor release exact A counts")
	t.eq(_contains(world, "depth", a) or _contains(world, "route", a), false, "actor release removes only A identity")
	t.ok(_contains(world, "depth", b) and _contains(world, "route", b), "actor release retains B caches")
	t.eq(Compare.first_difference([a, b], snapshots.value), "", "actor cache release never changes state graphs")
	t.eq(retained.call({"x": 1, "y": 0}, 10).value, 14, "actor released old cost closure still works")
	t.eq(_cost(b, ctx, actor).value, 14, "actor B query still uses its cache")
	t.eq(Actors.forget_state_cache(a, world), {"depth": 0, "route": 0}, "actor repeated release no extra entries")
	var other := WorldDB.create_world_db(fixture.packs, fixture.tables)
	if not other.ok: t.ok(false, "actor second world factory"); return false
	var other_ctx := {"world": other.value, "db": null}
	var other_cost := _cost(a, other_ctx, actor)
	if not other_cost.ok: t.ok(false, "actor second world cache"); return false
	Actors.forget_state_cache(a, world)
	t.ok(_contains(other.value, "depth", a), "actor release scoped to specified world")
	Actors.forget_state_cache(a, other.value)
	var depth_count: int = world.get_meta("actor_depth_cache").size(); var route_count: int = world.get_meta("actor_route_cache").size()
	for iteration in 24:
		var temporary := _state(actor.pos.map)
		var cost := _cost(temporary, ctx, actor); var route := Actors.actor_path(temporary, ctx, actor, actor.goal.target)
		if not cost.ok or not route.ok: t.ok(false, "actor owned temporary cache " + str(iteration)); return false
		t.eq(Actors.forget_state_cache(temporary, world), {"depth": 1, "route": 1}, "actor temporary exact release " + str(iteration))
		t.eq(world.get_meta("actor_depth_cache").size(), depth_count, "actor depth entries bounded after owner release")
		t.eq(world.get_meta("actor_route_cache").size(), route_count, "actor route entries bounded after owner release")
	t.ok(_contains(world, "depth", b) and _contains(world, "route", b), "actor final externally retained B preserved")
	return true

static func _contains(world: RefCounted, kind: String, state: Dictionary) -> bool:
	for entry: Dictionary in world.get_meta("actor_%s_cache" % kind, []):
		if is_same(entry.state, state): return true
	return false

static func _observe_cost(t: RefCounted, rows: Array, label: String, sample: Dictionary) -> bool:
	t.ok(sample.ok, "actor cost vector " + label)
	if not sample.ok: return false
	# 此API的nullable成功值對應來源undefined；固定literal仍須保留own-key。
	rows.append({"label": label, "value": Undefined.value() if sample.value == null else sample.value})
	return true

static func _cost(s: Dictionary, ctx: Dictionary, actor: Dictionary) -> Dictionary:
	var cost := Actors.actor_cost(s, ctx, actor)
	return cost.value.call({"x": 1, "y": 0}, 10) if cost.ok else cost

static func _plan(actor: Dictionary, s: Dictionary, ctx: Dictionary) -> Dictionary:
	var rng := Rng.create_rng(7)
	return Actors.plan_actor(actor, s, ctx, rng.value) if rng.ok else rng

static func _state(map_id: String) -> Dictionary:
	return {"calendar": "probe:calendar/tide", "clock": {"day": 0, "dom": 1}, "patches": {}, "maps": {map_id: {"known": {}, "blight": {}}},
		"rifts": {}, "places": {}, "factions": {}, "actors": {}, "contracts": {}, "log": [], "ship": {"pos": {"map": map_id, "region": "", "cell": {"x": 0, "y": 2}}, "drifting": true}}

static func _patch(s: Dictionary, since: int, map_id: String) -> void:
	s.patches["p"] = {"id": "p", "rift": "r", "map": map_id, "cells": [{"x": 1, "y": 0}], "sinceDay": since}
	s.maps[map_id].blight["1,0"] = {"patch": "p", "rift": "r"}
