extends RefCounted

static func on_muster(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/merc.gd").on_muster(s, ctx, op)
static func player_engages(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/merc.gd").player_engages(s, ctx, op)
static func on_operation_end(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/merc.gd").on_operation_end(s, ctx, op)
