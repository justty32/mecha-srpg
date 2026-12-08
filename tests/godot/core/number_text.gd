extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const NumberText = preload("res://game/core/number_text.gd")
const Result = preload("res://game/core/result.gd")

const VECTORS := "res://tests/godot/oracles/sim/vectors/number-text.json"


static func run(t: Variant) -> bool:
	var loaded := Files.read_json(VECTORS)
	if not Result.is_ok(loaded):
		t.eq(loaded.get("error"), null, "read independent Node Number vectors")
		return false
	for row in loaded.value.rows:
		var got := NumberText.number(row.text)
		var expected: String = row.bits
		t.eq("NaN" if is_nan(got) else _bits(got), expected, "Node Number %s" % row.text.left(35))
	var max_safe := 9007199254740991
	for value: Variant in [max_safe, -max_safe, float(max_safe), -float(max_safe), 0.0, -0.0]:
		t.ok(NumberText.is_safe_integer(value), "safe integer %s" % str(value))
	for value: Variant in [max_safe + 1, -max_safe - 1, float(max_safe + 1), -float(max_safe + 1),
			INF, -INF, NAN, 0.5, true, null, "1"]:
		t.ok(not NumberText.is_safe_integer(value), "unsafe integer %s" % str(value))
	return true


static func _bits(value: float) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, value)
	return bytes.hex_encode()
