extends RefCounted

const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const JsNumber = preload("res://game/core/js_number.gd")
const Files = preload("res://game/platform/content_files.gd")
const Codec = preload("res://tests/godot/value_codec.gd")

const INT64_BOUND := 9223372036854775808.0
const ROOT := "res://tests/godot/oracles/sim/vectors/"


static func vector(name: String) -> Dictionary:
	var parsed := Files.read_json(ROOT + name + ".json")
	if not Result.is_ok(parsed):
		return parsed
	return Codec.decode(parsed.value)


static func trace(name: String) -> Dictionary:
	var loaded := vector(name)
	if not Result.is_ok(loaded):
		return loaded
	if loaded.value.get("codec") != Codec.VALUE_CODEC_VERSION:
		return Result.failure("outdated sim trace oracle codec: " + name)
	var steps: Array = []
	for shard in loaded.value.shards:
		var part := vector(shard)
		if not Result.is_ok(part):
			return part
		steps.append_array(part.value)
	var audit: Variant = loaded.value.get("aliasAudit")
	if not audit is Dictionary or audit.get("snapshots") != steps.size() + 1:
		return Result.failure("missing full snapshot alias audit: " + name)
	loaded.value["steps"] = steps
	return loaded


static func apply(state: Dictionary, edits: Array) -> Dictionary:
	# 整批複製可保留不同 edit.value/append 之間的別名。
	var prepared := Clone.clone_value(edits)
	if not Result.is_ok(prepared):
		return prepared
	for edit in prepared.value:
		var path: Array = edit.path
		if path.is_empty():
			return Result.failure("empty sim oracle delta path")
		var owner: Variant = state
		for index in range(path.size() - 1):
			var key: Variant = path[index]
			owner = owner[int(key)] if owner is Array else owner[key]
		var key: Variant = int(path[-1]) if owner is Array else path[-1]
		if edit.has("append"):
			owner[key].append_array(edit.append)
		elif edit.has("value"):
			owner[key] = edit.value
		else:
			owner.erase(key)
	return Result.success(null)


static func match_full(t: Variant, actual: Variant, expected: Variant, label: String, detail: String = "") -> bool:
	var mismatch := first_diff(actual, expected)
	t.eq(mismatch, "", label if mismatch.is_empty() else label + detail)
	return mismatch.is_empty()


static func match_text(t: Variant, actual: String, expected: String, label: String) -> bool:
	if actual == expected:
		t.eq("", "", label)
		return true
	var offset := 0
	var shared := mini(actual.length(), expected.length())
	while offset < shared and actual.unicode_at(offset) == expected.unicode_at(offset):
		offset += 1
	t.eq("字元 %d：%s" % [offset, actual.substr(offset, 80)],
		"字元 %d：%s" % [offset, expected.substr(offset, 80)], label)
	return false


static func match_state(t: Variant, actual: Dictionary, expected: Dictionary, label: String, detail: String) -> bool:
	var seen := _comparison()
	# 先分別核對 RNG 與全事件。完整狀態接著共用同一組身份表，無須重走已核對的事件。
	for sub in [[actual.rng, expected.rng, "$.rng", " RNG"],
			[actual.log.events, expected.log.events, "$.log.events", " events"],
			[actual, expected, "$", " state"]]:
		var difference := _first_diff(sub[0], sub[1], sub[2], seen)
		t.eq(difference, "", label + sub[3] + ("" if difference.is_empty() else detail))
		if not difference.is_empty():
			return false
	return true


static func first_diff(actual: Variant, expected: Variant, path: String = "$") -> String:
	return _first_diff(actual, expected, path, _comparison())


static func first_value_diff(actual: Variant, expected: Variant) -> String:
	# 舊 deepEqual 的時間門檻單獨量等值，引用拓撲另行驗收。
	return _first_diff(actual, expected, "$", {})


static func _comparison() -> Dictionary:
	return {"pairs": [], "actual": {}, "expected": {}}


static func _first_diff(actual: Variant, expected: Variant, path: String, seen: Dictionary) -> String:
	if not seen.is_empty() and ((actual is Dictionary and expected is Dictionary) or (actual is Array and expected is Array)):
		var prior: Variant = _pair(actual, expected, path, seen)
		if prior is String:
			return prior
	if actual is Dictionary and expected is Dictionary:
		for key in expected:
			if not actual.has(key):
				return "%s.%s 遺漏" % [path, key]
			var mismatch := _first_diff(actual[key], expected[key], "%s.%s" % [path, key], seen)
			if not mismatch.is_empty():
				return mismatch
		for key in actual:
			if not expected.has(key):
				return "%s.%s 多出" % [path, key]
		return ""
	if actual is Array and expected is Array:
		if actual.size() != expected.size():
			return "%s 長度 %d ≠ %d" % [path, actual.size(), expected.size()]
		for index in range(actual.size()):
			var mismatch := _first_diff(actual[index], expected[index], "%s[%d]" % [path, index], seen)
			if not mismatch.is_empty():
				return mismatch
		return ""
	if (actual is int or actual is float) and (expected is int or expected is float):
		if _same_number(actual, expected):
			return ""
	elif typeof(actual) == typeof(expected) and actual == expected:
		return ""
	return "%s 實際 %s，期望 %s" % [path, _show(actual), _show(expected)]


# 同一側用淺桶找候選，is_same 決定身份。配對雙向唯一，實際與期望都不能合併或拆掉別名。
static func _pair(actual: Variant, expected: Variant, path: String, seen: Dictionary) -> Variant:
	var pairs: Array = seen.pairs
	var actual_key := _bucket(actual)
	var expected_key := _bucket(expected)
	var actual_bucket: Array = seen.actual.get(actual_key, [])
	var expected_bucket: Array = seen.expected.get(expected_key, [])
	var left := _identity(actual, actual_bucket, pairs, 0)
	var right := _identity(expected, expected_bucket, pairs, 1)
	if left != right:
		var actual_path: String = pairs[left][2] if left >= 0 else "新容器"
		var expected_path: String = pairs[right][2] if right >= 0 else "新容器"
		return "%s 別名不符，實際 %s，期望 %s" % [path, actual_path, expected_path]
	if left >= 0:
		return ""
	actual_bucket.append(pairs.size())
	expected_bucket.append(pairs.size())
	seen.actual[actual_key] = actual_bucket
	seen.expected[expected_key] = expected_bucket
	pairs.append([actual, expected, path])
	return null


static func _identity(value: Variant, candidates: Array, pairs: Array, side: int) -> int:
	for index: int in candidates:
		if is_same(value, pairs[index][side]):
			return index
	return -1


static func _bucket(value: Variant) -> int:
	var signature: Array = [typeof(value), value.size()]
	if value is Dictionary:
		var limit := 0
		for key in value:
			signature.append(key)
			_shallow_value(signature, value[key])
			limit += 1
			if limit == 4:
				break
	else:
		for index in range(mini(value.size(), 4)):
			_shallow_value(signature, value[index])
	return hash(signature)


static func _shallow_value(signature: Array, value: Variant) -> void:
	signature.append(typeof(value))
	signature.append(value.size() if value is Array or value is Dictionary else hash(value))


static func _same_number(left: Variant, right: Variant) -> bool:
	if left is int and right is int:
		return left == right
	if left == 0 and right == 0:
		return _negative_zero(left) == _negative_zero(right)
	if left is float and right is float:
		return left == right or (is_nan(left) and is_nan(right))
	var whole: int = left if left is int else right
	var real: float = right if right is float else left
	# 精確反轉整數，不將相鄰 int 四捨五入成同一個 binary64。
	return is_finite(real) and real >= -INT64_BOUND and real < INT64_BOUND \
		and floor(real) == real and int(real) == whole



static func _negative_zero(value: Variant) -> bool:
	if value is int:
		return false
	var bits := PackedByteArray()
	bits.resize(8)
	bits.encode_double(0, value)
	return (bits[7] & 0x80) != 0



static func _show(value: Variant) -> String:
	if value is int:
		return "%s (int64)" % str(value)
	if value is float:
		var bits := PackedByteArray()
		bits.resize(8)
		bits.encode_double(0, value)
		var exact: Variant = JsNumber.format_number(value) if is_finite(value) else null
		return "%s (binary64 LE %s)" % [exact if exact is String else str(value), bits.hex_encode()]
	return str(value).left(160)
