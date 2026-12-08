extends RefCounted

const Files = preload("res://game/platform/content_files.gd")


static func run(t) -> bool:
	var parsed := Files.read_json("res://tests/godot/content/numbers-and-unicode.json")
	t.ok(parsed.ok, "paired Unicode escapes and tiny numbers are valid")
	if not parsed.ok:
		return false
	t.eq(parsed.value.paired, "😀", "paired escapes preserve the scalar value")
	t.eq(parsed.value.literal, r"\ud800 5e-324", "literal escaped slash and number text stay strings")
	t.eq(parsed.value["\u0001binary64:0"], "\u0001binary64:0", "numeric restoration preserves marker-like content")
	var expected := ["0100000000000000", "0100000000000080", "0000000000000000",
		"0100000000000000", "0000000000001000", "ffffffffffff0f00", "0000000000003000"]
	for i in expected.size():
		var bytes := PackedByteArray()
		bytes.resize(8)
		bytes.encode_double(0, parsed.value.tiny[i])
		t.eq(bytes.hex_encode(), expected[i], "decimal binary64 boundary %d" % i)
	for name in ["unpaired-high", "unpaired-low"]:
		t.ok(not Files.read_json("res://tests/godot/content/%s.txt" % name).ok, name + " surrogate rejected")
	return true
