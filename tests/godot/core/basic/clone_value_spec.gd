extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func run(t) -> bool:
	var shared := {"value": 1, "missing": Undefined.value()}
	var array: Array = [shared]
	var source := {"left": shared, "right": shared, "array": array, "nil": null,
		"nonfinite": [NAN, INF, -INF], "zero": -0.0}
	source["self"] = source
	array.append(array)
	var result := Clone.clone_value(source)
	t.ok(result.ok, "clone_value accepts pure graph")
	if not result.ok:
		return false
	var copy: Dictionary = result.value
	t.ok(is_same(copy, copy.self), "clone_value dictionary cycle")
	t.ok(is_same(copy.array, copy.array[1]), "clone_value array cycle")
	t.ok(is_same(copy.left, copy.right) and is_same(copy.left, copy.array[0]), "clone_value aliases")
	t.ok(not is_same(copy.left, source.left), "clone_value detached graph")
	t.ok(Undefined.is_undefined(copy.left.missing) and copy.nil == null, "clone_value undefined and null")
	t.ok(is_nan(copy.nonfinite[0]) and copy.nonfinite[1] == INF and copy.nonfinite[2] == -INF, "clone_value nonfinite")
	t.eq(PackedFloat64Array([copy.zero]).to_byte_array().hex_encode(), "0000000000000080", "clone_value negative zero")
	copy.left["value"] = 2
	t.eq(copy.right.value, 2, "clone_value shared mutation")
	t.eq(source.left.value, 1, "clone_value source unchanged")
	source.erase("self")
	copy.erase("self")
	array.remove_at(1)
	copy.array.remove_at(1)
	var separate := {"first": {"x": []}, "second": {"x": []}}
	var distinct := Clone.clone_value(separate)
	t.ok(distinct.ok, "clone_value accepts equal distinct containers")
	t.ok(not is_same(distinct.value.first, distinct.value.second), "equal dictionaries keep distinct identity")
	t.ok(not is_same(distinct.value.first.x, distinct.value.second.x), "equal arrays keep distinct identity")
	for bad: Variant in [func(): return 0, RefCounted.new(), Resource.new(), PackedInt32Array([1]), {1: "bad key"}]:
		t.ok(not Clone.clone_value(bad).ok, "clone_value rejects unsupported input")
	return true
