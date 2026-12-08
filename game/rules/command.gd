extends "res://game/rules/ability.gd"

const Clone = preload("res://game/core/clone_state.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Effects = preload("res://game/rules/effects.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Objectives = preload("res://game/rules/objectives.gd")
const Turn = preload("res://game/rules/turn.gd")

static func try_command(ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var start: int = ctx.s.log.events.size()
	var result: Dictionary = Objectives.defer_battle_end(ctx, _run_command.bind(ctx, cmd))
	if result.get("ok") == true:
		return {"ok": true, "events": ctx.s.log.events.slice(start)}
	return result

static func preview_command(ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var state := Clone.clone_battle_state(ctx.s)
	return {"result": try_command({"db": ctx.db, "s": state}, cmd), "state": state}

static func _rejected(code: String) -> Dictionary:
	return {"ok": false, "rejection": {"code": code}}

static func _run_command(ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if runtime.outcome != null:
		return _rejected("battle-over")
	var id: String = cmd.actor
	if not ctx.s.units.has(id):
		return _rejected("bad-actor")
	if runtime.active != id or runtime.unitStatus.get(id) != "active":
		return _rejected("not-active")
	var u: Dictionary = ctx.s.units[id]
	if u.controlMode in ["none", "disabled"] and cmd.kind not in ["end", "wait", "eject"]:
		return _rejected("no-commander")
	var status: Variant = null
	match cmd.kind:
		"useAbility":
			status = _use_ability(ctx, cmd, u)
		"throwDebris", "interact":
			var battlefield: Variant = ModuleCache.resolve_module("battlefield")
			status = battlefield.throw_debris(ctx, id, cmd.target) if cmd.kind == "throwDebris" else battlefield.interact(ctx, id, cmd.object)
		"move":
			status = _move(ctx, u, cmd.path)
		"wait":
			status = _wait(ctx, id)
		"end":
			runtime["actionSeq"] = float(runtime.actionSeq) + 1.0
			status = Turn.end_turn(ctx)
		_:
			var handler: Variant = Hooks.command_handler(cmd.kind)
			if handler == null:
				return _rejected("unsupported")
			status = handler.call(ctx, cmd)
			if status == null:
				runtime["actionSeq"] = float(runtime.actionSeq) + 1.0
	if State.failed(status):
		return status
	if status != null:
		return {"ok": false, "rejection": status}
	if runtime.active != null and runtime.unitStatus.get(runtime.active) != "active":
		status = Turn.end_turn(ctx)
		if State.failed(status):
			return status
	if runtime.outcome != null:
		runtime["active"] = null
	return {"ok": true, "events": []}

static func _move(ctx: Dictionary, u: Dictionary, path: Array) -> Variant:
	var movement: Variant = ModuleCache.resolve_module("movement")
	var locomotion: Variant = movement.locomotion_of(ctx, u.id)
	if State.failed(locomotion):
		return locomotion
	if locomotion == null:
		return {"code": "no-locomotion"}
	var previous: Dictionary = u.pos
	for cell: Dictionary in path:
		if not State.in_bounds(ctx.s, cell) or State.distance(previous, cell) != 1:
			return {"code": "bad-path"}
		previous = cell
	ctx.s.rt["actionSeq"] = float(ctx.s.rt.actionSeq) + 1.0
	return movement.move_along(ctx, u.id, path)

static func _wait(ctx: Dictionary, id: String) -> Variant:
	var runtime: Dictionary = ctx.s.rt
	if id in runtime.waitUsed:
		return {"code": "wait-used"}
	runtime["actionSeq"] = float(runtime.actionSeq) + 1.0
	runtime.waitUsed.append(id)
	runtime.waited.append(id)
	var event := State.emit(ctx, "Waited", {"unit": id})
	if State.failed(event):
		return event
	ctx.s["order"] = ctx.s.order.filter(func(other: String) -> bool: return other != id)
	ctx.s.order.append(id)
	runtime["active"] = null
	return Turn.advance(ctx)

static func _use_ability(ctx: Dictionary, cmd: Dictionary, u: Dictionary) -> Variant:
	var target: Dictionary = cmd.get("target", {})
	var rejection: Variant = check_ability(ctx, u.id, cmd.ability, target)
	if rejection != null:
		return rejection
	var a := State.require_def(ctx, "ability", cmd.ability)
	if State.failed(a):
		return a
	var pid: Variant = actor_person(ctx, u.id, a.id)
	if State.failed(pid):
		return pid
	if a.mode == "reaction":
		return {"code": "require-failed"}
	var subject := _subject(u.id, pid)
	var costs: Variant = resolve_costs(ctx, u.id, a.id)
	if State.failed(costs):
		return costs
	var cooldown := State.eval_num(ctx, a.get("cooldown", 0), subject)
	if not Result.is_ok(cooldown):
		return cooldown
	var produces: Variant = evaluate_costs(ctx, a.produces, subject)
	if State.failed(produces):
		return produces
	var runtime: Dictionary = ctx.s.rt
	runtime["actionSeq"] = float(runtime.actionSeq) + 1.0
	var status: Variant = Pools.pay(ctx, u.id, pid, costs, "ability")
	if State.failed(status):
		return status
	u.cooldowns[a.id] = cooldown.value
	var key := "uses:%s:%s" % [u.id, a.id]
	runtime.reactUsed[key] = float(runtime.reactUsed.get(key, 0)) + 1.0
	var event := State.emit(ctx, "AbilityUsed", {"unit": u.id, "ability": a.id, "target": target.get("unit"), "part": target.get("part")})
	if State.failed(event):
		return event
	var defense: Variant = ModuleCache.resolve_module("defense")
	status = defense.prepare_defense(ctx, u.id, a.id)
	if State.failed(status):
		return status
	if a.mode == "sustained" and a.id in u.sustained:
		status = _stop_sustain(ctx, u.id, a.id)
		if State.failed(status):
			return status
	else:
		if a.mode == "sustained":
			u.sustained.append(a.id)
			for lock: Dictionary in a.get("sustain", {}).get("lock", []):
				var owner: Variant = _cost_owner(u.id, pid, lock)
				if owner == null:
					continue
				var amount := State.eval_num(ctx, lock.amount, subject)
				if not Result.is_ok(amount):
					return amount
				status = Contribs.add_contrib(ctx, owner, {"path": "self.pools.%s.max" % lock.pool, "op": "add", "value": -float(amount.value), "source": "sustain:%s:%s" % [u.id, a.id]})
				if State.failed(status):
					return status
		var attack: Variant = ModuleCache.resolve_module("attack")
		status = attack.resolve_ability(ctx, u.id, a.id, target)
		if State.failed(status):
			return status
	for c: Dictionary in produces:
		var owner: Variant = _cost_owner(u.id, pid, c)
		if owner != null:
			status = Pools.change_pool(ctx, owner, c.pool, c.amount, "produces")
			if State.failed(status):
				return status
	return null

static func _cost_owner(id: String, pid: Variant, cost: Dictionary) -> Variant:
	if cost.owner == "mech":
		return {"unit": id}
	if pid != null:
		return {"person": pid}
	return null

static func _stop_sustain(ctx: Dictionary, id: String, aid: String) -> Variant:
	var u := State.unit(ctx, id)
	if State.failed(u):
		return u
	var source := "sustain:%s:%s" % [id, aid]
	u["sustained"] = u.sustained.filter(func(active: String) -> bool: return active != aid)
	var removed: Variant = Contribs.remove_contribs_by_source(ctx, {"unit": id}, source)
	if State.failed(removed):
		return removed
	var seats: Variant = State.seats_of(ctx, id)
	if State.failed(seats):
		return seats
	for seat: Dictionary in seats:
		removed = Contribs.remove_contribs_by_source(ctx, {"person": seat.person}, source)
		if State.failed(removed):
			return removed
	removed = Effects.remove_by_source(ctx, source)
	return removed if State.failed(removed) else null

static func register(hooks: Dictionary) -> void:
	hooks.on_signal.call("poolDepleted", "combat-sustain", 0, _sustain_depleted)

static func _sustain_depleted(ctx: Dictionary, p: Dictionary) -> Variant:
	var id: Variant = p.get("owner")
	if p.get("kind") == "person":
		id = ctx.s.persons.get(str(id), {}).get("seat", {}).get("mech")
	if id == null or not ctx.s.units.has(id):
		return null
	var active: Array = ctx.s.units[id].sustained.duplicate()
	active.sort()
	for aid: String in active:
		var ability := State.require_def(ctx, "ability", aid)
		if State.failed(ability):
			return ability
		var sustain: Dictionary = ability.get("sustain", {})
		if sustain.get("removeOnZero", false) and sustain.drain.any(func(cost: Dictionary) -> bool: return cost.pool == p.get("pool")):
			var stopped: Variant = _stop_sustain(ctx, id, aid)
			if State.failed(stopped):
				return stopped
	return null
