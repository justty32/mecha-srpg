extends RefCounted

const JsJson = preload("res://game/core/js_json.gd")
const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")


static func run(t) -> bool:
	var fixture := Files.read_json("res://tests/godot/core/js_json/vectors.json")
	t.ok(Result.is_ok(fixture), "native Node stringify vectors load")
	if not Result.is_ok(fixture):
		return false
	for entry: Dictionary in fixture.value:
		if entry.spec.kind == "nul_string":
			var unsupported := Files.parse_json(entry.text)
			t.ok(not unsupported.ok, "Node NUL expectation retained; native boundary rejects")
			t.ok(unsupported.error.begins_with("Unsupported Unicode:"), "NUL is not mislabeled as invalid JSON")
			continue
		var input: Variant = _materialize(entry.spec)
		var keys_before: Array = input.keys() if input is Dictionary else []
		var actual := JsJson.stringify(input, int(entry.get("indent", 0)))
		t.eq(actual.ok, entry.ok, entry.label + " status")
		if entry.ok and Result.is_ok(actual):
			if entry.undefinedRoot:
				t.ok(Undefined.is_undefined(actual.value), entry.label + " explicit root undefined")
			else:
				t.eq(actual.value, entry.text, entry.label + " exact bytes")
		if input is Dictionary:
			t.eq(input.keys(), keys_before, entry.label + " does not reorder input")
		if entry.spec.kind == "cycle":
			input.clear()
	var invalid := {}
	invalid[&"string-name"] = 1
	t.ok(not JsJson.stringify(invalid).ok, "StringName object keys rejected")
	t.ok(not JsJson.stringify({1: "one"}).ok, "numeric object keys rejected")
	t.ok(not JsJson.stringify(Vector2.ZERO).ok, "native objects not silently serialized")
	t.ok(not JsJson.stringify({"nested": Vector2.ZERO}).ok, "nested unsupported values fail")
	t.eq(JsJson.stringify({"value": 1}).value, '{"value":1}', "failure does not contaminate next call")
	for text: String in [r'"\u0000"', r'{"\u0000":1}', r'{"nested":["before\u0000after"]}']:
		var rejected := Files.parse_json(text)
		t.ok(not rejected.ok and rejected.error.begins_with("Unsupported Unicode:"), "NUL keys and values fail explicitly")
	t.eq(Files.parse_json(r'"\\u0000"').value, r"\u0000", "literal slash-u0000 remains valid")
	t.eq(Files.parse_json(r'{"\\u0000":1}').value.keys(), [r"\u0000"], "literal slash-u0000 key remains valid")
	return true


static func _materialize(spec: Dictionary) -> Variant:
	match spec.kind:
		"literal": return spec.value
		"undefined": return Undefined.value()
		"number":
			var bytes: PackedByteArray = spec.bits.hex_decode()
			return bytes.decode_double(0)
		"array":
			var items: Array = []
			for item: Dictionary in spec.items:
				items.append(_materialize(item))
			return items
		"object":
			var object := {}
			for entry: Array in spec.entries:
				object[entry[0]] = _materialize(entry[1])
			return object
		"shared":
			var shared := {"value": 7}
			return [shared, shared]
		"cycle":
			var cycle := {}
			cycle["self"] = cycle
			return cycle
	return null
