extends SceneTree
func _initialize() -> void:
	var server: Variant = load("res://game/mcp/server.gd")
	if server == null or not server.can_instantiate():
		print("RESULT 0 passed 1 failed")
		quit(1)
		return
	var instance: Variant = server.new()
	if instance == null or instance.protocol == null:
		print("RESULT 0 passed 1 failed")
		quit(1)
		return
	var reply: Variant = instance.protocol.handle('{"jsonrpc":"2.0","id":1,"method":"tools/list"}')
	var decoded: Variant = JSON.parse_string(reply)
	var valid: bool = decoded is Dictionary and decoded.get("result", {}).get("tools", []).size() == 26
	instance.close()
	print("RESULT ", 1 if valid else 0, " passed ", 0 if valid else 1, " failed")
	quit(0 if valid else 1)
