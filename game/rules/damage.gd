extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Aim = preload("res://game/rules/aim.gd")
const Ability = preload("res://game/rules/ability.gd")
const Resistance = preload("res://game/rules/resistance.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")

static func subject(ctx: Dictionary, id: String, ability_id: Variant = null) -> Variant:
	var pid: Variant = State.commander_of(ctx, id) if ability_id == null else Ability.actor_person(ctx, id, ability_id)
	return pid if State.failed(pid) else Ability._subject(id, pid)

static func hit_chance(ctx: Dictionary, actor: String, ability_id: String, target: String, part: Variant = null) -> Variant:
	var info: Variant = Aim.aim_info(ctx, actor, ability_id, target, part)
	return info if State.failed(info) else info.chance

static func pick_part(ctx: Dictionary, target: String, aimed: Variant = null) -> Variant:
	var defs: Variant = State.part_defs(ctx, target)
	if State.failed(defs):
		return defs
	var u: Dictionary = ctx.s.units[target]
	if aimed != null:
		if not u.parts.has(aimed) or u.parts[aimed].broken:
			return Result.failure("無法瞄準部位：" + aimed)
		return aimed
	var live: Array = defs.filter(func(p: Dictionary) -> bool: return not u.parts[p.id].broken)
	if live.is_empty():
		for def: Dictionary in defs:
			if "core" in def.functions:
				return def.id
		if defs.is_empty():
			return Result.failure("缺少可瞄準部位：" + target)
		return defs[0].id
	if live.all(func(p: Dictionary) -> bool: return p.exposure <= 0):
		return live[0].id
	var picked := Rng.pick_weighted(ctx.s.rng, live, func(p: Dictionary) -> float: return maxf(0.0, p.exposure))
	return picked.value.id if Result.is_ok(picked) else picked

static func damage_factor(ctx: Dictionary, actor: Variant, ability_id: Variant, target: String) -> Variant:
	var factor := 1.0
	if actor != null and ability_id != null:
		var source: Variant = subject(ctx, actor, ability_id)
		if State.failed(source):
			return source
		var bonus: Variant = Resistance.damage_bonus(ctx, actor, ability_id, source.get("person"))
		if State.failed(bonus):
			return bonus
		factor *= float(bonus)
	var source_tags: Array = []
	if actor != null:
		var tags: Variant = State.unit_tags(ctx, actor)
		if State.failed(tags):
			return tags
		source_tags.append_array(tags)
	if ability_id != null:
		var def := State.require_def(ctx, "ability", ability_id)
		if State.failed(def):
			return def
		source_tags.append_array(def.tags)
	var target_tags: Variant = State.unit_tags(ctx, target)
	if State.failed(target_tags):
		return target_tags
	for row: Dictionary in ctx.db.rules.damageModifiers:
		if row.sourceTag in source_tags and row.targetTag in target_tags:
			factor *= float(row.factor)
	var resistance: Variant = Resistance.resistance(ctx, actor, ability_id, target)
	if State.failed(resistance):
		return resistance
	return factor * (float(resistance.factor) if resistance != null else 1.0)

static func modified_amount(ctx: Dictionary, actor: Variant, ability_id: Variant, packet: Dictionary, target: String) -> Variant:
	var source: Variant = {"unit": target} if actor == null else subject(ctx, actor, ability_id)
	if State.failed(source):
		return source
	var target_subject := {"unit": target}
	var base := State.eval_num(ctx, packet.amount, source, target_subject)
	if not Result.is_ok(base):
		return base
	var factor: Variant = damage_factor(ctx, actor, ability_id, target)
	if State.failed(factor):
		return factor
	var amount := float(base.value) * float(factor)
	if packet.has("crit"):
		var critical := State.eval_num(ctx, packet.crit, source, target_subject)
		if not Result.is_ok(critical):
			return critical
		if Rng.chance(ctx.s.rng, critical.value):
			var critical_factor: Variant = State.constant(ctx, "critFactor")
			if State.failed(critical_factor):
				return critical_factor
			amount *= float(critical_factor)
	return maxf(0.0, amount)

static func kill_unit(ctx: Dictionary, id: String, killer: Variant) -> Variant:
	var active: Variant = State.is_active(ctx, id)
	if State.failed(active):
		return active
	if not active:
		return null
	ctx.s.rt.unitStatus[id] = "dead"
	var battlefield: Variant = ModuleCache.resolve_module("battlefield")
	var remains: Variant = battlefield.leave_remains(ctx, id)
	if State.failed(remains):
		return remains
	var payload := {"unit": id, "killer": killer}
	var event := State.emit(ctx, "UnitDied", payload)
	if State.failed(event):
		return event
	var notified: Variant = Hooks.dispatch_signal(ctx, "unitDied", payload)
	if State.failed(notified):
		return notified
	return Hooks.dispatch_signal(ctx, "unitRemoved", {"unit": id, "status": "dead"})
