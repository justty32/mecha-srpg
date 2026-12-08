extends RefCounted
static func validate_sortie(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary: return load("res://game/ops/sortie/validate.gd").validate_sortie(s,ctx,sortie)
static func generate_scenario(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary: return load("res://game/ops/sortie/scenario.gd").generate_scenario(s,ctx,sortie)
static func apply_battle_result(s: Dictionary,ctx: Dictionary,sortie: Dictionary,result: Dictionary) -> Dictionary: return load("res://game/ops/sortie/apply.gd").apply_battle_result(s,ctx,sortie,result)
static func run_sortie(s: Dictionary,ctx: Dictionary,sortie: Dictionary,opts: Dictionary={}) -> Dictionary: return load("res://game/ops/sortie/run.gd").run_sortie(s,ctx,sortie,opts)
static func sortie_battle_setup(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary: return load("res://game/ops/sortie/run.gd").sortie_battle_setup(s,ctx,sortie)
