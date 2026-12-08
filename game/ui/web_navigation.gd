extends Node

signal route_changed(route: Dictionary)
const Routes = preload("res://game/ui/routes.gd")
var reader: Callable
var writer: Callable
var back_action: Callable
var _hash: String = ""
var _elapsed: float = 0

static func available() -> bool:
	return OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge")

static func location() -> Dictionary:
	if not available(): return {}
	var bridge: Object = Engine.get_singleton("JavaScriptBridge")
	var result: Variant = JSON.parse_string(str(bridge.eval("JSON.stringify({search:location.search,hash:location.hash})")))
	return result if result is Dictionary else {}

func start(initial_hash: String, read_location: Callable = Callable(), write_hash: Callable = Callable(), go_back: Callable = Callable()) -> void:
	_hash = initial_hash
	reader = read_location if read_location.is_valid() else location
	writer = write_hash if write_hash.is_valid() else _write
	back_action = go_back if go_back.is_valid() else _back

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 0.1: return
	_elapsed = 0
	poll()

func poll() -> void:
	if not reader.is_valid(): return
	var current: Dictionary = reader.call()
	if current.is_empty(): return
	var hash: String = current.get("hash", "")
	if hash != _hash:
		_hash = hash
		route_changed.emit(Routes.parse_hash(hash))

func publish(route: Dictionary) -> void:
	var hash: String = Routes.format_route(route)
	if hash == _hash: return
	_hash = hash
	if writer.is_valid(): writer.call(hash)

func back() -> void:
	if back_action.is_valid(): back_action.call()

func change_scenario(id: String) -> bool:
	if not available(): return false
	var bridge: Object = Engine.get_singleton("JavaScriptBridge")
	# 原入口選情境會重新載入；保留seed/anim/size，刪spectate並回戰場。
	bridge.eval("(() => {const u=new URL(location.href);u.searchParams.set('scenario'," + JSON.stringify(id) + ");u.searchParams.delete('spectate');u.hash='#/battle';location.assign(u.href)})()")
	return true

func _write(hash: String) -> void:
	if available():
		var bridge: Object = Engine.get_singleton("JavaScriptBridge")
		bridge.eval("history.pushState(null,''," + JSON.stringify(hash) + ")")

func _back() -> void:
	if available():
		var bridge: Object = Engine.get_singleton("JavaScriptBridge")
		bridge.eval("history.back()")
