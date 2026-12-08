extends RefCounted

const JsNumber := preload("res://game/core/js_number.gd")
const Result := preload("res://game/core/result.gd")
const Undefined := preload("res://game/core/undefined.gd")
const MASK32 := 0xffffffff


# 字串輸入採 Godot String 的 Unicode 純量域；孤立 UTF-16 代理碼元須在讀入邊界處理。
static func canonical_json(input: Variant, errors: Array = []) -> Dictionary:
	var reason: Array[String] = []
	var encoded: Variant = _encode(input, [], reason, {})
	if encoded == null:
		return Result.failure(reason[0], errors)
	return Result.success(encoded)


static func fnv1a64(input: String) -> String:
	var high := 0xcbf29ce4
	var low := 0x84222325
	# 0x100000001b3 = (0x100 << 32) + 0x1b3。
	for byte: int in input.to_utf8_buffer():
		low ^= byte
		var product := low * 0x1b3
		high = (high * 0x1b3 + low * 0x100 + (product >> 32)) & MASK32
		low = product & MASK32
	return "%08x%08x" % [high, low]


static func _encode(input: Variant, ancestors: Array, reason: Array[String], numbers: Dictionary) -> Variant:
	match typeof(input):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if input else "false"
		TYPE_INT, TYPE_FLOAT:
			var number := float(input)
			if not is_finite(number):
				reason.append("JSON 不接受非有限數字")
				return null
			if numbers.has(number):
				return numbers[number]
			var text: Variant = JsNumber.format_number(number)
			if text == null:
				reason.append("無法編碼 JSON 數字")
			else:
				numbers[number] = text
			return text
		TYPE_STRING:
			return _quote(input)
		TYPE_ARRAY, TYPE_DICTIONARY:
			for ancestor: Variant in ancestors:
				if is_same(ancestor, input):
					reason.append("JSON 不接受循環引用")
					return null
			ancestors.append(input)
			var encoded: Variant
			if input is Array:
				encoded = _encode_array(input, ancestors, reason, numbers)
			else:
				encoded = _encode_dictionary(input, ancestors, reason, numbers)
			ancestors.pop_back()
			return encoded
	# SPEC-GAP：未定義值僅在物件欄位或陣列元素有對應行為。
	reason.append("不支援的 JSON 值")
	return null


static func _encode_array(input: Array, ancestors: Array, reason: Array[String], numbers: Dictionary) -> Variant:
	var entries := PackedStringArray()
	for value: Variant in input:
		var encoded: Variant = "null" if Undefined.is_undefined(value) else _encode(value, ancestors, reason, numbers)
		if encoded == null:
			return null
		entries.append(encoded)
	return "[" + ",".join(entries) + "]"


static func _encode_dictionary(input: Dictionary, ancestors: Array, reason: Array[String], numbers: Dictionary) -> Variant:
	var entries := PackedStringArray()
	var keys: Array[String] = []
	for key: Variant in input:
		if not key is String:
			reason.append("JSON 物件鍵必須是字串")
			return null
		if not Undefined.is_undefined(input[key]):
			keys.append(key)
	keys.sort_custom(_utf16_less)
	for key: String in keys:
		var encoded: Variant = _encode(input[key], ancestors, reason, numbers)
		if encoded == null:
			return null
		entries.append(_quote(key) + ":" + encoded)
	return "{" + ",".join(entries) + "}"


static func _utf16_less(left: String, right: String) -> bool:
	# 對 Godot 可表示的 Unicode 碼點，補充平面的 UTF-16
	# 順序介於 U+D7FF 和 U+E000 之間，補充平面內維持碼點順序。
	for i: int in mini(left.length(), right.length()):
		var a := left.unicode_at(i)
		var b := right.unicode_at(i)
		if a == b:
			continue
		if (a >= 0x10000 and b >= 0xe000 and b < 0x10000) or \
				(b >= 0x10000 and a >= 0xe000 and a < 0x10000):
			return a > b
		return a < b
	return left.length() < right.length()


static func _quote(input: String) -> String:
	var pieces := PackedStringArray(['"'])
	var start := 0
	for i: int in input.length():
		var point := input.unicode_at(i)
		var escaped: String
		match point:
			0x22: escaped = '\\"'
			0x5c: escaped = "\\\\"
			0x08: escaped = "\\b"
			0x09: escaped = "\\t"
			0x0a: escaped = "\\n"
			0x0c: escaped = "\\f"
			0x0d: escaped = "\\r"
			_:
				if point >= 0x20:
					continue
				escaped = "\\u%04x" % point
		if i > start:
			pieces.append(input.substr(start, i - start))
		pieces.append(escaped)
		start = i + 1
	if start < input.length():
		pieces.append(input.substr(start))
	pieces.append('"')
	return "".join(pieces)
