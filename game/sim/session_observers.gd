extends RefCounted

const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Run = preload("res://game/sim/run.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")

var _callbacks: Array[Callable] = []


func observe(observer: Callable) -> Callable:
	if observer not in _callbacks:
		_callbacks.append(observer)
	# 解除訂閱只保留訂閱清單，避免持有 session。
	var subscriptions := _callbacks
	return func() -> void: subscriptions.erase(observer)


func notify(cmd: Dictionary, events: Array) -> Dictionary:
	var copied := Clone.clone_value(cmd)
	if not Result.is_ok(copied):
		return copied
	var step: Dictionary = {"actor": cmd.actor, "cmd": copied.value, "events": events}
	var visited: Array[Callable] = []
	while true:
		var index := _callbacks.find_custom(func(callback: Callable) -> bool: return callback not in visited)
		if index < 0:
			break
		var observer: Callable = _callbacks[index]
		visited.append(observer)
		var reply: Variant = observer.call(step)
		if Run.failed(reply):
			return reply
	return step


func track_knowledge(state: Dictionary, query: Variant, slot: String) -> Variant:
	var refresh := func(events: Array) -> Variant:
		var previous: Dictionary = state.knowledge.get(slot, Knowledge.empty_knowledge())
		var updated: Variant = Knowledge.update_knowledge(query, state, slot, previous)
		if Run.failed(updated):
			return updated
		var observed: Variant = Knowledge.observe(query, state, updated, slot, events)
		if Run.failed(observed):
			return observed
		state.knowledge[slot] = observed
		return null
	var reply: Variant = refresh.call(state.log.events)
	if Run.failed(reply):
		return reply
	return observe(func(step: Dictionary) -> Variant: return refresh.call(step.events))
