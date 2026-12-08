extends RefCounted
const Result = preload("res://game/core/result.gd")

static func world_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	for task in [["world/rifts", "rifts_daily2"], ["war/index", "diplomacy_daily2b"], ["war/index", "operations_daily2c"], ["world/pressure", "pressure_daily2"], ["world/places", "places_daily2"], ["world/actions", "actions_daily2"], ["war/index", "war_actions_daily2d"]]:
		var script: GDScript = load("res://game/ops/%s.gd" % task[0])
		var r: Dictionary = Callable(script, task[1]).call(s, ctx)
		if not Result.is_ok(r): return r
	if s.get("warRng") and s.clock.dom == 1:
		return load("res://game/ops/war/index.gd").rnd_monthly2f(s, ctx)
	return Result.success(null)

static func rifts_daily2(s: Dictionary, ctx: Dictionary, hooks: Dictionary = {}) -> Dictionary:
	return load("res://game/ops/world/rifts.gd").rifts_daily2(s,ctx,hooks)

static func on_battle_rift(s: Dictionary, ctx: Dictionary, rift_id: String, outcome: String) -> Dictionary:
	return load("res://game/ops/world/rifts.gd").on_battle_rift(s,ctx,rift_id,outcome)

static func rift_definition(ctx: Dictionary, rift: Dictionary) -> Dictionary:
	return load("res://game/ops/world/rifts.gd").rift_definition(ctx,rift)

static func next_spring(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/rifts.gd").next_spring(s,ctx)

static func pressure_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/pressure.gd").pressure_daily2(s,ctx)

static func poisson(rng: Dictionary, mean: float) -> Dictionary:
	return load("res://game/ops/world/pressure.gd").poisson(rng,mean)

static func places_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/places.gd").places_daily2(s,ctx)

static func nearby_places(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	return load("res://game/ops/world/places.gd").nearby_places(s,ctx,id)

static func blight_place(s: Dictionary, ctx: Dictionary, node_id: String, rift_id: String) -> Dictionary:
	return load("res://game/ops/world/places.gd").blight_place(s,ctx,node_id,rift_id)

static func reclaim_place(s: Dictionary, ctx: Dictionary, node_id: String, rift_id: String) -> Dictionary:
	return load("res://game/ops/world/places.gd").reclaim_place(s,ctx,node_id,rift_id)

static func world_rules(ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/places.gd").world_rules(ctx)

static func actions_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/actions.gd").actions_daily2(s,ctx)

static func move_daily3(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/move.gd").move_daily3(s,ctx)

static func shortest_path(s: Dictionary, ctx: Dictionary, from: Variant, to: Variant, offset: float = 0) -> Dictionary:
	return load("res://game/ops/world/move.gd").shortest_path(s,ctx,from,to,offset)

static func cmd_sail(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/move.gd").cmd_sail(s,ctx,cmd)

static func cmd_dock(s: Dictionary, ctx: Dictionary, _cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/move.gd").cmd_dock(s,ctx,_cmd)

static func cmd_drift(s: Dictionary, ctx: Dictionary, _cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/move.gd").cmd_drift(s,ctx,_cmd)

static func cmd_map(_s: Dictionary, _ctx: Dictionary, _cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/move.gd").cmd_map(_s,_ctx,_cmd)

static func markets_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/market.gd").markets_daily7(s,ctx)

static func market_price(s: Dictionary, ctx: Dictionary, market: Dictionary, item: Dictionary, condition: float = 1) -> Dictionary:
	return load("res://game/ops/world/market.gd").market_price(s,ctx,market,item,condition)

static func cmd_trade(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/market.gd").cmd_trade(s,ctx,cmd)

static func resupply_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/resupply.gd").resupply_daily7(s,ctx)

static func cmd_explore(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/explore.gd").cmd_explore(s,ctx,cmd)
