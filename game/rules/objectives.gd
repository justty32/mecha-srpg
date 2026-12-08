extends RefCounted

const State = preload("res://game/rules/state.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Result = preload("res://game/core/result.gd")
const Exits = preload("res://game/rules/exits.gd")

const CallGuard = preload("res://game/rules/call_guard.gd")
static var _deferred := CallGuard.new()

static func objective_done(ctx: Dictionary, objective: Dictionary) -> Variant:
	var s: Dictionary = ctx.s
	var runtime := State.rt(s)
	if State.failed(runtime):
		return runtime
	var params: Dictionary = objective.params
	var target: Variant = params.get("unit")
	var slot: String = objective["for"]
	var targets := _targets(params)
	match objective.kind:
		"eliminate":
			for id: String in State.sorted_keys(s.units):
				var enemy: String = s.units[id].owner
				if runtime.unitStatus.get(id) == "active" and enemy != "berserk" and _matches(ctx, slot, enemy, params.get("slots")):
					return false
			return true
		"survive":
			return _number(params.get("rounds")) and s.round >= params.rounds
		"capture":
			return target is String and runtime.unitStatus.get(target) == "captured" and s.units[target].owner == slot
		"killTarget":
			return not targets.is_empty() and targets.all(func(id: String) -> bool: return runtime.unitStatus.get(id) == "dead")
		"reachExit":
			return target is String and s.units.has(target) and s.units[target].owner == slot and _at_exit(s, target, slot)
		"escort":
			return not targets.is_empty() and targets.all(func(id: String) -> bool: return _at_exit(s, id, slot))
		"hold":
			if not _number(params.get("rounds")) or params.rounds <= 0:
				return false
			var key := JsJson.stringify(objective)
			if not Result.is_ok(key):
				return key
			return runtime.get("holdProgress", {}).get(key.value, {}).get("count", 0) >= params.rounds
	return null

static func _number(value: Variant) -> bool:
	return value is int or value is float

static func _targets(params: Dictionary) -> Array:
	var ids := []
	if params.get("units") is Array:
		for entry: Variant in params.units:
			if entry is String and entry not in ids:
				ids.append(entry)
	if params.get("unit") is String and not params.unit.is_empty() and params.unit not in ids:
		ids.append(params.unit)
	return ids

static func _at_exit(s: Dictionary, id: String, slot: String) -> bool:
	if not s.units.has(id):
		return false
	var status: Variant = s.rt.unitStatus.get(id)
	return status == "retreated" or (status == "active" and Exits.exits_for(s, slot).any(func(c: Dictionary) -> bool:
		return State.distance(c, s.units[id].pos) == 0))

static func _matches(ctx: Dictionary, slot: String, other: String, targets: Variant) -> bool:
	return other in targets if targets is Array else State.hostile_slots(ctx, slot, other)

static func _advance_hold(ctx: Dictionary, objective: Dictionary) -> Variant:
	var s: Dictionary = ctx.s
	var runtime: Dictionary = s.rt
	if not runtime.has("holdProgress"):
		runtime["holdProgress"] = {}
	var progress: Dictionary = runtime.holdProgress
	var key := JsJson.stringify(objective)
	if not Result.is_ok(key):
		return key
	var previous: Dictionary = progress.get(key.value, {})
	if previous.get("round") == s.round:
		return null
	var zone: Variant = objective.params.get("zone")
	if zone is Array:
		zone = zone.filter(func(cell: Variant) -> bool: return cell is Dictionary and _number(cell.get("x")) and _number(cell.get("y")))
	var slot: String = objective["for"]
	var friendly := false
	var enemy := false
	for id: String in State.sorted_keys(s.units):
		if runtime.unitStatus.get(id) != "active":
			continue
		var u: Dictionary = s.units[id]
		if zone is Array and not zone.any(func(c: Dictionary) -> bool: return State.distance(c, u.pos) == 0):
			continue
		friendly = friendly or u.owner == slot
		enemy = enemy or (zone is Array and State.hostile_slots(ctx, slot, u.owner))
	var count := 0
	if friendly and not enemy:
		count = int(previous.get("count", 0)) + 1 if previous.get("round") == s.round - 1 else 1
	progress[key.value] = {"round": s.round, "count": count}
	return null

static func evaluate_objectives(ctx: Dictionary, at_round_end: bool) -> Variant:
	var s: Dictionary = ctx.s
	var runtime := State.rt(s)
	if State.failed(runtime):
		return runtime
	if runtime.outcome != null:
		return runtime.outcome
	var slots := State.sorted_keys(s.factions)
	slots.erase("berserk")
	var objectives: Array = runtime.objectives
	if objectives.is_empty():
		objectives = slots.map(func(slot: String) -> Dictionary:
			return {"kind": "eliminate", "params": {}, "for": slot, "onComplete": "win"})
	var ids := State.sorted_keys(s.units)
	for o: Dictionary in objectives:
		if o.kind == "hold" and at_round_end:
			var advanced: Variant = _advance_hold(ctx, o)
			if State.failed(advanced):
				return advanced
		if o.onComplete == "continue" or (o.kind == "survive" and not at_round_end):
			continue
		var complete: Variant = objective_done(ctx, o)
		if State.failed(complete):
			return complete
		if not complete:
			continue
		var winner: Variant = o["for"] if o.onComplete == "win" else _surviving_enemy(ctx, slots, ids, o["for"])
		runtime["outcome"] = {"winner": winner, "reason": o.kind}
		if o.kind == "eliminate":
			for id: String in ids:
				if runtime.unitStatus.get(id) == "retreated" and _matches(ctx, o["for"], s.units[id].owner, o.params.get("slots")):
					runtime.outcome["detail"] = "repelled"
					break
		break
	if runtime.outcome == null:
		for slot: String in slots:
			var friendly := false
			var enemy_active := false
			var enemy_retreated := false
			for id: String in ids:
				var u: Dictionary = s.units[id]
				var status: Variant = runtime.unitStatus.get(id)
				friendly = friendly or (u.owner == slot and status == "active")
				if State.hostile_slots(ctx, slot, u.owner):
					enemy_active = enemy_active or status == "active"
					enemy_retreated = enemy_retreated or status == "retreated"
			if friendly and not enemy_active and enemy_retreated:
				runtime["outcome"] = {"winner": slot, "reason": "repelled", "detail": "repelled"}
				break
	if runtime.outcome == null and at_round_end and runtime.maxRounds != null and s.round >= runtime.maxRounds:
		runtime["outcome"] = {"winner": null, "reason": "timeout"}
	if runtime.outcome != null:
		var deferred: Variant = _deferred.find(ctx.s) if not at_round_end else null
		if deferred != null:
			deferred["active"] = runtime.active
		else:
			var event := State.emit(ctx, "BattleEnd", runtime.outcome)
			if State.failed(event):
				return event
	return runtime.outcome

static func _surviving_enemy(ctx: Dictionary, slots: Array, ids: Array, loser: String) -> Variant:
	for slot: String in slots:
		if slot != loser and State.hostile_slots(ctx, loser, slot):
			for id: String in ids:
				if ctx.s.units[id].owner == slot and ctx.s.rt.unitStatus.get(id) == "active":
					return slot
	return null

static func defer_battle_end(ctx: Dictionary, fn: Callable) -> Variant:
	var deferred: Variant = _deferred.enter(ctx.s)
	if deferred == null:
		return fn.call()
	var result: Variant = fn.call()
	_deferred.leave()
	if State.failed(result):
		return result
	var runtime: Dictionary = ctx.s.rt
	if deferred.has("active") and runtime.outcome != null:
		var active: Variant = runtime.active
		runtime["active"] = deferred.active
		var event := State.emit(ctx, "BattleEnd", runtime.outcome)
		runtime["active"] = active
		if State.failed(event):
			return event
	return result

static func register(hooks: Dictionary) -> void:
	hooks.on_signal.call("roundEnd", "people.objectives.round", 100, _check_round)
	hooks.on_signal.call("unitDied", "people.objectives.death", 100, _check_removal)
	hooks.on_signal.call("unitRemoved", "people.objectives.removal", 100, _check_removal)

static func _check_round(ctx: Dictionary, _p: Dictionary) -> Variant:
	return evaluate_objectives(ctx, true)

static func _check_removal(ctx: Dictionary, _p: Dictionary) -> Variant:
	return evaluate_objectives(ctx, false)
