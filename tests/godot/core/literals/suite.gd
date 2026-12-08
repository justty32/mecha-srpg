extends RefCounted

const Files = preload("res://game/platform/content_files.gd")


static func run(t: Variant) -> bool:
	var loaded := Files.read_json("res://tests/godot/oracles/core/literal-vectors.json")
	t.ok(loaded.ok, "literal source expectations load")
	if not loaded.ok:
		return false
	var expressions: PackedStringArray = []
	for row in loaded.value.rows:
		expressions.append(row.literal)
	var script := GDScript.new()
	script.source_code = "extends RefCounted\nstatic func values():\n\treturn [" + ",".join(expressions) + "]\n"
	var error := script.reload()
	t.eq(error, OK, "original floating literal tokens compile")
	if error != OK:
		return false
	var values: Array = script.call("values")
	t.eq(values.size(), loaded.value.rows.size(), "literal vector inventory")
	for index in values.size():
		var row: Dictionary = loaded.value.rows[index]
		var bytes := PackedByteArray()
		bytes.resize(8)
		bytes.encode_double(0, float(values[index]))
		t.eq(bytes.hex_encode(), row.bits, "compiled literal " + row.literal + " " + str(row.locations))
	return true
