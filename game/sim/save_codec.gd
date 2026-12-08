extends RefCounted

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Values = preload("res://game/content/value.gd")
const TAG := "$sim"


static func encode(value: Variant) -> Dictionary:
	return _encode(value, [])


static func _encode(value: Variant, active: Array) -> Dictionary:
	if Undefined.is_undefined(value) or value == null:
		return Result.success(null)
	if value is float and not is_finite(value):
		var label := "NaN" if is_nan(value) else ("-Infinity" if value < 0 else "Infinity")
		return Result.success({"$sim": "number", "value": label})
	if value is bool or value is String or value is int or value is float:
		return Result.success(value)
	if not (value is Array or value is Dictionary):
		return Result.failure("存檔包含非 JSON 資料")
	for parent in active:
		if is_same(parent, value):
			return Result.failure("存檔包含循環")
	active.append(value)
	var output: Variant = [] if value is Array else {}
	var escaped: Array = []
	if value is Dictionary and not value.keys().all(func(key: Variant) -> bool: return key is String):
		active.pop_back()
		return Result.failure("存檔物件鍵必須是字串")
	var children: Array = value if value is Array else Values.keys(value)
	for child in children:
		var original: Variant = child if value is Array else value[child]
		if value is Dictionary and Undefined.is_undefined(original):
			continue
		var encoded := _encode(original, active)
		if not Result.is_ok(encoded):
			active.pop_back()
			return encoded
		if value is Array:
			output.append(encoded.value)
		elif value.has(TAG):
			escaped.append([child, encoded.value])
		else:
			output[child] = encoded.value
	active.pop_back()
	if value is Dictionary and value.has(TAG):
		return Result.success({"$sim": "object", "value": escaped})
	return Result.success(output)


static func decode(value: Variant) -> Dictionary:
	if value is Array:
		var items: Array = []
		for item in value:
			var decoded := decode(item)
			if not Result.is_ok(decoded):
				return decoded
			items.append(decoded.value)
		return Result.success(items)
	if not value is Dictionary:
		return Result.success(value)
	var data: Variant = value.get("value")
	var tag: Variant = value.get(TAG)
	var object: Dictionary = {}
	if tag == "number" and value.size() == 2:
		match data:
			"Infinity": return Result.success(INF)
			"-Infinity": return Result.success(-INF)
			"NaN": return Result.success(NAN)
		return Result.failure("非法數字編碼")
	if tag == "object" and value.size() == 2 and data is Array:
		for pair in data:
			if not pair is Array or pair.size() != 2 or not pair[0] is String:
				return Result.failure("非法物件編碼")
			var decoded := decode(pair[1])
			if not Result.is_ok(decoded):
				return decoded
			object[pair[0]] = decoded.value
		return Result.success(object)
	if value.has(TAG):
		return Result.failure("未知存檔編碼")
	for key in value:
		var decoded := decode(value[key])
		if not Result.is_ok(decoded):
			return decoded
		object[key] = decoded.value
	return Result.success(object)


# 量測以 1–3 位小數顯示。依 binary64 的實際值做 half-away，不先乘浮點數捨入。
static func to_fixed(value: float, digits: int) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, absf(value))
	var bits := bytes.decode_u64(0)
	var exponent := (bits >> 52) & 0x7ff
	var coefficient := bits & ((1 << 52) - 1)
	if exponent != 0:
		coefficient |= 1 << 52
	var decimal_scale: int = [1, 10, 100, 1000][digits]
	var numerator := coefficient * decimal_scale
	var shift := 1075 - maxi(exponent, 1)
	var rounded := 0
	if shift <= 0:
		rounded = numerator << -shift
	elif shift <= 63:
		var half := 1 << (shift - 1)
		rounded = numerator >> shift
		if (numerator & half) != 0:
			rounded += 1
	var number := str(rounded).pad_zeros(digits + 1)
	var sign := "-" if value < 0.0 else ""
	if digits == 0:
		return sign + number
	return sign + number.substr(0, number.length() - digits) + "." + number.right(digits)
