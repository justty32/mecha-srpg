extends RefCounted

const Canonical := preload("res://game/core/canonical_json.gd")
const Result := preload("res://game/core/result.gd")
const Undefined := preload("res://game/core/undefined.gd")


static func create_log() -> Dictionary:
	return {"events": []}


static func append_event(log: Dictionary, entry: Dictionary, errors: Array = []) -> Dictionary:
	var source: Variant = entry.get("payload", Undefined.value())
	if Undefined.is_undefined(source):
		source = {}
	if not source is Dictionary:
		return Result.failure("payload 必須是物件", errors)
	var payload := {}
	for key: Variant in source:
		if not key is String:
			return Result.failure("payload 物件鍵必須是字串", errors)
		var value: Variant = source[key]
		if value is Array:
			for item: Variant in value:
				if not _is_scalar(item):
					return Result.failure("payload.%s 陣列只准字串或有限數字" % key, errors)
			payload[key] = value.duplicate()
		elif value == null or value is bool or _is_scalar(value):
			payload[key] = value
		else:
			return Result.failure("payload.%s 的值不合法" % key, errors)
	var events: Variant = log.get("events")
	if not events is Array:
		return Result.failure("事件日誌的 events 必須是陣列", errors)
	var offset: Variant = log.get("seqOffset")
	var seq := float(events.size())
	if offset != null and not Undefined.is_undefined(offset):
		seq += float(offset)
	# JS 先以 binary64 相加；安全整數可直接保留遊戲使用的 int 形狀。
	var sequence: Variant = seq
	if absf(seq) <= float(9007199254740991) and seq == floorf(seq):
		sequence = int(seq)
	var turn: Variant = entry.get("turn", Undefined.value())
	var event := {
		"seq": sequence,
		"round": entry["round"],
		"type": entry["type"],
		"payload": payload,
	}
	if not Undefined.is_undefined(turn):
		event["turn"] = turn
	events.append(event)
	return Result.success(event)


static func canonical_json(input: Variant, errors: Array = []) -> Dictionary:
	return Canonical.canonical_json(input, errors)


static func fnv1a64(input: String) -> String:
	return Canonical.fnv1a64(input)


static func hash_log(log: Dictionary, errors: Array = []) -> Dictionary:
	var encoded := Canonical.canonical_json(log.get("events", Undefined.value()), errors)
	if not Result.is_ok(encoded):
		return encoded
	return Result.success(Canonical.fnv1a64(encoded["value"]))


static func events_of_type(log: Dictionary, type: String) -> Array:
	var matches := []
	for event: Dictionary in log["events"]:
		if event["type"] == type:
			matches.append(event)
	return matches


static func type_sequence(log: Dictionary) -> Array:
	var types := []
	for event: Dictionary in log["events"]:
		types.append(event["type"])
	return types


static func _is_scalar(value: Variant) -> bool:
	return value is String or value is int or (value is float and is_finite(value))
