extends RefCounted
const McpEnvironment = preload("res://game/mcp/environment.gd")
const Hub = preload("res://game/mcp/battle_hub.gd")
const Battle = preload("res://game/mcp/battle.gd")
const Campaign = preload("res://game/mcp/campaign.gd")
const Ui = preload("res://game/mcp/ui.gd")
const Protocol = preload("res://game/mcp/protocol.gd")
const Files = preload("res://game/platform/content_files.gd")
var env: Variant
var hub: Variant
var battle: Variant
var campaign: Variant
var ui: Variant
var protocol: Variant

func _init(environment: Variant = null, capture: Callable = Callable()) -> void:
	env = environment if environment != null else McpEnvironment.new()
	hub = Hub.new(env)
	battle = Battle.new(env, hub)
	campaign = Campaign.new(env, hub)
	ui = Ui.new(capture)
	var loaded := Files.read_json("res://game/mcp/definitions.json")
	var tools: Array = []
	if loaded.ok:
		for definition: Dictionary in loaded.value:
			var tool := definition.duplicate(true)
			var name: String = tool.name
			var target: Variant = battle if name.begins_with("battle_") else campaign if name.begins_with("campaign_") else ui
			tool["handler"] = func(args: Dictionary) -> Dictionary:
				return target.screenshot(args) if name == "ui_screenshot" else target.call_tool(name, args)
			tools.append(tool)
	else: printerr("MCP definitions unavailable: ", loaded.error)
	protocol = Protocol.new(tools)

func close() -> void:
	campaign.close_all()
	hub.close_all()
	protocol.tools.clear()
	protocol.by_name.clear()
