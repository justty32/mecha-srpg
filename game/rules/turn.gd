extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Pools = preload("res://game/rules/pools.gd")
const Effects = preload("res://game/rules/effects.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Objectives = preload("res://game/rules/objectives.gd")
const Result = preload("res://game/core/result.gd")

static func initiative_of(ctx: Dictionary, unit_id: String) -> Variant:
	var pid: Variant = State.commander_of(ctx, unit_id)
	if State.failed(pid):
		return pid
	var carrier := State.person(ctx, pid) if pid != null else State.unit(ctx, unit_id)
	if State.failed(carrier):
		return carrier
	var subject := {"unit": unit_id}
	if pid != null:
		subject["person"] = pid
	var attr: Variant = Contribs.role_attr(ctx, subject, "initiative")
	if State.failed(attr):
		return attr
	var factor: Variant = State.constant(ctx, "fatigueInitiativeK")
	if State.failed(factor):
		return factor
	return float(attr) - float(carrier.pools.get("fatigue", {}).get("cur", 0)) * float(factor)

static func compute_order(ctx: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var order := []
	for id: String in State.sorted_keys(ctx.s.units):
		if runtime.unitStatus.get(id) == "active":
			var initiative: Variant = initiative_of(ctx, id)
			if State.failed(initiative):
				return initiative
			order.append({"id": id, "initiative": initiative})
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.initiative > b.initiative or (a.initiative == b.initiative and State.key_precedes(a.id, b.id)))
	return order.map(func(item: Dictionary) -> String: return item.id)

static func apply_presence_auras(ctx: Dictionary, target: Variant = null) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var presences: Dictionary = runtime.get("presences", {})
	for source: String in State.sorted_keys(presences):
		if not ctx.s.units.has(source) or runtime.unitStatus.get(source) not in ["presence", "active"]:
			continue
		for id: String in ([target] if target != null else State.sorted_keys(ctx.s.units)):
			if id == source or runtime.unitStatus.get(id) != "active":
				continue
			var pid: Variant = State.commander_of(ctx, id)
			if State.failed(pid):
				return pid
			var subject := {"unit": id}
			if pid != null:
				subject["person"] = pid
			var applied: Variant = Effects.apply_effect(ctx, presences[source].aura, subject, source)
			if State.failed(applied):
				return applied
	return null

static func start_battle(ctx: Dictionary) -> Dictionary:
	var event := State.emit(ctx, "BattleStart", {"units": State.sorted_keys(ctx.s.units)})
	if State.failed(event):
		return event
	var started: Variant = Objectives.defer_battle_end(ctx, _initial_round.bind(ctx))
	return started if State.failed(started) else Result.success(null)

static func _initial_round(ctx: Dictionary) -> Variant:
	var aura: Variant = apply_presence_auras(ctx)
	return aura if State.failed(aura) else start_round(ctx)

static func start_round(ctx: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	runtime["active"] = null
	if runtime.outcome != null:
		return null
	ctx.s["round"] = float(ctx.s.round) + 1.0
	for key: String in ["acted", "waited", "waitUsed"]:
		runtime[key] = []
	var event := State.emit(ctx, "RoundStart", {"round": ctx.s.round})
	if State.failed(event):
		return event
	for unit_id: String in State.sorted_keys(ctx.s.units):
		var ticked: Variant = Effects.tick_effects(ctx, "rounds", {"unit": unit_id})
		if State.failed(ticked):
			return ticked
	for person_id: String in State.sorted_keys(ctx.s.persons):
		var ticked: Variant = Effects.tick_effects(ctx, "rounds", {"person": person_id})
		if State.failed(ticked):
			return ticked
	var tick: Variant = Effects.tick_effects(ctx, "rounds", "field")
	if State.failed(tick):
		return tick
	var signal_result: Variant = Hooks.dispatch_signal(ctx, "roundStart", {"round": ctx.s.round})
	if State.failed(signal_result):
		return signal_result
	var order: Variant = compute_order(ctx)
	if State.failed(order):
		return order
	ctx.s["order"] = order
	if runtime.outcome == null and not order.is_empty():
		return begin_turn(ctx, order[0], false)
	return null

static func begin_turn(ctx: Dictionary, unit_id: String, resumed: bool) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if runtime.outcome != null:
		runtime["active"] = null
		return null
	runtime["active"] = unit_id
	var event := State.emit(ctx, "TurnStart", {"unit": unit_id, "resumed": resumed})
	if State.failed(event):
		return event
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	if not resumed:
		var started: Variant = _new_turn(ctx, u)
		if State.failed(started):
			return started
	var status: Variant = Hooks.dispatch_signal(ctx, "turnStartPost", {"unit": unit_id, "resumed": resumed})
	if State.failed(status):
		return status
	if runtime.outcome != null:
		runtime["active"] = null
		return null
	if runtime.unitStatus.get(unit_id) != "active" or u.controlMode in ["none", "disabled"]:
		return end_turn(ctx)
	return null

static func _new_turn(ctx: Dictionary, u: Dictionary) -> Variant:
	var unit_id: String = u.id
	u["motion"] = {"dx": 0, "dy": 0}
	u["moveSpent"] = 0
	u.erase("defense")
	var status: Variant = Hooks.dispatch_signal(ctx, "turnStartPre", {"unit": unit_id})
	if State.failed(status):
		return status
	status = _dispatch_owner_hooks(ctx, unit_id, "onTurnStart")
	if State.failed(status):
		return status
	var terrain := State.terrain_at(ctx, u.pos)
	if State.failed(terrain):
		return terrain
	var pid: Variant = State.commander_of(ctx, unit_id)
	if State.failed(pid):
		return pid
	var subject := {"unit": unit_id, "cell": u.pos, "faction": u.owner}
	if pid != null:
		subject["person"] = pid
	for effect: Variant in terrain.onTurnStart:
		status = Effects.apply_effect(ctx, effect, subject, terrain.id)
		if State.failed(status):
			return status
	for phase: String in ["tick", "aura", "regen"]:
		status = _owner_phase(ctx, unit_id, phase)
		if State.failed(status):
			return status
	for id: String in State.sorted_keys(u.cooldowns):
		u.cooldowns[id] = maxf(0, float(u.cooldowns[id]) - 1.0)
	return _regen_layers(ctx, u)

static func _owner_phase(ctx: Dictionary, id: String, phase: String) -> Variant:
	if phase == "aura":
		return apply_presence_auras(ctx, id)
	var primary: Variant = Effects.tick_effects(ctx, "ownerTurns", {"unit": id}) if phase == "tick" else Pools.regen_tick(ctx, {"unit": id})
	if State.failed(primary):
		return primary
	var seats: Variant = State.seats_of(ctx, id)
	if State.failed(seats):
		return seats
	for seat: Dictionary in seats:
		var status: Variant = Effects.tick_effects(ctx, "ownerTurns", {"person": seat.person}) if phase == "tick" else Pools.regen_tick(ctx, {"person": seat.person})
		if State.failed(status):
			return status
	return null

static func _dispatch_owner_hooks(ctx: Dictionary, id: String, hook: String) -> Variant:
	var status: Variant = Hooks.dispatch_hook(ctx, hook, {"unit": id})
	if State.failed(status):
		return status
	var seats: Variant = State.seats_of(ctx, id)
	if State.failed(seats):
		return seats
	for seat: Dictionary in seats:
		status = Hooks.dispatch_hook(ctx, hook, {"person": seat.person})
		if State.failed(status):
			return status
	return null

static func _regen_layers(ctx: Dictionary, u: Dictionary) -> Variant:
	for id: String in State.sorted_keys(u.parts):
		var part: Dictionary = u.parts[id]
		var defs: Variant = State.layer_defs(ctx, u.id, id)
		if State.failed(defs):
			return defs
		if part.broken:
			continue
		for index: int in range(defs.size()):
			var def: Dictionary = defs[index]
			if not def.has("regen"):
				continue
			var layer: Dictionary = part.layers[index]
			var value := State.eval_num(ctx, def.regen, {"unit": u.id})
			if not Result.is_ok(value):
				return value
			var amount := minf(float(def.hp) - float(layer.hp), maxf(0, value.value))
			if def.has("regenPool"):
				amount = minf(amount, u.pools.get(def.regenPool, {}).get("cur", 0))
			if amount <= 0:
				continue
			if def.has("regenPool"):
				var spent: Variant = Pools.change_pool(ctx, {"unit": u.id}, def.regenPool, -amount, "layer-regen")
				if State.failed(spent):
					return spent
			layer["hp"] = float(layer.hp) + amount
			layer["broken"] = layer.hp <= 0
	return null

static func end_turn(ctx: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var id: Variant = runtime.active
	if id == null:
		return null
	if runtime.outcome != null:
		runtime["active"] = null
		return null
	var u := State.unit(ctx, id)
	if State.failed(u):
		return u
	var status: Variant = _dispatch_owner_hooks(ctx, id, "onTurnEnd")
	if State.failed(status):
		return status
	var sustain: Variant = ModuleCache.resolve_module("turn_advance")
	status = sustain.drain_sustained(ctx, u)
	if State.failed(status):
		return status
	status = Hooks.dispatch_signal(ctx, "turnEnd", {"unit": id})
	if State.failed(status):
		return status
	var event := State.emit(ctx, "TurnEnd", {"unit": id})
	if State.failed(event):
		return event
	if id not in runtime.acted:
		runtime.acted.append(id)
	runtime["active"] = null
	return advance(ctx)

static func advance(ctx: Dictionary) -> Variant:
	var script: Variant = ModuleCache.resolve_module("turn_advance")
	return script.advance(ctx)

static func current_actor(s: Dictionary) -> Variant:
	var runtime := State.rt(s)
	return runtime if State.failed(runtime) else runtime.active

static func register(hooks: Dictionary) -> void:
	var script: Variant = ModuleCache.resolve_module("turn_advance")
	script.register(hooks)
