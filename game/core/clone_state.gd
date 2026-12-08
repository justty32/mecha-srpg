extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")
const Result = preload("res://game/core/result.gd")
const MAX_SAFE_INTEGER := float(9007199254740991)


## 純資料圖的 structuredClone 接縫；保留別名、循環與 Undefined。
static func clone_value(value: Variant) -> Dictionary:
	var reason := _validate(value, [], {}, "$")
	if not reason.is_empty():
		return Result.failure(reason)
	return Result.success(_clone(value, [], [], {}))


static func _validate(value: Variant, visited: Array, buckets: Dictionary, path: String) -> String:
	if value == null or value is bool or value is int or value is float or value is String or Undefined.is_undefined(value):
		return ""
	if not (value is Array or value is Dictionary):
		return "clone_value 不支援非純資料值：" + path
	var previous_count := visited.size()
	if _identity_index(value, visited, buckets) < previous_count:
		return ""
	if value is Array:
		for index: int in value.size():
			var error := _validate(value[index], visited, buckets, "%s[%d]" % [path, index])
			if not error.is_empty():
				return error
	else:
		for key: Variant in value:
			if not key is String:
				return "clone_value 物件鍵必須是 String：" + path
			var error := _validate(value[key], visited, buckets, path + "." + key)
			if not error.is_empty():
				return error
	return ""


static func clone_battle_state(state: Dictionary, keep_history: Callable = Callable()) -> Dictionary:
	# 與原版 spread 一致：先建立新根與新 log，再深複製狀態圖。
	var source := state.duplicate()
	var source_log: Dictionary = state.log
	var log_without_events := source_log.duplicate()
	log_without_events.events = []
	source.log = log_without_events
	var copy: Dictionary = _clone(source, [], [], {})
	var history: Array = source_log.events
	var retained := history.filter(keep_history) if keep_history.is_valid() else history
	var events: Array = []
	for original: Dictionary in retained:
		var event := original.duplicate()
		var payload: Dictionary = original.payload.duplicate()
		for key: Variant in payload:
			if payload[key] is Array:
				payload[key] = payload[key].duplicate()
		event.payload = payload
		events.append(event)
	if keep_history.is_valid():
		var offset: Variant = source_log.get("seqOffset")
		if offset == null or Undefined.is_undefined(offset):
			offset = 0
		# 先加後減，保留 JS Number 在安全整數邊界的兩次捨入。
		var next_offset := float(offset) + float(history.size())
		next_offset -= float(events.size())
		copy.log["seqOffset"] = int(next_offset) if absf(next_offset) <= MAX_SAFE_INTEGER and floorf(next_offset) == next_offset else next_offset
	copy.log.events = events
	return copy


static func _clone(value: Variant, originals: Array, copies: Array, buckets: Dictionary) -> Variant:
	if not (value is Dictionary or value is Array):
		return value
	var index := _identity_index(value, originals, buckets)
	if index < copies.size():
		return copies[index]
	# 先登記容器，再複製子節點，保留別名與循環。
	if value is Array:
		var array: Array = []
		copies.append(array)
		for item: Variant in value:
			array.append(_clone(item, originals, copies, buckets))
		return array
	var object: Dictionary = {}
	copies.append(object)
	for key: Variant in value:
		object[key] = _clone(value[key], originals, copies, buckets)
	return object


static func _identity_index(value: Variant, originals: Array, buckets: Dictionary) -> int:
	var key := _identity_bucket(value)
	var candidates: Array = buckets.get(key, [])
	for index: int in candidates:
		if is_same(value, originals[index]):
			return index
	var index := originals.size()
	originals.append(value)
	candidates.append(index)
	buckets[key] = candidates
	return index


# 只 hash 純量 signature，絕不深 hash 容器。碰撞仍由 is_same 判身分。
static func _identity_bucket(value: Variant) -> int:
	var signature: Array = [typeof(value), value.size()]
	if value is Dictionary:
		for key: Variant in value:
			_signature_item(signature, key)
			_signature_item(signature, value[key])
	else:
		for item: Variant in value:
			_signature_item(signature, item)
	return hash(signature)


static func _signature_item(signature: Array, value: Variant) -> void:
	signature.append(typeof(value))
	signature.append(value.size() if value is Array or value is Dictionary else hash(value))
