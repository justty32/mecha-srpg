extends RefCounted

static func run(t) -> bool:
	var direct := "a" + String.chr(0) + "b"
	var bytes := PackedByteArray([97, 0, 98])
	var decoded := bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string('"a\\u0000b"')
	for value: Variant in [direct, decoded, parsed]:
		var points: Array = []
		for index: int in value.length():
			points.append(value.unicode_at(index))
		print("NUL_PROBE length=", value.length(), " codepoints=", points)
	t.eq(direct, "a�b", "String.chr(0) replaces embedded NUL")
	t.eq(decoded, "a", "UTF-8 conversion stops at NUL")
	t.eq(parsed, "a�b", "Godot JSON replaces NUL")
	return true
