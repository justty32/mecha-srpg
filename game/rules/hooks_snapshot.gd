extends RefCounted

const Result = preload("res://game/core/result.gd")

static var mutex := Mutex.new()
static var _native: Dictionary = {}
static var _threads: Dictionary = {}


static func seal_native(verbs: Dictionary, commands: Dictionary, signals: Dictionary) -> void:
	mutex.lock()
	_native = {"verbs": verbs.duplicate(true), "commands": commands.duplicate(true), "signals": signals.duplicate(true)}
	mutex.unlock()


static func capture(verbs: Dictionary, commands: Dictionary, signals: Dictionary) -> Dictionary:
	mutex.lock()
	var matched := not _native.is_empty() and _native == {"verbs": verbs, "commands": commands, "signals": signals}
	var copy: Dictionary = _native.duplicate(true) if matched else {}
	mutex.unlock()
	return Result.success(copy) if matched else Result.failure("ai-plan-custom-rules")


static func matches_native(verbs: Dictionary, commands: Dictionary, signals: Dictionary) -> bool:
	mutex.lock()
	var matched := not _native.is_empty() and _native == {"verbs": verbs, "commands": commands, "signals": signals}
	mutex.unlock()
	return matched


static func install(snapshot: Dictionary) -> Dictionary:
	mutex.lock()
	var thread := OS.get_thread_caller_id()
	var error := ""
	if _threads.has(thread):
		error = "ai-plan-rules-already-installed"
	elif _native.is_empty() or snapshot != _native:
		error = "ai-plan-custom-rules"
	else:
		_threads[thread] = snapshot.duplicate(true)
	mutex.unlock()
	return Result.success(null) if error.is_empty() else Result.failure(error)


# Caller holds mutex until it has taken the handler or copied the handler array.
static func table(name: String, fallback: Dictionary) -> Dictionary:
	return _threads.get(OS.get_thread_caller_id(), {}).get(name, fallback)


static func clear_thread() -> void:
	mutex.lock()
	_threads.erase(OS.get_thread_caller_id())
	mutex.unlock()


static func thread_count() -> int:
	mutex.lock()
	var count := _threads.size()
	mutex.unlock()
	return count
