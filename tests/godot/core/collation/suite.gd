extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const AIOracle = preload("res://tests/godot/ai/oracle.gd")
const VECTORS := "res://tests/godot/oracles/collation/vectors.json"
const EDGES := "res://tests/godot/oracles/collation/edge_vectors.json"


static func run(t: RefCounted) -> bool:
	var sample: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(VECTORS))
	print("BEGIN collation mode vectors")
	for mode: String in sample.modes:
		var expected: Dictionary = sample.modes[mode]
		var compare := Callable(Collation, mode + "_compare")
		for pair: Array in expected.pairs + expected.advanced:
			t.eq(compare.call(pair[0], pair[1]), int(pair[2]), "%s %s vs %s" % [mode, pair[0], pair[1]])
		var names: Array = sample.names.duplicate()
		Collation.stable_sort(names, func(a: String, b: String) -> bool: return compare.call(a, b) < 0)
		t.eq(names, expected.names, mode + " 12 個正式機體順序")
		var order := _sort_indices(expected.stableInput, compare)
		_check_order(t, order, expected.stable, mode + " 等值字串保留來源位置")
	print("END collation mode vectors")
	print("BEGIN collation legacy ASCII 486")
	var original := AIOracle.read("search")
	t.ok(original.get("ok", false), "既有原版 AI oracle 可讀")
	if not original.get("ok", false):
		return false
	var ascii: Array = original.value.collation.input.duplicate()
	Collation.stable_sort(ascii, func(a: String, b: String) -> bool: return Collation.default_compare(a, b) < 0)
	t.eq(ascii, original.value.collation.sorted, "完整 486 項 AI 原序")
	print("END collation legacy ASCII 486")
	print("BEGIN collation Unicode edges")
	var edges: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EDGES))
	for mode: String in edges.modes:
		var expected: Dictionary = edges.modes[mode]
		var compare := Callable(Collation, mode + "_compare")
		for i in edges.pairs.size():
			var pair: Array = edges.pairs[i]
			t.eq(compare.call(pair[0], pair[1]), int(expected.signs[i]), "%s edge pair %d" % [mode, i])
		var order := _sort_indices(edges.input, compare)
		_check_order(t, order, expected.order, mode + " edge stable position")
	print("END collation Unicode edges")
	return true


static func _sort_indices(input: Array, compare: Callable) -> Array:
	var order := range(input.size())
	Collation.stable_sort(order, func(a: int, b: int) -> bool: return compare.call(input[a], input[b]) < 0)
	return order


static func _check_order(t: RefCounted, actual: Array, expected: Array, label: String) -> void:
	t.eq(actual.size(), expected.size(), label + " length")
	for i in mini(actual.size(), expected.size()):
		var idx: float = expected[i]
		var valid := idx >= 0 and idx < expected.size() and idx == floorf(idx)
		t.ok(valid and float(actual[i]) == idx, "%s %d" % [label, i])
