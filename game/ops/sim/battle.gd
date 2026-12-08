extends RefCounted
static func default_battle_runner(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
	return load("res://game/ops/sortie/run.gd").run_sortie(s,ctx,sortie)
