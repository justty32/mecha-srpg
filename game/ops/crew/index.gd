extends RefCounted

const Result = preload("res://game/core/result.gd")

static func ship_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	for path: String in ["workqueue", "soul", "medbay", "hangar"]:
		var script: Variant = load("res://game/ops/crew/" + path + ".gd")
		var method: String = "workqueue_daily5" if path == "workqueue" else path + "_daily5"
		var finished: Dictionary = script.call(method, s, ctx)
		if not Result.is_ok(finished): return finished
	var cfg: Dictionary = load("res://game/ops/crew/shared.gd").rules(ctx)
	if not Result.is_ok(cfg): return cfg
	s.ship.fuel["cur"] = clamp(s.ship.fuel.cur + s.ship.fuel.regen - cfg.value.shipFuel, 0, s.ship.fuel.max)
	s.ship.hull["cur"] = clamp(s.ship.hull.cur + s.ship.hull.regen - cfg.value.shipHull, 0, s.ship.hull.max)
	return Result.success(null)

static func ledger_daily6(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/wages.gd").ledger_daily6(s, ctx)

static func cmd_pay(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/wages.gd").cmd_pay(s, ctx, cmd)

static func recruits_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/recruit.gd").recruits_daily7(s, ctx)

static func cmd_hire(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/recruit.gd").cmd_hire(s, ctx, cmd)

static func cmd_fire(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/recruit.gd").cmd_fire(s, ctx, cmd)

static func roster_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/roster.gd").roster_daily7(s, ctx)

static func roster_return(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/roster.gd").roster_return(s, ctx)

static func register_death(s: Dictionary, ctx: Dictionary, id: String, cause: String) -> Dictionary:
	return load("res://game/ops/crew/roster.gd").register_death(s, ctx, id, cause)

static func prepare_growth(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	return load("res://game/ops/crew/roster.gd").prepare_growth(s, ctx, id)

static func workqueue_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/workqueue.gd").workqueue_daily5(s, ctx)

static func cmd_queue(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/workqueue.gd").cmd_queue(s, ctx, cmd)

static func cmd_reorder(s: Dictionary, _ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/workqueue.gd").cmd_reorder(s, _ctx, cmd)

static func hangar_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/hangar.gd").hangar_daily5(s, ctx)

static func cmd_assign(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/hangar.gd").cmd_assign(s, ctx, cmd)

static func soul_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/soul.gd").soul_daily5(s, ctx)

static func open_soul_node(s: Dictionary, ctx: Dictionary, soul: String, node: String) -> Dictionary:
	return load("res://game/ops/crew/soul.gd").open_soul_node(s, ctx, soul, node)

static func cmd_accompany(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/soul.gd").cmd_accompany(s, ctx, cmd)

static func medbay_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/medbay.gd").medbay_daily5(s, ctx)

static func cmd_wake(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/names.gd").cmd_wake(s, ctx, cmd)

static func apply_name(s: Dictionary, ctx: Dictionary, mech: String, by: String, name: String) -> Dictionary:
	return load("res://game/ops/crew/names.gd").apply_name(s, ctx, mech, by, name)

static func restraint_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/restraint.gd").restraint_daily5(s, ctx)

static func cmd_devour(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/restraint.gd").cmd_devour(s, ctx, cmd)
