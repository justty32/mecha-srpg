extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")

static func clone_and_freeze(value: Dictionary) -> Dictionary:
	# 深凍結遇環在原版會拋例外。複製前先拒絕，避免建立無法回收的循環副本。
	if _has_cycle(value, [], {}):
		return Result.failure("ContentDB 定義不可包含循環")
	var copied := Clone.clone_value(value)
	if not Result.is_ok(copied):
		return copied
	_freeze(copied.value)
	return copied


static func _has_cycle(value: Variant, ancestors: Array, completed: Dictionary) -> bool:
	if not (value is Array or value is Dictionary):
		return false
	var bucket := _bucket(value)
	var peers: Array = completed.get_or_add(bucket, [])
	for peer: Variant in peers:
		if is_same(value, peer):
			return false
	for ancestor: Variant in ancestors:
		if is_same(value, ancestor):
			return true
	ancestors.append(value)
	var items: Array = value if value is Array else value.values()
	for item: Variant in items:
		if _has_cycle(item, ancestors, completed):
			return true
	ancestors.pop_back()
	peers.append(value)
	return false


static func _bucket(value: Variant) -> int:
	if value.is_empty():
		return hash([typeof(value), 0])
	var first: Variant = value.get("id", value.keys()[0]) if value is Dictionary else value[0]
	if first is Dictionary:
		first = first.get("id")
	var tag: int = hash(first) if first == null or first is bool or first is int or first is float or first is String else typeof(first)
	return hash([typeof(value), value.size(), tag])


static func _freeze(value: Variant) -> void:
	if not (value is Array or value is Dictionary) or value.is_read_only():
		return
	value.make_read_only()
	var items: Array = value if value is Array else value.values()
	for item: Variant in items:
		_freeze(item)
