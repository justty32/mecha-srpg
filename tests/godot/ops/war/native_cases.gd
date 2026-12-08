extends RefCounted

const Merc = preload("res://game/ops/war/merc.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Resolve = preload("res://game/ops/war/resolve.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Replay = preload("res://tests/godot/oracles/ops/services/replay.gd")
const Rng = preload("res://game/core/rng.gd")
const WorldAdapter = preload("res://tests/godot/oracles/ops/services/world_adapter.gd")
const FailureOrder = preload("res://tests/godot/ops/war/failure_order_cases.gd")
const ModelParameterCases = preload("res://tests/godot/ops/war/model_parameter_cases.gd")

static func run(t: RefCounted) -> bool:
	var negative_zero: float = Replay._make_negative_zero()
	t.ok(Replay._negative_zero(negative_zero), "negative zero fixture has IEEE sign bit")
	t.ok(Replay._difference(9007199254740993, 9007199254740992.0) != "", "oracle comparator rejects rounded-away integer difference")
	t.ok(Replay._difference(9007199254740992.0, 9007199254740993) != "", "oracle comparator rejects reverse rounded integer difference")
	t.eq(Replay._difference(0, 0.0), "", "oracle comparator accepts exact integral float zero")
	t.ok(Replay._difference(0.0, negative_zero) != "", "oracle comparator rejects positive versus negative zero")
	t.ok(Replay._difference(0, negative_zero) != "", "oracle comparator rejects int zero versus negative float zero")
	t.eq(Replay._difference(NAN, NAN), "", "oracle comparator accepts NaN pair like Object.is")
	var record_roots: Dictionary = Replay._decode_records([
		{"a": {"value": 1}, "b": {"$opsValue": "reference", "path": "/a"}},
		{"a": {"value": 2}, "b": {"$opsValue": "reference", "path": "/a"}, "fraction": {"$opsValue": "binary64", "bits": "000000000000d03f"}}
	])
	if not record_roots.ok: t.ok(false, "oracle per-record codec decode succeeded"); return true
	t.ok(is_same(record_roots.value[0].a, record_roots.value[0].b) and is_same(record_roots.value[1].a, record_roots.value[1].b), "oracle codec references are relative to each record root")
	t.ok(not is_same(record_roots.value[0].a, record_roots.value[1].a), "oracle codec references do not merge records")
	t.eq(record_roots.value[1].fraction, 0.25, "oracle codec binary64 fraction survives transport")
	t.eq(Replay._decode_records([{"a": {"$opsValue": "reference", "path": "/missing"}}]).ok, false, "oracle codec malformed record reference rejects")
	var shared: Dictionary = {"value": 1}
	var graph: Dictionary = {"a": shared, "b": shared}
	var encoded_graph: Dictionary = {"a": {"value": 1}, "b": {"$reference": "/a"}}
	t.eq(Replay._difference_encoded(graph, encoded_graph), "", "oracle graph preserves shared alias")
	t.ok(Replay._difference_encoded({"a": {"value": 1}, "b": {"value": 1}}, encoded_graph) != "", "oracle graph rejects equal values with lost alias")
	t.ok(Replay._difference_encoded(graph, {"a": {"value": 1}, "b": {"value": 1}}) != "", "oracle graph rejects merging distinct equal containers")
	var decoded_graph: Dictionary = Replay._decode(encoded_graph, {})
	if not decoded_graph.ok: t.ok(false, "oracle graph decode succeeded"); return true
	t.ok(is_same(decoded_graph.value.a, decoded_graph.value.b), "oracle graph decoder preserves alias")
	var decoded_zero: Dictionary = Replay._decode({"$number": "-0"}, {})
	t.ok(decoded_zero.ok and Replay._negative_zero(decoded_zero.value), "oracle negative zero marker decodes losslessly")
	t.eq(Replay._decode({"$reference": "/missing"}, {}).ok, false, "oracle decoder rejects unresolved reference")
	var invalid_adapter: Dictionary = WorldAdapter.create_adapter({"packs": [], "tables": {"bad": func() -> void: pass}, "lookups": {}, "requires": {}})
	t.eq(invalid_adapter.ok, false, "oracle WorldDB factory rejects uncloneable input")
	var valid_adapter: Dictionary = WorldAdapter.create_adapter({"packs": [], "tables": {}, "lookups": {}, "requires": {}})
	t.ok(valid_adapter.ok and valid_adapter.value.all("place").is_empty(), "oracle WorldDB factory creates empty adapter")
	var cyclic: Dictionary = {}; cyclic["self"] = cyclic
	t.eq(Replay._difference_encoded(cyclic, {"self": {"$reference": ""}}), "", "oracle graph compares captured cycle without expansion")
	cyclic.erase("self")
	t.eq(Replay._difference(42, 42), "", "oracle comparator compares integers exactly")
	t.ok(Replay._difference({&"key": 1}, {"key": 1}) != "", "oracle comparator rejects StringName data keys")
	t.eq(Resolve.engage_factors(0, 0.7), {"progress": 0.05, "loss": 0.25, "enemyLoss": 0.05}, "zero force ratio preserves JS Infinity clamp")
	t.eq(Resolve.engage_factors(negative_zero, 0.7).loss, 0.03, "negative zero preserves JS negative Infinity clamp")
	var seeded: Dictionary = Rng.create_rng(3)
	if not seeded.ok: t.ok(false, "resolve clone RNG"); return true
	var original_rng: Dictionary = seeded.value.duplicate()
	var clone_op: Dictionary = {"progress": 0, "enemyStr": 100, "engagesLeft": 2, "force": {"morale": 0, "supply": 100, "units": [{"model": "m", "count": 100, "readiness": 1}]}}
	var note: Dictionary = {"value": 2}
	clone_op["first"] = note; clone_op["second"] = note
	var resolved: Dictionary = Resolve.resolve_engage(clone_op, seeded.value)
	if not resolved.ok: t.ok(false, "resolve graph clone succeeded"); return true
	t.ok(is_same(resolved.value.first, resolved.value.second), "resolve clone preserves aliases")
	t.ok(not is_same(resolved.value.first, note), "resolve clone separates original containers")
	t.eq(clone_op.force.supply, 100, "resolve clone preserves original supply")
	clone_op["unsupported"] = func() -> void: pass
	t.eq(Resolve.resolve_engage(clone_op, seeded.value).ok, false, "resolve rejects uncloneable Callable")
	t.eq(seeded.value, original_rng, "resolve success and clone rejection consume no original RNG")
	clone_op.erase("unsupported")
	var encoded: String = Merc.force_unit_id("sortie-1", "friend", "base:model/機體!()", 2, true)
	t.eq(encoded, "sortie-1/force/friend/base%3Amodel%2F%E6%A9%9F%E9%AB%94!()/2/attached", "force identity matches encodeURIComponent bytes")
	t.eq(Merc.force_unit_id("s", "enemy", "m", 2.5), "s/force/enemy/m/2.5", "force index preserves JS Number string")
	t.eq(Merc.force_unit_model(encoded), {"ok": true, "value": "base:model/機體!()"}, "force identity URI round trip")
	t.eq(Merc.force_unit_model("no-force"), {"ok": true, "value": null}, "non-force identity nullable")
	for malformed: String in ["%", "%0G", "%C0%AF", "%ED%A0%80", "%F4%90%80%80", "%E4%B8"]:
		t.eq(Merc.force_unit_model("s/force/enemy/" + malformed + "/0"), {"ok": false, "error": "URI malformed"}, "force malformed URI " + malformed)
	var force: Dictionary = {"units": [{"model": "m", "count": 1, "readiness": 0}]}
	var incoming: Array = [{"model": "m", "count": 1, "readiness": 1}, {"model": "a", "count": 2, "readiness": 1}]
	var copy: Array = incoming.duplicate(true)
	Forces.merge_units(force, incoming)
	t.eq(force.units, [{"model": "a", "count": 2, "readiness": 1}, {"model": "m", "count": 2, "readiness": 0.5}], "force readiness weighted mean uses binary64")
	t.eq(incoming, copy, "merge preserves incoming units")
	var op: Dictionary = {"progress": 1, "force": {"morale": -2, "supply": 0, "units": []}}
	t.eq(Resolve.terminal_phase(op), "resolve", "progress terminal priority")
	op["progress"] = 0
	t.eq(Resolve.terminal_phase(op), "failed", "morale terminal priority")
	op.force["morale"] = 0
	t.eq(Resolve.terminal_phase(op), "aborted", "supply terminal")
	var r: Dictionary = {"state": "hostile", "value": -20, "grievances": []}
	t.eq(Relations.next_relation_state(r, false, false), "hostile", "hostile hysteresis inclusive")
	r["value"] = -19
	t.eq(Relations.next_relation_state(r, false, false), "tense", "hostile exits hysteresis")
	if FailureOrder.run(t) != true: t.ok(false, "source evaluation order cases completed")
	if ModelParameterCases.run(t) != true: t.ok(false, "source Number parameter cases completed")
	return true
