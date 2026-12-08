extends RefCounted

const Storage = preload("res://game/ui/shared/storage.gd")
var storage := Storage.new("user://battle-display.json")
var animation: int = 0
var zoom: int = 0

func _init() -> void:
	var value: Variant = storage.read_value()
	if not value is Dictionary or value.get("version") != 1: return
	var mode: Variant = value.get("animation", 0)
	var scale: Variant = value.get("zoom", 0)
	if mode is float or mode is int: animation = clampi(int(mode), 0, 2)
	if scale is float or scale is int: zoom = clampi(int(scale), 0, 96)

func save(mode: int, scale: int) -> void:
	animation = mode
	zoom = scale
	storage.write_value({"version": 1, "animation": mode, "zoom": scale})
