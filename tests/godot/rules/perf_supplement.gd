extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Rules = preload("res://game/rules/index.gd")
const State = preload("res://game/rules/state.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Log = preload("res://game/core/eventlog.gd")
const Result = preload("res://game/core/result.gd")
const Value = preload("res://tests/godot/rules/oracle_value.gd")

static func run(t: Variant) -> bool:
	var load_result := Files.load_content_dirs(["content/base"])
	t.eq(load_result.errors, [], "perf source content load")
	if not load_result.errors.is_empty():
		return true
	return run_cases(t, load_result.db)

static func run_cases(t: Variant, db: Variant) -> bool:
	var first := _state(t, db)
	var second := _state(t, db)
	var last := _state(t, db)
	if first.is_empty() or second.is_empty() or last.is_empty():
		return true
	_clone_and_mutate(t, first)
	_prediction_history(t, db, second)
	_query_snapshot(t, db, last)
	print("RULES_PERF_SUPPLEMENT complete")
	return true

static func _state(t: Variant, db: Variant) -> Dictionary:
	var created: Dictionary = Rules.create_battle(db, {
		"id": "perf-regression", "map": {"width": 7, "height": 5, "fill": "terrain/plain", "exits": []}, "objectives": [],
		"units": [
			{"id": "a", "owner": "blue", "frame": "frame/hound-mk2", "pos": {"x": 1, "y": 2},
				"persons": [{"id": "pilot", "def": "person/ren-kasai", "seat": "pilot"}]},
			{"id": "b", "owner": "red", "monster": {"species": "species/tidewolf", "grade": "D"}, "pos": {"x": 3, "y": 2}},
		],
	}, 1)
	t.ok(Result.is_ok(created), "perf source fixture")
	return created.value if Result.is_ok(created) else {}

static func _append(t: Variant, battle_log: Dictionary, entry: Dictionary) -> Dictionary:
	var appended := Log.append_event(battle_log, entry)
	t.ok(Result.is_ok(appended), "perf append event " + entry.type)
	return appended

static func _clone_and_mutate(t: Variant, s: Dictionary) -> void:
	s.persons.pilot.pools.ap["max"] = INF
	_append(t, s.log, {"round": 1, "type": "Moved", "payload": {"from": [1, 2], "to": [2, 2]}})
	var before := Clone.clone_value(s)
	t.ok(Result.is_ok(before), "perf original graph snapshot")
	if not Result.is_ok(before):
		return
	var copy := Clone.clone_battle_state(s)
	t.eq(Value.first_diff(copy, before.value), "", "perf clone full values and identities")
	copy.units.a.pos["x"] += 1
	copy.persons.pilot.pools.ap["cur"] -= 1
	copy.log.events[0].payload["from"][0] = 99
	copy.log.events[0]["type"] = "Changed"
	_append(t, copy.log, {"round": 2, "type": "Extra"})
	t.eq(Value.first_diff(s, before.value), "", "perf clone mutations leave whole source graph unchanged")

static func _prediction_history(t: Variant, db: Variant, s: Dictionary) -> void:
	for event: Dictionary in [
		{"round": 1, "type": "PersonDied", "payload": {"person": "pilot", "unit": "a"}},
		{"round": 1, "type": "ControlChanged", "payload": {"unit": "a", "from": "pilot", "to": "berserk"}},
		{"round": 2, "type": "Moved", "payload": {"unit": "a", "to": [1, 2]}},
		{"round": 2, "type": "ControlChanged", "payload": {"unit": "a", "from": "instinct", "to": "berserk"}},
	]:
		_append(t, s.log, event)
	s.units.a["controlMode"] = "berserk"
	s.rt.berserkFrom["a"] = "blue"
	var query: Variant = Adapter.create_rules_query(db)
	var full := Clone.clone_battle_state(s)
	var compact: Dictionary = query.prediction_state(s)
	t.eq(compact.log.events.size(), 3, "perf compact prediction keeps three relevant events")
	var full_start: int = full.log.events.size()
	var compact_start: int = compact.log.events.size()
	for copy: Dictionary in [full, compact]:
		var ctx := {"db": db, "s": copy}
		t.eq(Rules.kill_person(ctx, "pilot", "a"), null, "perf kill respects retained death event")
		t.eq(Rules.recover_berserk(ctx, "a"), null, "perf recover reads retained mode history")
		t.eq(copy.units.a.controlMode, "instinct", "perf recovers previous control")
		t.eq(copy.persons.pilot.get("seat", {}).get("mech"), "a", "perf retains pilot seat")
	t.eq(Value.first_diff(compact.log.events.slice(compact_start), full.log.events.slice(full_start)), "",
		"perf compact and full prediction append identical events")
	var compact_body := compact.duplicate()
	var full_body := full.duplicate()
	compact_body["log"] = null
	full_body["log"] = null
	t.eq(Value.first_diff(compact_body, full_body), "", "perf prediction state and RNG agree")
	var again: Dictionary = query.prediction_state(compact)
	var added := _append(t, again.log, {"round": 3, "type": "Extra"})
	if Result.is_ok(added):
		t.eq(added.value.seq, full.log.events.size(), "perf repeated compaction preserves event sequence")

static func _query_snapshot(t: Variant, db: Variant, s: Dictionary) -> void:
	var query: Variant = Adapter.create_rules_query(db)
	var snapshot: Variant = query.for_snapshot(s)
	var cells: Variant = snapshot.reachable(s, "a")
	t.ok(cells is Dictionary and not State.failed(cells) and not cells.is_empty(), "perf snapshot starts with reachable cells")
	if not cells is Dictionary or State.failed(cells):
		return
	var before: Dictionary = cells.duplicate()
	for key: String in cells:
		var xy := key.split(",")
		var to := {"x": xy[0].to_int(), "y": xy[1].to_int()}
		t.eq(Value.first_diff(snapshot.path_to(s, "a", to), query.path_to(s, "a", to)), "", "perf cache path " + key)
		cells[key] = -1
	t.eq(Value.first_diff(snapshot.reachable(s, "a"), before), "", "perf reachable result detaches mutable caller")
	s.persons.pilot.pools.ap["cur"] = 0
	t.eq(query.reachable(s, "a"), {}, "perf live query sees current AP")
	t.eq(query.for_snapshot(s).reachable(s, "a"), {}, "perf freshly built snapshot sees current AP")
	t.eq(snapshot.reachable(Clone.clone_battle_state(s), "a"), {}, "perf cache uses state identity")
