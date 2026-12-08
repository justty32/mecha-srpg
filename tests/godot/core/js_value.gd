extends RefCounted

const JsValue = preload("res://game/core/js_value.gd")
const Files = preload("res://game/platform/content_files.gd")
const Codec = preload("res://tests/godot/value_codec.gd")


static func run(t: Variant) -> bool:
	var source := Files.read_json("res://tests/godot/oracles/core/js-value.json")
	t.ok(source.ok, "read independent SameValueZero source vectors")
	if not source.ok:
		return false
	var decoded := Codec.decode(source.value.values)
	t.ok(decoded.ok, "decode shared source identities")
	if not decoded.ok:
		return false
	var values: Array = decoded.value
	t.eq(values.size(), 21, "SameValueZero fixed source coverage")
	for left in range(values.size()):
		for right in range(values.size()):
			var expected: bool = source.value.matches[left][right]
			t.eq(JsValue.same_value_zero(values[left], values[right]), expected, "SameValueZero %d/%d" % [left, right])
			t.eq(JsValue.includes([values[left]], values[right]), expected, "includes %d/%d" % [left, right])
	for pair: Array in [[1, 1.0], [0, -0.0], [9007199254740992, float(9007199254740992)],
			[-9223372036854775808, -9223372036854775808.0]]:
		t.ok(JsValue.same_value_zero(pair[0], pair[1]) and JsValue.same_value_zero(pair[1], pair[0]), "exact mixed numeric match")
	for pair: Array in [[9007199254740993, float(9007199254740992)],
			[9223372036854775807, 9223372036854775808.0], [1, 1.25], [0, NAN], [0, INF]]:
		t.ok(not JsValue.same_value_zero(pair[0], pair[1]) and not JsValue.same_value_zero(pair[1], pair[0]), "mixed numeric mismatch is not rounded away")
	t.ok(not JsValue.includes([], null), "empty includes does not match")
	return true
