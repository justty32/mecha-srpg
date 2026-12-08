extends RefCounted
## Tracks reentrant calls on the calling thread for their synchronous lifetime.

var _lock := Mutex.new()
var _threads: Dictionary = {}

func enter(state: Dictionary) -> Variant:
	var thread := OS.get_thread_caller_id()
	_lock.lock()
	var entries: Array = _threads.get(thread, [])
	for entry: Dictionary in entries:
		if is_same(entry.state, state):
			_lock.unlock()
			return null
	var entry := {"state": state}
	entries.append(entry)
	_threads[thread] = entries
	_lock.unlock()
	return entry

func leave() -> void:
	var thread := OS.get_thread_caller_id()
	_lock.lock()
	var entries: Array = _threads[thread]
	entries.pop_back()
	if entries.is_empty():
		_threads.erase(thread)
	_lock.unlock()

func find(state: Dictionary) -> Variant:
	var thread := OS.get_thread_caller_id()
	_lock.lock()
	var found: Variant = null
	for entry: Dictionary in _threads.get(thread, []):
		if is_same(entry.state, state):
			found = entry
			break
	_lock.unlock()
	return found
