extends RefCounted

const Full = preload("res://tests/godot/ui/battle/parity/session_full.gd")

static func run(t: Variant, db: Variant) -> void:
	Full.spectate(t, db)
