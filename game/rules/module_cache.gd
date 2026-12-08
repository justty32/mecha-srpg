extends RefCounted
## Retains scripts loaded across dependency cycles for the process lifetime.

static var _loaded: Dictionary = {}
static var _lock := Mutex.new()

static func resolve_module(name: String) -> Variant:
	_lock.lock()
	var script: Variant = _loaded.get(name)
	_lock.unlock()
	if script != null:
		return script
	var loaded := load("res://game/rules/%s.gd" % name)
	_lock.lock()
	script = _loaded.get(name)
	if script == null:
		_loaded[name] = loaded
		script = loaded
	_lock.unlock()
	return script
