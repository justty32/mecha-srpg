extends RefCounted
const Canonical = preload("res://game/core/canonical_json.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func first_difference(actual: Variant, expected: Variant, at: String = "$") -> String:
	return _compare(actual, expected, at, {"actual": [], "expected": [], "actualBuckets": {}, "expectedBuckets": {}, "paths": []})

static func _compare(actual: Variant, expected: Variant, at: String, context: Dictionary) -> String:
	if actual is Dictionary and expected is Dictionary:
		for key: Variant in actual:
			if typeof(key) != TYPE_STRING: return "%s: actual dictionary key must be String (%s)" % [at, typeof(key)]
		for key: Variant in expected:
			if typeof(key) != TYPE_STRING: return "%s: expected dictionary key must be String (%s)" % [at, typeof(key)]
		var pair := _pair(actual, expected, at, context)
		if pair.error != "": return pair.error
		if pair.seen: return ""
		var keys: Array = actual.keys()
		for key in expected:
			if key not in keys: keys.append(key)
		keys.sort()
		for key in keys:
			if not actual.has(key): return "%s.%s: missing actual key" % [at, key]
			if not expected.has(key): return "%s.%s: unexpected actual key" % [at, key]
			var diff := _compare(actual[key], expected[key], "%s.%s" % [at, key], context)
			if diff != "": return diff
		return ""
	if actual is Array and expected is Array:
		var pair := _pair(actual, expected, at, context)
		if pair.error != "": return pair.error
		if pair.seen: return ""
		if actual.size() != expected.size(): return "%s.length: actual=%s expected=%s" % [at, actual.size(), expected.size()]
		for i in actual.size():
			var diff := _compare(actual[i], expected[i], "%s[%s]" % [at, i], context)
			if diff != "": return diff
		return ""
	if (actual is int or actual is float) and (expected is int or expected is float):
		var equal := false
		if actual is int and expected is int:
			equal = actual == expected
		elif actual is float and expected is float:
			equal = is_nan(actual) and is_nan(expected) or actual == expected and _negative_zero(actual) == _negative_zero(expected)
		else:
			var integer: int = actual if actual is int else expected
			var number: float = expected if actual is int else actual
			# 2^63 不能安全轉回 int；下界 -2^63 可以。不能先把整數轉float而丟失最低位元。
			equal = is_finite(number) and not _negative_zero(number) and number >= -9223372036854775808.0 and number < 9223372036854775808.0 and float(integer) == number and int(number) == integer
		return "" if equal else "%s: actual=%s expected=%s" % [at, actual, expected]
	if typeof(actual) != typeof(expected) or actual != expected: return "%s: actual=%s expected=%s" % [at, str(actual).left(120), str(expected).left(120)]
	return ""

static func _pair(actual: Variant, expected: Variant, at: String, context: Dictionary) -> Dictionary:
	var actual_key: int = Clone._identity_bucket(actual)
	var expected_key: int = Clone._identity_bucket(expected)
	var ai := _identity_index(actual, context.actual, context.actualBuckets.get(actual_key, []))
	var ei := _identity_index(expected, context.expected, context.expectedBuckets.get(expected_key, []))
	if ei >= 0:
		if ai != ei: return {"seen": false, "error": "%s: expected alias split; first at %s" % [at, context.paths[ei]]}
		return {"seen": true, "error": ""}
	if ai >= 0: return {"seen": false, "error": "%s: distinct expected containers merged; first at %s" % [at, context.paths[ai]]}
	var index: int = context.actual.size()
	context.actual.append(actual); context.expected.append(expected); context.paths.append(at)
	context.actualBuckets.get_or_add(actual_key, []).append(index)
	context.expectedBuckets.get_or_add(expected_key, []).append(index)
	return {"seen": false, "error": ""}

static func _identity_index(value: Variant, originals: Array, candidates: Array) -> int:
	for index: int in candidates:
		if is_same(value, originals[index]): return index
	return -1

static func _negative_zero(value: float) -> bool:
	if value != 0.0: return false
	var bytes := PackedByteArray(); bytes.resize(8); bytes.encode_double(0, value)
	return bytes.decode_u32(4) == 0x80000000

static func check(t: RefCounted, actual: Variant, expected: Variant, label: String) -> bool:
	var diff := first_difference(actual, expected)
	t.eq(diff, "", label + " first field difference")
	var a := Canonical.canonical_json(actual); var b := Canonical.canonical_json(expected)
	t.ok(a.ok and b.ok, label + " canonical encodable")
	if not a.ok or not b.ok: return false
	t.eq(Canonical.fnv1a64(a.value), Canonical.fnv1a64(b.value), label + " complete canonical hash")
	return diff == "" and a.value == b.value
