extends RefCounted
## 僅供遷移測試的原生快照傳輸；不參與產品 JSON save/wire 序列化。
## 僅safe integer使用JSON數字；其餘finite以IEEE bits傳輸，不依賴被測decimal parser。
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const NumberText = preload("res://game/core/number_text.gd")
const VALUE_CODEC_VERSION := "ops-oracle-value/2"
const MAX_CONTAINER_DEPTH := 128

static func decode(value: Variant) -> Dictionary:
	# 輸入是 parsed JSON tree；輸出身分只由 reference marker 定義。
	return _decode(value, {}, {}, [], "")

static func _pointer(key: String) -> String:
	return key.replace("~", "~0").replace("/", "~1")

static func _valid_text(value: String) -> bool:
	for i in value.length():
		var code := value.unicode_at(i)
		if code == 0 or code >= 0xd800 and code <= 0xdfff: return false
	return true

static func _decode(value: Variant, references: Dictionary, active: Dictionary, ancestors: Array, pointer: String) -> Dictionary:
	if value == null or value is bool: return Result.success(value)
	if value is String: return Result.success(value) if _valid_text(value) else Result.failure("unsupported Unicode scalar at " + pointer)
	if value is int or value is float:
		return Result.success(value) if NumberText.is_safe_integer(value) else Result.failure("non-safe number requires codec marker at " + pointer)
	if not value is Dictionary and not value is Array: return Result.failure("unsupported encoded value at " + pointer)
	if value is Dictionary and value.has("$opsValue"):
		match value["$opsValue"]:
			"undefined": return Result.success(Undefined.value()) if value.size() == 1 else Result.failure("invalid undefined marker at " + pointer)
			"binary64":
				if value.size() != 2 or not value.get("bits") is String or value.bits.length() != 16:
					return Result.failure("invalid binary64 marker at " + pointer)
				for character: String in value.bits:
					if character not in "0123456789abcdef": return Result.failure("invalid binary64 hex at " + pointer)
				var number: float = value.bits.hex_decode().decode_double(0)
				return Result.success(number) if is_finite(number) else Result.failure("binary64 marker must be finite at " + pointer)
			"number":
				if value.size() != 2 or not value.has("value"): return Result.failure("invalid number marker at " + pointer)
				match value.value:
					"-0":
						var bytes := PackedByteArray(); bytes.resize(8); bytes.encode_u32(4, 0x80000000)
						return Result.success(bytes.decode_double(0))
					"NaN": return Result.success(NAN)
					"Infinity": return Result.success(INF)
					"-Infinity": return Result.success(-INF)
					_: return Result.failure("unknown number marker at " + pointer)
			"reference":
				if value.size() != 2 or not value.get("path") is String or not references.has(value.path): return Result.failure("invalid reference marker at " + pointer)
				if active.has(value.path): return Result.failure("cycle reference at " + pointer)
				return Result.success(references[value.path])
			_: return Result.failure("reserved marker collision at " + pointer)
	if ancestors.size() >= MAX_CONTAINER_DEPTH: return Result.failure("container depth exceeds 128 at " + pointer)
	for ancestor in ancestors:
		if is_same(ancestor, value): return Result.failure("cycle in encoded input at " + pointer)
	ancestors.append(value); active[pointer] = true
	if value is Array:
		var output: Array = []; references[pointer] = output
		for i in value.size():
			var item := _decode(value[i], references, active, ancestors, pointer + "/" + str(i))
			if not Result.is_ok(item): return item
			output.append(item.value)
		active.erase(pointer); ancestors.pop_back(); return Result.success(output)
	var output: Dictionary = {}; references[pointer] = output
	for key in value:
		if not key is String or not _valid_text(key): return Result.failure("non-string/unsupported Unicode key at " + pointer)
		var item := _decode(value[key], references, active, ancestors, pointer + "/" + _pointer(key))
		if not Result.is_ok(item): return item
		output[key] = item.value
	active.erase(pointer); ancestors.pop_back(); return Result.success(output)
