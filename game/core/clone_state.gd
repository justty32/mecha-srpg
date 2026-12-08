extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")
const MAX_SAFE_INTEGER := 9007199254740991.0


static func clone_battle_state(state: Dictionary, keep_history: Callable = Callable()) -> Dictionary:
	# 與原版 spread 一致：先建立新根與新 log，再深複製狀態圖。
	var source := state.duplicate()
	var source_log: Dictionary = state.log
	var log_without_events := source_log.duplicate()
	log_without_events.events = []
	source.log = log_without_events
	var copy: Dictionary = _clone(source, [], [])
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


static func _clone(value: Variant, originals: Array, copies: Array) -> Variant:
	if not (value is Dictionary or value is Array):
		return value
	for index: int in range(originals.size()):
		if is_same(value, originals[index]):
			return copies[index]
	# 先登記容器，再複製子節點，保留別名與循環。
	originals.append(value)
	if value is Array:
		var array: Array = []
		copies.append(array)
		for item: Variant in value:
			array.append(_clone(item, originals, copies))
		return array
	var object: Dictionary = {}
	copies.append(object)
	for key: Variant in value:
		object[key] = _clone(value[key], originals, copies)
	return object
