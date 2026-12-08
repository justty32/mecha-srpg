extends RefCounted
## 本專案純資料的 JSON.stringify：不處理 JS 物件、toJSON 或函式。

const Canonical = preload("res://game/core/canonical_json.gd")
const JsNumber = preload("res://game/core/js_number.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")


# 根 undefined 成功返回 Undefined.value()，與字串 "null" 明確區分。
# 原來源只使用數字空格數；不提供 replacer 或字串形式的 space。
static func stringify(value: Variant, indent_size: int = 0) -> Dictionary:
	if Undefined.is_undefined(value):
		return Result.success(Undefined.value())
	return _encode(value, [], " ".repeat(clampi(indent_size, 0, 10)), 0)


static func _encode(value: Variant, ancestors: Array, indent: String, depth: int) -> Dictionary:
	if Undefined.is_undefined(value) or value == null:
		return Result.success("null")
	if value is bool:
		return Result.success("true" if value else "false")
	if value is int or value is float:
		if not is_finite(float(value)):
			return Result.success("null")
		var number: Variant = JsNumber.format_number(float(value))
		return Result.success(number) if number is String else Result.failure("無法編碼 JSON 數字")
	if value is String:
		return Result.success(Canonical._quote(value))
	if not (value is Array or value is Dictionary):
		return Result.failure("JSON.stringify 不支援非純資料值")
	for ancestor: Variant in ancestors:
		if is_same(ancestor, value):
			return Result.failure("JSON.stringify 不接受循環引用")
	ancestors.append(value)
	var encoded := _container(value, ancestors, indent, depth)
	ancestors.pop_back()
	return encoded


static func _container(value: Variant, ancestors: Array, indent: String, depth: int) -> Dictionary:
	var entries := PackedStringArray()
	if value is Array:
		for item: Variant in value:
			var encoded := _encode(item, ancestors, indent, depth + 1)
			if not Result.is_ok(encoded):
				return encoded
			entries.append(encoded.value)
		return Result.success(_join(entries, "[", "]", indent, depth))
	var ordered := object_keys(value)
	if not Result.is_ok(ordered):
		return ordered
	for key: String in ordered.value:
		if Undefined.is_undefined(value[key]):
			continue
		var encoded := _encode(value[key], ancestors, indent, depth + 1)
		if not Result.is_ok(encoded):
			return encoded
		entries.append(Canonical._quote(key) + (":" if indent.is_empty() else ": ") + encoded.value)
	return Result.success(_join(entries, "{", "}", indent, depth))


# array-index 為 0..2^32-2 的標準十進位字串；其他鍵保持插入順序。
static func object_keys(value: Dictionary) -> Dictionary:
	var indices: Array[int] = []
	var others: Array[String] = []
	for key: Variant in value:
		if not key is String:
			return Result.failure("JSON 物件鍵必須是 String")
		var index: int = key.to_int() if key.length() <= 10 and key.is_valid_int() else -1
		if index >= 0 and index < 4294967295 and key == str(index):
			indices.append(index)
		else:
			others.append(key)
	indices.sort()
	var keys: Array[String] = []
	for index: int in indices:
		keys.append(str(index))
	keys.append_array(others)
	return Result.success(keys)


static func _join(entries: PackedStringArray, start: String, end: String, indent: String, depth: int) -> String:
	if indent.is_empty() or entries.is_empty():
		return start + ",".join(entries) + end
	var padding := "\n" + indent.repeat(depth + 1)
	return start + padding + ("," + padding).join(entries) + "\n" + indent.repeat(depth) + end
