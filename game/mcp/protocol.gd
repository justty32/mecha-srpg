extends RefCounted
const Files = preload("res://game/platform/content_files.gd")
const Json = preload("res://game/core/js_json.gd")
const Schema = preload("res://game/mcp/schema.gd")
const ToolResult = preload("res://game/mcp/result.gd")
const VERSIONS := ["2025-06-18", "2025-03-26", "2024-11-05"]
const INSTRUCTIONS := "先用 battle_list_scenarios 選情境，再 battle_new 建立戰鬥；battle_observe 看戰況、battle_legal_actions 查合法動作，把 action 原樣送入 battle_act。AI 回合可用 battle_step_ai；battle_auto 可全自動測試。"
var tools: Array
var by_name: Dictionary = {}
var server_name: String
var server_version: String

func _init(definitions: Array, name: String = "mecha-srpg", version: String = "0.1.0") -> void:
	tools = definitions
	server_name = name
	server_version = version
	for tool: Dictionary in tools: by_name[tool.name] = tool

func _encode(value: Dictionary) -> String:
	var encoded := Json.stringify(value)
	if encoded.ok: return encoded.value
	return JSON.stringify({"jsonrpc": "2.0", "id": null, "error": {"code": -32603, "message": encoded.error}})

func _error(id: Variant, code: int, message: String) -> String:
	return _encode({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}})

func _reply(id: Variant, result: Variant) -> String:
	return _encode({"jsonrpc": "2.0", "id": id, "result": result})

func handle(line: String) -> Variant:
	var parsed := Files.parse_json(line)
	if not parsed.ok: return _error(null, -32700, "無法解析 JSON")
	var request: Variant = parsed.value
	if not request is Dictionary: return _error(null, -32600, "不是合法 JSON-RPC request")
	if request.get("jsonrpc") != "2.0" or not request.get("method") is String or request.has("id") and request.id != null and not (request.id is String or request.id is float or request.id is int):
		return _error(null, -32600, "不是合法 JSON-RPC request")
	if not request.has("id"): return null
	var id: Variant = request.id
	if request.has("params") and not request.params is Dictionary: return _error(id, -32602, "params 必須是物件")
	var params: Dictionary = request.get("params", {})
	match request.method:
		"initialize":
			return _reply(id, {"protocolVersion": params.protocolVersion if params.get("protocolVersion") in VERSIONS else VERSIONS[0], "capabilities": {"tools": {"listChanged": false}}, "serverInfo": {"name": server_name, "version": server_version}, "instructions": INSTRUCTIONS})
		"ping": return _reply(id, {})
		"tools/list":
			var listed: Array = []
			for tool: Dictionary in tools:
				var entry: Dictionary = {}
				for key: String in ["name", "title", "description", "inputSchema"]:
					if tool.has(key): entry[key] = tool[key]
				listed.append(entry)
			return _reply(id, {"tools": listed})
		"tools/call":
			if not params.get("name") is String or params.has("arguments") and not params.arguments is Dictionary: return _error(id, -32602, "工具呼叫需要 name 字串與 arguments 物件")
			if not by_name.has(params.name): return _error(id, -32602, "未知工具：" + params.name)
			var tool: Dictionary = by_name[params.name]
			var arguments: Dictionary = params.get("arguments", {})
			var errors := Schema.validate(tool.inputSchema, arguments)
			return _reply(id, ToolResult.failure("；".join(errors)) if not errors.is_empty() else tool.handler.call(arguments))
		_: return _error(id, -32601, "未知方法：" + request.method)
