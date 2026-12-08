extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const Ability = preload("res://game/rules/ability.gd")
const State = preload("res://game/rules/state.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Pools = preload("res://game/rules/pools.gd")
const Movement = preload("res://game/rules/movement.gd")
const Result = preload("res://game/core/result.gd")

static func reactions(ctx: Dictionary, mover: String, from: Dictionary, to: Dictionary) -> Variant:
	for enemy: String in State.sorted_keys(ctx.s.units):
		if ctx.s.rt.unitStatus.get(enemy) != "active":
			continue
		var hostile: Variant = State.hostile(ctx, enemy, mover)
		if State.failed(hostile):
			return hostile
		var pos: Dictionary = ctx.s.units[enemy].pos
		if not hostile or enemy == mover or State.distance(pos, from) != 1 or State.distance(pos, to) <= 1:
			continue
		var candidates: Variant = _candidates(ctx, enemy)
		if State.failed(candidates):
			return candidates
		for item: Dictionary in candidates:
			var fired: Variant = _react(ctx, enemy, mover, from, item.ability)
			if State.failed(fired):
				return fired
			if fired:
				break
		var movable: Variant = Movement.can_move(ctx, mover)
		if State.failed(movable):
			return movable
		if not movable:
			break
	return null

static func _candidates(ctx: Dictionary, enemy: String) -> Variant:
	var ids: Variant = Ability.abilities_of(ctx, enemy)
	if State.failed(ids):
		return ids
	var candidates := []
	for id: String in ids:
		var ability := State.require_def(ctx, "ability", id)
		if State.failed(ability):
			return ability
		if ability.mode != "reaction" or ability.get("trigger", {}).get("event") != "enemyLeavesAdjacent" or "melee" not in ability.tags:
			continue
		candidates.append({"ability": ability, "ap": 0})
	# The source computes AP in its comparator, which is never invoked for one candidate.
	if candidates.size() > 1:
		for item: Dictionary in candidates:
			var costs: Variant = Ability.resolve_costs(ctx, enemy, item.ability.id)
			if State.failed(costs):
				return costs
			for cost: Dictionary in costs:
				if cost.pool == "ap":
					item["ap"] = float(item.ap) + float(cost.amount)
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.ap < b.ap or (a.ap == b.ap and State.key_precedes(a.ability.id, b.ability.id)))
	return candidates

static func _react(ctx: Dictionary, enemy: String, mover: String, from: Dictionary, ability: Dictionary) -> Variant:
	var pid: Variant = Ability.actor_person(ctx, enemy, ability.id)
	if State.failed(pid):
		return pid
	var subject := Ability._subject(enemy, pid)
	var target := {"unit": mover}
	var key := "reaction:%s:%s:%s" % [enemy, ability.id, ability.trigger.oncePer]
	var runtime: Dictionary = ctx.s.rt
	var stamp: Variant = runtime.actionSeq if ability.trigger.oncePer == "action" else ctx.s.round
	if runtime.reactUsed.get(key) == stamp:
		return false
	if ability.trigger.has("cond"):
		var condition := State.eval_cond(ctx, ability.trigger.cond, subject, target)
		if not Result.is_ok(condition):
			return condition
		if not condition.value:
			return false
	var probe := {"db": ctx.db, "s": Clone.clone_battle_state(ctx.s)}
	probe.s.units[mover]["pos"] = from.duplicate()
	var checked: Variant = Ability.check_ability(probe, enemy, ability.id, target)
	if State.failed(checked):
		return checked
	if checked != null and checked.code != "cannot-pay":
		return false
	var costs: Variant = Ability.resolve_costs(ctx, enemy, ability.id)
	if State.failed(costs):
		return costs
	costs = costs.filter(func(c: Dictionary) -> bool: return c.pool != "ap")
	var payable: Variant = Pools.can_pay(ctx, enemy, pid, costs)
	if State.failed(payable):
		return payable
	if not payable:
		return false
	runtime.reactUsed[key] = stamp
	var paid: Variant = Pools.pay(ctx, enemy, pid, costs, "reaction")
	if State.failed(paid):
		return paid
	if ability.has("cooldown"):
		var cooldown := State.eval_num(ctx, ability.cooldown, subject, target)
		if not Result.is_ok(cooldown):
			return cooldown
		ctx.s.units[enemy].cooldowns[ability.id] = cooldown.value
	var used := "uses:%s:%s" % [enemy, ability.id]
	runtime.reactUsed[used] = float(runtime.reactUsed.get(used, 0)) + 1.0
	var event := State.emit(ctx, "AbilityUsed", {"unit": enemy, "ability": ability.id, "target": mover, "part": null})
	if State.failed(event):
		return event
	var attack: Variant = ModuleCache.resolve_module("attack")
	var resolved: Variant = attack.resolve_ability(ctx, enemy, ability.id, target)
	return resolved if State.failed(resolved) else true
