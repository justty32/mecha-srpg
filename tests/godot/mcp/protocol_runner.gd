extends SceneTree
const Protocol = preload("res://game/mcp/protocol.gd")
const Results = preload("res://game/mcp/result.gd")
const Schema = preload("res://game/mcp/schema.gd")
var passed: int = 0
var failed: int = 0

func check(condition: bool, label: String) -> void:
	if condition: passed += 1
	else: failed += 1; printerr("FAIL ", label)

func _initialize() -> void:
	var server := Protocol.new([{"name": "echo", "description": "回音", "inputSchema": {"type": "object", "properties": {"n": {"type": "integer"}}, "required": ["n"]}, "handler": func(args: Dictionary) -> Dictionary: return Results.success("成功", args)}])
	for version: String in ["2025-06-18", "2025-03-26", "2024-11-05", "unknown"]:
		var response: Dictionary = JSON.parse_string(server.handle(JSON.stringify({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":version}})))
		check(response.result.protocolVersion == ("2025-06-18" if version == "unknown" else version), "protocol version")
	for line: String in ["[]", "null", "{}", '{"jsonrpc":"2.0","method":"ping","id":{}}']:
		check(JSON.parse_string(server.handle(line)).error.code == -32600, "invalid request incl batch")
	check(JSON.parse_string(server.handle("{")).error.code == -32700, "parse error")
	for method: String in ["notifications/initialized", "ping", "unknown"]:
		check(server.handle(JSON.stringify({"jsonrpc":"2.0","method":method})) == null, "notification")
	for id: Variant in [null, 3, "文字"]:
		var response: Dictionary = JSON.parse_string(server.handle(JSON.stringify({"jsonrpc":"2.0","id":id,"method":"ping"})))
		check(response.id == id and response.result.is_empty(), "id and ping")
	var call: Dictionary = JSON.parse_string(server.handle('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"n":2}}}'))
	check(call.result.structuredContent.n == 2, "echo call")
	call = JSON.parse_string(server.handle('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"n":"bad"}}}'))
	check(call.result.isError == true, "schema rejects")
	var schema := {"type":"object","properties":{"rows":{"type":"array","items":{"type":"integer","minimum":1,"maximum":3}},"value":{"anyOf":[{"type":"string","enum":["好"]},{"type":"boolean"}]}},"required":["rows","value"],"additionalProperties":false}
	check(Schema.validate(schema, {"rows":[1,3],"value":true}).is_empty(), "schema positive")
	check(Schema.validate(schema, {"rows":[0,4,1.5],"value":"錯","extra":1}).size() >= 5, "schema negative")
	var ui := preload("res://game/mcp/ui.gd").new()
	check(ui.screenshot({}).isError == true, "capture unavailable is error")
	var provider := preload("res://game/mcp/ui.gd").new(func(args: Dictionary) -> Dictionary: return Results.failure(str(args.width)))
	check(provider.screenshot({}).content[0].text == "1280", "capture default width")
	check(provider.screenshot({"width":640}).content[0].text == "640", "capture override")
	if "--negative" in OS.get_cmdline_user_args(): check(false, "deliberate runner failure")
	print("RESULT ", passed, " passed ", failed, " failed")
	quit(1 if failed > 0 else 0)
