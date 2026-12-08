extends SceneTree
const Support = preload("res://tests/godot/test_support.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const CodecCases = preload("res://tests/godot/ops/content/codec_cases.gd")

func _initialize() -> void:
	var t := Support.new(); var scripts: Array = []
	t.ok(Compare.first_difference(9007199254740993, 9007199254740992) != "", "comparator exact int regression")
	t.ok(Compare.first_difference(9007199254740993, 9007199254740992.0) != "", "comparator int float precision regression")
	t.eq(Compare.first_difference(0, 0.0), "", "comparator int float zero")
	t.ok(Compare.first_difference(9223372036854775807, 9223372036854775808.0) != "", "comparator int64 conversion upper bound")
	var zero_bits := PackedByteArray(); zero_bits.resize(8); zero_bits.encode_u32(4, 0x80000000)
	var negative_zero: float = zero_bits.decode_double(0)
	zero_bits.encode_double(0, negative_zero)
	t.eq(zero_bits.decode_u32(4), 0x80000000, "comparator fixture negative zero signbit")
	t.ok(Compare.first_difference(0.0, negative_zero) != "", "comparator distinguishes float zero signs")
	t.ok(Compare.first_difference(0, negative_zero) != "", "comparator int zero differs from native negative zero")
	t.eq(Compare.first_difference(NAN, NAN), "", "comparator Object.is NaN")
	t.ok(Compare.first_difference({&"key": 1}, {"key": 1}) != "", "comparator rejects actual StringName key")
	t.ok(Compare.first_difference({"key": 1}, {&"key": 1}) != "", "comparator rejects expected StringName key")
	var expected_shared := {"value": 1}; var actual_shared := {"value": 1}
	t.eq(Compare.first_difference({"a": {"value": 1}, "b": {"value": 1}}, {"a": {"value": 1}, "b": {"value": 1}}), "", "comparator distinct equal-valued containers stay distinct")
	t.eq(Compare.first_difference({"a": actual_shared, "b": actual_shared}, {"a": expected_shared, "b": expected_shared}), "", "comparator matching alias graph")
	t.ok("alias split" in Compare.first_difference({"a": {"value": 1}, "b": {"value": 1}}, {"a": expected_shared, "b": expected_shared}), "comparator detects lost source alias")
	t.ok("containers merged" in Compare.first_difference({"a": actual_shared, "b": actual_shared}, {"a": {"value": 1}, "b": {"value": 1}}), "comparator detects false merge of distinct source containers")
	var expected_array: Array = [1]; var actual_array: Array = [1]
	t.eq(Compare.first_difference([actual_array, actual_array], [expected_array, expected_array]), "", "comparator matching array alias graph")
	t.ok(Compare.first_difference([[1], [1]], [expected_array, expected_array]) != "", "comparator lost array alias")
	t.ok(Compare.first_difference([actual_array, actual_array], [[1], [1]]) != "", "comparator false array alias")
	var expected_cycle: Dictionary = {}; expected_cycle["self"] = expected_cycle
	var actual_cycle: Dictionary = {}; actual_cycle["self"] = actual_cycle
	t.eq(Compare.first_difference(actual_cycle, expected_cycle), "", "comparator revisited equal cycle terminates")
	actual_cycle.erase("self"); expected_cycle.erase("self")
	if "--ops-codec-probe" in OS.get_cmdline_user_args():
		t.eq(CodecCases.run(t), true, "shared codec complete probe")
		print("RESULT shared codec passed=%s failed=%s" % [t.passed, t.failed])
		quit(0 if t.failed == 0 else 1)
		return
	for domain: String in ["state", "content", "world"]:
		var root: String = "res://tests/godot/ops/" + domain; var dir := DirAccess.open(root)
		if dir == null: t.ok(false, "test folder exists " + root); continue
		var names := dir.get_files(); names.sort()
		for name: String in names:
			if not name.ends_with(".gd") or domain == "content" and name == "compile.gd": continue
			var path: String = root.path_join(name); print("OPS_TEST_COMPILE ", path)
			var script: Variant = load(path)
			t.ok(script is GDScript and script.can_instantiate(), "test compiles " + path); scripts.append(script)
	print("RESULT foundation test compile passed=%s failed=%s" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
