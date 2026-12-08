extends RefCounted

const Targets = preload("res://game/ops/war/targets.gd")

static func active_operation(op: Dictionary) -> bool: return Targets.active_operation(op)
static func place_owner(s: Dictionary, ctx: Dictionary, node: String) -> Variant: return Targets.place_owner(s, ctx, node)
static func operation_targets(s: Dictionary, ctx: Dictionary, actor: String, def: Dictionary) -> Dictionary: return Targets.operation_targets(s, ctx, actor, def)
static func target_strength(s: Dictionary, ctx: Dictionary, target: Dictionary, def: Dictionary) -> Dictionary: return Targets.target_strength(s, ctx, target, def)
static func operation_allowed(s: Dictionary, ctx: Dictionary, actor: String, def: Dictionary, target: Dictionary) -> Dictionary: return Targets.operation_allowed(s, ctx, actor, def, target)
static func start_operation(s: Dictionary, ctx: Dictionary, actor: String, id: String, explicit: Variant = null) -> Dictionary: return load("res://game/ops/war/operation_start.gd").start_operation(s, ctx, actor, id, explicit)
static func end_operation(s: Dictionary, ctx: Dictionary, op: Dictionary, outcome: String) -> Dictionary: return load("res://game/ops/war/operation_flow.gd").end_operation(s, ctx, op, outcome)
static func operation_scope(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/operation_flow.gd").operation_scope(s, ctx, op)
static func operations_daily2c(s: Dictionary, ctx: Dictionary) -> Dictionary: return load("res://game/ops/war/operation_daily.gd").operations_daily2c(s, ctx)
