extends RefCounted

const JsJson = preload("res://game/core/js_json.gd")
const Rng = preload("res://game/core/rng.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")

static var _registry: Dictionary = {}
static var _native_callbacks: Dictionary = {}
static var _thread_registries: Dictionary = {}
static var _registry_mutex := Mutex.new()

static func register_native_policy(policy: Dictionary) -> void:
	_registry_mutex.lock()
	_native_callbacks[policy.id] = [policy.propose, policy.score, policy.get("onExecuted")]
	_registry[policy.id] = policy
	_registry_mutex.unlock()


static func uses_native_callbacks(policy: Dictionary) -> bool:
	_registry_mutex.lock()
	var local: Dictionary = _thread_registries.get(OS.get_thread_caller_id(), {})
	var native: Dictionary = local.get("native", _native_callbacks)
	var matched: bool = native.get(policy.id) == [policy.propose, policy.score, policy.get("onExecuted")]
	_registry_mutex.unlock()
	return matched

static func register_policy(policy: Dictionary) -> void:
	_registry_mutex.lock()
	_registry[policy.id] = policy
	_registry_mutex.unlock()


static func policy_ids() -> Array:
	_registry_mutex.lock()
	var local: Dictionary = _thread_registries.get(OS.get_thread_caller_id(), {})
	var ids: Array = local.get("registry", _registry).keys()
	_registry_mutex.unlock()
	ids.sort_custom(Query.utf16_less)
	return ids


static func get_policy(id: String) -> Dictionary:
	_registry_mutex.lock()
	var local: Dictionary = _thread_registries.get(OS.get_thread_caller_id(), {})
	var registry: Dictionary = local.get("registry", _registry)
	var found: Variant = registry.get(id, registry.get("tactical"))
	_registry_mutex.unlock()
	if found != null:
		return found
	return Result.failure("policy 未登記：" + id)


static func capture_native_config(ids: Array) -> Dictionary:
	var config: Dictionary = {}
	var error := ""
	_registry_mutex.lock()
	for id: String in ids:
		var policy: Dictionary = _registry.get(id, {})
		if policy.is_empty() or _native_callbacks.get(id) != [policy.get("propose"), policy.get("score"), policy.get("onExecuted")]:
			error = "async policy 非內建回呼：" + id
			break
		var values := policy.duplicate()
		for key in ["propose", "score", "onExecuted"]:
			values.erase(key)
		config[id] = values
	_registry_mutex.unlock()
	return Result.failure(error) if not error.is_empty() else Clone.clone_value(config)


static func install_thread_registry(registry: Dictionary) -> Dictionary:
	var native: Dictionary = {}
	for id: String in registry:
		var policy: Dictionary = registry[id]
		native[id] = [policy.propose, policy.score, policy.get("onExecuted")]
	var thread := OS.get_thread_caller_id()
	_registry_mutex.lock()
	var exists := _thread_registries.has(thread)
	if not exists:
		_thread_registries[thread] = {"registry": registry, "native": native}
	_registry_mutex.unlock()
	return Result.failure("async policy thread 已持有快照") if exists else Result.success(null)


static func clear_thread_registry() -> void:
	_registry_mutex.lock()
	_thread_registries.erase(OS.get_thread_caller_id())
	_registry_mutex.unlock()


static func thread_registry_count() -> int:
	_registry_mutex.lock()
	var count := _thread_registries.size()
	_registry_mutex.unlock()
	return count


static func candidate_key(candidate: Dictionary) -> Variant:
	var cell: Variant = candidate.get("move")
	var encoded := JsJson.stringify([null if cell == null else [cell.x, cell.y], candidate.cmd])
	if not Result.is_ok(encoded):
		return encoded
	return encoded.value


static func select_candidate(rng: Dictionary, scored: Array, band: float) -> Variant:
	var sorted: Array = []
	for index: int in scored.size():
		var entry: Dictionary = scored[index]
		if not is_finite(entry.score) or entry.score <= 0:
			continue
		var key: Variant = candidate_key(entry.c)
		if Query.failed(key):
			return key
		sorted.append({"c": entry.c, "score": entry.score, "key": key, "index": index})
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.score != b.score:
			return a.score > b.score
		return Query.utf16_less(a.key, b.key) if a.key != b.key else a.index < b.index)
	if sorted.is_empty():
		return null
	var top: Dictionary = sorted[0]
	if band >= 1:
		return top.c
	var front: Array = sorted.filter(func(entry: Dictionary) -> bool: return entry.score >= top.score * band)
	var picked := Rng.pick_weighted(rng, front, func(entry: Dictionary) -> float: return entry.score)
	if not Result.is_ok(picked):
		return picked
	return picked.value.c
