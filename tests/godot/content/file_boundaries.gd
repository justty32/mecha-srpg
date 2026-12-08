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
	for name in ["numbers-and-unicode.json", "unpaired-high.txt", "unpaired-low.txt", "trailing-comma.txt"]:
		var path: String = "res://tests/godot/content/" + name
		var memory := Files.parse_json(FileAccess.get_file_as_string(path))
		var disk := Files.read_json(path)
		t.eq(memory, disk, "memory parser matches file parser: " + name)
	for source in ["null", "false", "0", "[]", "{}", "\"value\""]:
		t.ok(Files.parse_json(source).ok, "memory parser accepts JSON root: " + source)
	for source in ["", "[1,]", "{\"a\":1,}", "01", "NaN", "true false", "\"line\nfeed\""]:
		t.ok(not Files.parse_json(source).ok, "memory parser rejects invalid syntax: " + source)
	var roll := Files.parse_json("60.711465240456164")
	var arithmetic: float = 2607537577.0 / 4294967296.0 * 100.0
	var parsed_bits := PackedFloat64Array([roll.value]).to_byte_array().hex_encode()
	var arithmetic_bits := PackedFloat64Array([arithmetic]).to_byte_array().hex_encode()
	print("ROLL_NUMBER_PROBE parsed=", parsed_bits, " arithmetic=", arithmetic_bits)
	t.eq(arithmetic_bits, "0000024b115b4e40", "PCG roll exact binary arithmetic")
	t.eq(parsed_bits, "0000024b115b4e40", "JSON preserves ordinary PCG roll binary64")
	return true
