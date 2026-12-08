extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Clone = preload("res://game/core/clone_state.gd")
const ROOT := "res://tests/godot/oracles/ai/"
static var _base: Variant


static func load_base() -> Dictionary:
	if _base == null:
		_base = Files.load_content_dirs(["content/base"])
	return _base

static func read(name: String) -> Dictionary:
	var parsed := Files.read_json(ROOT + name + ".json")
	if not Result.is_ok(parsed):
		return parsed
	if not parsed.value is Dictionary or parsed.value.get("codec") != Codec.VALUE_CODEC_VERSION or not parsed.value.has("value"):
		return Result.failure("oracle 版本不符：" + name)
	var decoded := Codec.decode(parsed.value)
	if not Result.is_ok(decoded):
		return decoded
	return Result.success(decoded.value.value)


static func equal(t: RefCounted, actual: Variant, expected: Variant, label: String) -> bool:
	var diff := first_diff(actual, expected)
	t.eq(diff, "", label)
	return diff.is_empty()


static func copy(t: RefCounted, value: Dictionary) -> Dictionary:
	var result := Clone.clone_value(value)
	if not Result.is_ok(result):
		t.eq(result.get("error"), "", "oracle 複製輸入")
		return {}
	return result.value


static func first_diff(a: Variant, b: Variant, path: String = "$") -> String:
	return _first_diff(a, b, path, {}, {}, [])


static func _first_diff(a: Variant, b: Variant, path: String, actual: Dictionary, expected: Dictionary, paths: Array) -> String:
	if Undefined.is_undefined(a) or Undefined.is_undefined(b):
		return "" if Undefined.is_undefined(a) and Undefined.is_undefined(b) else path + " undefined 與其他值不相同"
	if (a is Dictionary and b is Dictionary) or (a is Array and b is Array):
		var actual_index := _visit(a, actual, paths.size())
		var expected_index := _visit(b, expected, paths.size())
		if actual_index != expected_index:
			var known_index := mini(actual_index, expected_index)
			var side := "實際" if known_index == actual_index else "期望"
			return "%s %s與 %s 共用容器，另一側連結不同" % [path, side, paths[known_index]]
		if actual_index < paths.size():
			return ""
		paths.append(path)
	if a is Dictionary and b is Dictionary:
		for key: String in b:
			if not a.has(key):
				return path + "." + key + " 缺欄"
			var diff := _first_diff(a[key], b[key], path + "." + key, actual, expected, paths)
			if not diff.is_empty():
				return diff
		for key: Variant in a:
			if not key is String:
				return path + "." + String(key) + " 鍵不是 String"
			if not b.has(key):
				return path + "." + key + " 多欄"
		return ""
	if a is Array and b is Array:
		if a.size() != b.size():
			return "%s 長度 %s ≠ %s" % [path, a.size(), b.size()]
		for i: int in a.size():
			var diff := _first_diff(a[i], b[i], "%s[%d]" % [path, i], actual, expected, paths)
			if not diff.is_empty():
				return diff
		return ""
	if (a is float or a is int) and (b is float or b is int):
		if _number_equal(a, b):
			return ""
	elif typeof(a) == typeof(b) and a == b:
		return ""
	return "%s 實際 %s，期望 %s" % [path, str(a).left(120), str(b).left(120)]


static func _visit(value: Variant, buckets: Dictionary, next_index: int) -> int:
	var signature: Array = [typeof(value), value.size()]
	if value is Dictionary:
		for key: Variant in value:
			signature.append(hash(key) if not (key is Array or key is Dictionary) else typeof(key))
			_signature_item(signature, value[key])
	else:
		for item: Variant in value:
			_signature_item(signature, item)
	var bucket_key := hash(signature)
	var bucket: Array = buckets.get(bucket_key, [])
	for entry: Array in bucket:
		if is_same(entry[0], value):
			return entry[1]
	bucket.append([value, next_index])
	buckets[bucket_key] = bucket
	return next_index


static func _signature_item(signature: Array, value: Variant) -> void:
	signature.append(typeof(value))
	signature.append(value.size() if value is Array or value is Dictionary else hash(value))


static func _number_equal(a: Variant, b: Variant) -> bool:
	if _negative_zero(a) != _negative_zero(b):
		return false
	if a is int and b is int:
		return a == b
	if a is float and b is float:
		return a == b or (is_nan(a) and is_nan(b))
	var integer: int = a if a is int else b
	var real: float = b if b is float else a
	const INT64_LIMIT := 9223372036854775808.0
	return real >= -INT64_LIMIT and real < INT64_LIMIT and real == float(integer) and int(real) == integer


static func _negative_zero(value: Variant) -> bool:
	if not value is float or value != 0.0:
		return false
	var bytes := PackedFloat64Array([value]).to_byte_array()
	return (bytes[7] & 128) != 0
