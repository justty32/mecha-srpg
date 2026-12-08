extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Effects = preload("res://game/rules/effects.gd")
const Pools = preload("res://game/rules/pools.gd")
const Result = preload("res://game/core/result.gd")
const JsJson = preload("res://game/core/js_json.gd")

const CallGuard = preload("res://game/rules/call_guard.gd")
static var _advancing := CallGuard.new()

static func drain_sustained(ctx: Dictionary, u: Dictionary) -> Variant:
	var sustained: Array = u.sustained.duplicate()
	sustained.sort()
	for aid: String in sustained:
		var ability := State.require_def(ctx, "ability", aid)
		if State.failed(ability):
			return ability
		var pid: Variant = State.commander_of(ctx, u.id)
		if State.failed(pid):
			return pid
		if ability.has("actorRole"):
			pid = null
			var seats: Variant = State.seats_of(ctx, u.id)
			if State.failed(seats):
				return seats
			for seat: Dictionary in seats:
				if seat.role == ability.actorRole:
					pid = seat.person
					break
		var subject := {"unit": u.id}
		if pid != null:
			subject["person"] = pid
		var costs := []
		for c: Dictionary in ability.get("sustain", {}).get("drain", []):
			var amount := State.eval_num(ctx, c.amount, subject)
			if not Result.is_ok(amount):
				return amount
			var cost := c.duplicate()
			cost["amount"] = amount.value
			costs.append(cost)
		var payable: Variant = Pools.can_pay(ctx, u.id, pid, costs)
		if State.failed(payable):
			return payable
		var status: Variant
		if payable:
			status = Pools.pay(ctx, u.id, pid, costs, "sustain-drain")
		else:
			status = Hooks.dispatch_signal(ctx, "poolDepleted", {"owner": u.id, "kind": "unit", "pool": costs[0].pool if not costs.is_empty() else ""})
		if State.failed(status):
			return status
	return null

static func advance(ctx: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if runtime.outcome != null:
		runtime["active"] = null
		return null
	if _advancing.enter(ctx.s) == null:
		return null
	var status: Variant = _advance(ctx, runtime)
	_advancing.leave()
	return status

static func _advance(ctx: Dictionary, runtime: Dictionary) -> Variant:
	var turn: Variant = ModuleCache.resolve_module("turn")
	while runtime.outcome == null:
		for id: String in State.sorted_keys(ctx.s.units):
			if runtime.unitStatus.get(id) == "active" and id not in ctx.s.order:
				ctx.s.order.append(id)
		var next: Variant = null
		for id: String in ctx.s.order:
			if runtime.unitStatus.get(id) == "active" and id not in runtime.acted:
				next = id
				break
		if next != null:
			var resumed: bool = next in runtime.waited
			runtime["waited"] = runtime.waited.filter(func(id: String) -> bool: return id != next)
			var begun: Variant = turn.begin_turn(ctx, next, resumed)
			if State.failed(begun):
				return begun
		else:
			runtime["active"] = null
			var event := State.emit(ctx, "RoundEnd", {"round": ctx.s.round})
			if State.failed(event):
				return event
			var signaled: Variant = Hooks.dispatch_signal(ctx, "roundEnd", {"round": ctx.s.round})
			if State.failed(signaled):
				return signaled
			if runtime.outcome != null:
				return null
			if runtime.maxRounds == null:
				var can_act := false
				for id: String in State.sorted_keys(ctx.s.units):
					if runtime.unitStatus.get(id) == "active" and ctx.s.units[id].controlMode not in ["none", "disabled"]:
						can_act = true
						break
				if not can_act:
					return null
			var started: Variant = turn.start_round(ctx)
			if State.failed(started):
				return started
		if runtime.active != null:
			return null
	runtime["active"] = null
	return null

static func register(hooks: Dictionary) -> void:
	for name: String in ["unitDied", "unitRemoved"]:
		hooks.on_signal.call(name, "presence.aura-stop", -10, _stop_aura)

static func _stop_aura(ctx: Dictionary, p: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var source: Variant = p.get("unit")
	var presence: Variant = runtime.get("presences", {}).get(source)
	if not source is String or presence == null:
		return null
	var keys := JsJson.object_keys(ctx.s.units)
	if not keys.ok:
		return keys
	var units: Array[Dictionary] = []
	for id: String in keys.value:
		units.append(ctx.s.units[id])
	for u: Dictionary in units:
		for e: Dictionary in u.effects.duplicate():
			if e.source == source and e.effect == presence.aura:
				var removed: Variant = Effects.remove_effect(ctx, e.uid, "source-removed")
				if State.failed(removed):
					return removed
	return null
