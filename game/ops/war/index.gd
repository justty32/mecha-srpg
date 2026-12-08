extends RefCounted

const Result = preload("res://game/core/result.gd")

static func diplomacy_daily2b(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if not s.has("relations"): return Result.success(null)
	for entry: Array in [["drivers", "daily_drivers"], ["treaties", "treaties_daily"], ["relations", "flush_relations2"], ["forces", "forces_daily"]]:
		var finished: Dictionary = load("res://game/ops/war/" + entry[0] + ".gd").call(entry[1], s, ctx)
		if not Result.is_ok(finished): return finished
	return Result.success(null)

static func war_actions_daily2d(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/war/action_daily.gd").war_actions_daily2d(s, ctx)

static func init_war(s: Dictionary, ctx: Dictionary, seed: Variant) -> Dictionary:
	return load("res://game/ops/war/state.gd").init_war(s, ctx, seed)

static func operations_daily2c(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/war/operations.gd").operations_daily2c(s, ctx)

static func rnd_monthly2f(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/war/rnd.gd").rnd_monthly2f(s, ctx)

static func change_relation(s: Dictionary, ctx: Dictionary, a: String, b: String, delta: float, reason: String, grievance: float = 0) -> bool:
	return load("res://game/ops/war/relations.gd").change_relation(s, ctx, a, b, delta, reason, grievance)

static func relation(s: Dictionary, a: String, b: String) -> Variant:
	return load("res://game/ops/war/relations.gd").relation(s, a, b)

static func faction_id(s: Dictionary, ctx: Dictionary, id: String) -> Variant:
	return load("res://game/ops/war/relations.gd").faction_id(s, ctx, id)

static func flush_relations2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/war/relations.gd").flush_relations2(s, ctx)
