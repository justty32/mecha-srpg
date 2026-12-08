extends RefCounted

const JsNumber = preload("res://game/core/js_number.gd")

static func number(value: Variant) -> bool:
	return value is int or value is float


static func number_text(value: float) -> String:
	if is_nan(value):
		return "NaN"
	if is_inf(value):
		return "-Infinity" if value < 0 else "Infinity"
	return JsNumber.format_number(value)


static func freeze(value: Variant) -> void:
	if value is Array:
		for item in value:
			freeze(item)
		value.make_read_only()
	elif value is Dictionary:
		for item in value.values():
			freeze(item)
		value.make_read_only()


# JavaScript enumerates canonical uint32 keys before other keys.
static func keys(value: Dictionary) -> Array:
	var indices: Array[int] = []
	var others: Array = []
	for key in value:
		var text := str(key)
		var index := text.to_int() if text.length() <= 10 and text.is_valid_int() else -1
		if text == str(index) and index >= 0 and index < 4294967295:
			indices.append(index)
		else:
			others.append(key)
	indices.sort()
	var result: Array = []
	for index in indices:
		result.append(str(index))
	result.append_array(others)
	return result


static func issue(issues: Array, file: String, path: String, message: String) -> void:
	issues.append({"file": file, "path": path, "message": message})
