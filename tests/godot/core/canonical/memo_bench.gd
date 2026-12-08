extends RefCounted

const Canonical = preload("res://game/core/canonical_json.gd")

static func run(t) -> bool:
	var values: Array = []
	var expected := PackedStringArray()
	for index: int in 16:
		values.append_array([0.5, 0.8, 0.2])
		expected.append_array(["0.5", "0.8", "0.2"])
	var started := Time.get_ticks_usec()
	var encoded := Canonical.canonical_json(values)
	var elapsed := Time.get_ticks_usec() - started
	t.eq(encoded, {"ok": true, "value": "[" + ",".join(expected) + "]"}, "memo preserves repeated fractional bytes")
	print("CANONICAL_BENCH values=48 distinct=3 elapsed_us=", elapsed,
		" sha256=", encoded.get("value", "").sha256_text())
	return true
