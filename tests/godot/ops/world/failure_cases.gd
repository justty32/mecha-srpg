extends RefCounted
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Events = preload("res://game/ops/state/events.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Rifts = preload("res://game/ops/world/rifts.gd")
const Patches = preload("res://game/ops/world/patches.gd")
const ContentDB = preload("res://game/content/content_db.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Check = preload("res://game/ops/content/check.gd")

# 明確注入 require 失敗，驗原版 throw 前的寫入順序；不替代合法內容整合。
class FaultWorld extends RefCounted:
	var defs: Dictionary
	var limits: Dictionary
	var calls: Dictionary = {}
	func _init(values: Dictionary, fail_after: Dictionary = {}) -> void:
		defs = values; limits = fail_after
	func get_def(kind: String, _id: String) -> Variant: return defs.get(kind)
	func all(kind: String) -> Array: return [defs[kind]] if defs.has(kind) else []
	func require_def(kind: String, _id: String) -> Dictionary:
		calls[kind] = calls.get(kind, 0) + 1
		if not defs.has(kind) or calls[kind] > limits.get(kind, INF): return Result.failure("forced missing " + kind)
		return Result.success(defs[kind])

static func run(t: RefCounted) -> bool:
	if not _checker_order(t): return false
	var s := {"maps": {"m": {"blight": {"old": {}}}, "n": {"blight": {"old": {}}}}, "patches": {
		"p1": {"id": "p1", "rift": "r1", "map": "m", "cells": [{"x": 0, "y": 0}]},
		"p2": {"id": "p2", "rift": "r2", "map": "m", "cells": [{"x": 1, "y": 0}, {"x": 0, "y": 0}]}}}
	t.eq(Blight.rebuild_blight_index(s).error, "overlapping blight: m/0,0", "index overlap exact source error")
	t.eq(s.maps.m.blight, {"0,0": {"rift": "r1", "patch": "p1"}, "1,0": {"rift": "r2", "patch": "p2"}}, "index overlap retains source written prefix")
	t.eq(s.maps.n.blight, {}, "index overlap cleared all maps first")
	s.patches.p2["map"] = "missing"
	t.eq(Blight.rebuild_blight_index(s).error, "missing blight map: missing", "index missing map exact source error")
	t.eq(s.maps.m.blight, {"0,0": {"rift": "r1", "patch": "p1"}}, "index missing map retains source prefix")
	var r := _rift(); var state := _state(); var missing := FaultWorld.new({})
	t.eq(Rifts.phase(state, _ctx(state, missing), r, "sealed").ok, false, "phase calendar failure propagates")
	t.eq(r.phase, "sealed", "phase changes before next spring failure")
	t.eq(r.nextCheck, 99, "failed next spring leaves previous check")
	var defs := {"calendar": {"daysPerMonth": 28, "spring": [1, 15]}, "action": {"rules": {"pressure": {"sealedRelief": 12}, "blight": {"ruinChance": 1, "seedTables": {}}}}, "rift": {"family": "insect"}}
	var second_calendar := FaultWorld.new(defs, {"calendar": 1})
	r = _rift(); state = _state()
	t.eq(Rifts.phase(state, _ctx(state, second_calendar), r, "sealed").error, "forced missing calendar", "sealed second calendar failure propagates")
	t.eq(state.pressure, 88, "sealed deducts pressure before second calendar failure")
	t.eq(r.nextCheck, 14, "sealed next check precedes second calendar failure")
	t.eq(r.has("recedeDay"), false, "sealed missing calendar does not write recede day")
	t.eq(state.log, [], "sealed failed dependency emits no phase event")
	var no_event := FaultWorld.new(defs); r = _rift(); state = _state()
	state.places["site"] = {"dyn": {"kind": "rift-site"}}
	var rng_before: Dictionary = state.rng.duplicate()
	t.eq(Rifts.close(state, _ctx(state, no_event), r).error, "forced missing event", "ruin seed missing propagates")
	t.eq(state.places.site.dyn.kind, "ruin", "ruin kind changes before missing seed event")
	t.eq(state.places.site.dyn.has("ruin"), false, "failed ruin seed leaves no ruin record")
	t.ok(state.rng != rng_before, "ruin chance RNG consumed before missing seed event")
	t.eq(state.log.size(), 1, "close phase event precedes ruin failure")
	state = _state(); state["maps"] = {"m": {"blight": {"0,0": {"rift": "gone", "patch": "p"}}}}
	state["patches"] = {"p": {"id": "p", "rift": "gone", "map": "m", "cells": [{"x": 0, "y": 0}]}}
	t.eq(Patches.remove_patch(state, _ctx(state, missing), "p").ok, false, "orphan patch literal undefined payload rejects event")
	t.eq(state.patches.has("p"), false, "orphan patch removed before failed event")
	t.eq(state.maps.m.blight, {}, "orphan patch index removed before failed event")
	t.eq(state.log, [], "orphan patch event not silently repaired by dropping undefined keys")
	return true

static func _checker_order(t: RefCounted) -> bool:
	var core := ContentDB.create_content_db([], {}, {}, {})
	if not core.ok: t.ok(false, "checker order real core factory"); return false
	var terrain := {"id": "probe:wterrain/plain", "airCost": 10, "groundCost": 10}
	var valid := {"id": "probe:map/valid", "width": 4, "height": 1, "legend": {".": terrain.id}, "base": {"rows": [".4"]}}
	var invalid := {"id": "probe:map/order", "width": 4, "height": 1, "legend": {".": terrain.id}, "base": {"rows": [".3"]}}
	var place := {"id": "probe:place/order", "map": valid.id, "at": {"x": 999, "y": 0}, "kind": "city", "services": [], "tags": []}
	var action := {"id": "probe:action/order", "effects": [], "lordScript": {}}
	var made := WorldDB.create_world_db([{"id": "probe"}], {"map": {valid.id: valid, invalid.id: invalid}, "wterrain": {terrain.id: terrain}, "place": {place.id: place}, "action": {action.id: action}})
	if not made.ok: t.ok(false, "checker order real world factory"); return false
	var errors: Array = Check.check_world(core.value, made.value).errors
	var grid_index := errors.find_custom(func(e: String) -> bool: return e.begins_with(invalid.id + ":"))
	var lord_index := errors.find_custom(func(e: String) -> bool: return e.begins_with(action.id + ".lordScript.lord:"))
	var place_index := errors.find_custom(func(e: String) -> bool: return e.begins_with(place.id + ": cell"))
	t.ok(grid_index >= 0 and lord_index > grid_index and place_index > lord_index, "checker errors keep source grid lord place order")
	return true

static func _state() -> Dictionary:
	return {"clock": {"day": 0, "dom": 1}, "calendar": "calendar/tide", "pressure": 100, "places": {}, "rifts": {}, "contracts": {}, "log": [], "rng": Rng.create_rng(7).value}

static func _rift() -> Dictionary:
	return {"id": "r", "site": "site", "family": "rift/insect", "phase": "opening", "fedCount": 0, "nextCheck": 99, "patches": []}

static func _ctx(s: Dictionary, world: RefCounted) -> Dictionary:
	return {"world": world, "emit": func(type: String, payload: Dictionary) -> Dictionary: return Events.emit(s, type, payload)}
