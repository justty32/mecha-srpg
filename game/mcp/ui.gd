extends RefCounted
const Results = preload("res://game/mcp/result.gd")
var capture: Callable

func _init(provider: Callable = Callable()) -> void:
	capture = provider

func definitions() -> Array:
	return [{"name": "ui_screenshot", "title": "原生戰場截圖", "description": "回傳原生戰場 PNG；headless dummy renderer 無可用渲染 provider 時明確回報錯誤。", "inputSchema": {"type": "object", "additionalProperties": false, "properties": {
		"query": {"type": "string", "description": "URL 查詢字串（不含 ?）"},
		"width": {"type": "integer", "minimum": 320, "maximum": 3840, "default": 1280},
		"height": {"type": "integer", "minimum": 240, "maximum": 2160, "default": 800},
		"settleMs": {"type": "integer", "minimum": 0, "maximum": 10000, "default": 300},
		"rebuild": {"type": "boolean"}, "steps": {"type": "integer", "minimum": 0, "maximum": 200, "default": 0}
	}}, "handler": screenshot}]

func screenshot(args: Dictionary) -> Dictionary:
	var options := {"query": "", "width": 1280, "height": 800, "settleMs": 300, "steps": 0, "rebuild": false}
	options.merge(args, true)
	if capture.is_valid(): return capture.call(options)
	return Results.failure("ui_screenshot：Godot headless 渲染不可用；尚未驗證原生 PNG 擷取環境。")
