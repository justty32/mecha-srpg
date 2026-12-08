extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Danger = preload("res://game/ai/danger.gd")
const Score = preload("res://game/ai/score_math.gd")

const SUPPORT_DEFAULTS := {
	"supportDangerScale": 3, "supportDefense": 6, "supportEvasionUnit": 20, "supportWoundBoost": 1,
	"supportHeal": 6, "supportHeatStart": 0.6, "supportHeatUrgent": 1, "supportRelief": 12,
	"supportBandBonus": 0.5, "supportAssignmentBonus": 0.25, "supportBuffScale": 2,
	"supportEscape": 1, "supportApCost": 0.08, "supportPoolCost": 0.1,
}

static func is_support(def: Dictionary) -> bool:
	for key: String in ["buff", "protect", "heal", "escape"]:
		if def.ai.tactics.has(key):
			return true
	return false


static func _visit(q: Variant, id: String, seen: Dictionary, result: Array) -> Variant:
	if seen.has(id):
		return null
	seen[id] = true
	var effect: Variant = q.effect_def(id)
	if Query.failed(effect):
		return effect
	result.append(effect)
	for hook: Dictionary in effect.hooks.get("onApply", []):
		if hook["do"] == "apply":
			for ref: Variant in hook.effects:
				var error: Variant = _visit(q, ref if ref is String else ref.effect, seen, result)
				if Query.failed(error):
					return error
	return null


static func support_effects(ctx: Dictionary, def: Dictionary) -> Variant:
	var seen: Dictionary = {}
	var result: Array = []
	for group: Dictionary in def.effects:
		if group.on == "miss":
			continue
		for ref: Variant in group.apply:
			var error: Variant = _visit(ctx.q, ref if ref is String else ref.effect, seen, result)
			if Query.failed(error):
				return error
	return result


static func support_kind(ctx: Dictionary, def: Dictionary, actor: String) -> Dictionary:
	var effects: Variant = support_effects(ctx, def)
	if Query.failed(effects):
		return effects
	var pools: Dictionary = {}
	var relief: Dictionary = {}
	var evasion := false
	var offensive := false
	for entry: Dictionary in def.produces:
		if entry.owner == "mech":
			pools[entry.pool] = true
	for effect: Dictionary in effects:
		for hook: Dictionary in effect.hooks.get("onApply", []):
			if hook["do"] == "pool" and hook.owner == "mech":
				pools[hook.pool] = true
				var delta: Variant = ctx.q.eval_num(ctx.view, hook.delta, actor)
				if Query.failed(delta):
					return delta
				if delta < 0:
					relief[hook.pool] = true
		for contrib: Dictionary in effect.contribs:
			evasion = evasion or contrib.path.ends_with(".evasion")
			offensive = offensive or contrib.path.ends_with(".accuracy") or contrib.path.ends_with(".initiative")
	return {"measured": def.ai.tactics.has("heal") or not pools.is_empty() or evasion, "offensive": offensive, "relief": relief.keys(), "pools": pools.keys()}


static func support_delta(ctx: Dictionary, actor: String, def: Dictionary, before: Dictionary, after: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var p := SUPPORT_DEFAULTS.merged(ctx.params, true)
	var kind := support_kind(ctx, def, actor)
	if Query.failed(kind):
		return kind
	var total := 0.0
	for id: String in Query.keys(before.units):
		if not after.units.has(id):
			continue
		var hostile: Variant = false if id == actor else q.hostile(before, actor, id)
		if Query.failed(hostile):
			return hostile
		var value: Variant = _unit_delta(ctx, actor, id, def, before, after, kind, p)
		if Query.failed(value):
			return value
		var protect: Variant = ctx.assignment.get("protect") if ctx.assignment != null else null
		var multiplier: float = -ctx.params.get("enemyBuffPenalty", 1) if hostile else (1.0 + p.supportAssignmentBonus if id == protect else 1.0)
		total += value * multiplier
	return total


static func _unit_delta(ctx: Dictionary, actor: String, id: String, def: Dictionary, before: Dictionary, after: Dictionary, kind: Dictionary, p: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var old: Dictionary = before.units[id]
	var unit: Dictionary = after.units[id]
	var max_hp: Variant = Score.max_hp(q, before, id)
	if Query.failed(max_hp):
		return max_hp
	var hp := 0.0
	var healed := 0.0
	for part: String in old.parts:
		for i: int in old.parts[part].layers.size():
			var layer: Dictionary = old.parts[part].layers[i]
			hp += layer.hp
			var defs: Variant = q.layer_defs(before, id, part)
			if Query.failed(defs):
				return defs
			var now: Array = unit.parts.get(part, {}).get("layers", [])
			var max_value: float = defs[i].hp if i < defs.size() else layer.hp
			var cur: float = now[i].hp if i < now.size() else layer.hp
			healed += maxf(0, minf(max_value, cur) - layer.hp)
	var danger := Danger.danger_at(ctx.danger, unit.pos)
	var d: float = danger / (danger + p.supportDangerScale)
	var value: float = p.supportHeal * healed / max_hp * (1.0 + d) if max_hp > 0 else 0.0
	var allow_defense: bool = kind.relief.is_empty()
	var decls: Variant = q.pool_decls(before, id)
	if Query.failed(decls):
		return decls
	for decl: Dictionary in decls:
		if decl.id not in kind.pools or not old.pools.has(decl.id) or not unit.pools.has(decl.id):
			continue
		var a: Dictionary = old.pools[decl.id]
		var b: Dictionary = unit.pools[decl.id]
		if not is_finite(a.max) or a.max <= 0:
			continue
		var paid: Variant = _paid(q, before, actor, def, decl.id) if actor == id else 0.0
		if Query.failed(paid):
			return paid
		var inverted: bool = decl.get("inverted", false)
		var delta := maxf(0, a.cur - b.cur - paid) if inverted else maxf(0, b.cur - a.cur)
		var need := clampf((float(a.cur) / a.max - p.supportHeatStart) / (p.supportHeatUrgent - p.supportHeatStart), 0, 1) if inverted else 1.0
		allow_defense = allow_defense or (inverted and delta > 0 and need > 0)
		value += p.supportRelief * delta / a.max * need * (1.0 + p.supportBandBonus * maxf(0, a.band - b.band))
	if allow_defense:
		var newer: Variant = q.role_attr(after, id, "evasion")
		if Query.failed(newer):
			return newer
		var older: Variant = q.role_attr(before, id, "evasion")
		if Query.failed(older):
			return older
		var evasion := maxf(0, newer - older)
		value += p.supportDefense * d * clampf(evasion / p.supportEvasionUnit, 0, 1) * (1.0 + p.supportWoundBoost * (1.0 - (clampf(hp / max_hp, 0, 1) if max_hp > 0 else 1.0)))
	return value


static func _paid(q: Variant, before: Dictionary, actor: String, def: Dictionary, pool: String) -> Variant:
	var total := 0.0
	for cost: Dictionary in def.costs:
		if cost.owner == "mech" and cost.pool == pool:
			var amount: Variant = q.eval_num(before, cost.amount, actor)
			if Query.failed(amount):
				return amount
			total += amount
	return total


static func support_cost(ctx: Dictionary, actor: String, def: Dictionary, before: Dictionary) -> Variant:
	var p := SUPPORT_DEFAULTS.merged(ctx.params, true)
	var total := 0.0
	for cost: Dictionary in def.costs:
		var amount: Variant = ctx.q.eval_num(before, cost.amount, actor)
		if Query.failed(amount):
			return amount
		var person: Variant = ctx.q.commander_of(before, actor) if cost.owner == "person" else null
		if Query.failed(person):
			return person
		var owner: Dictionary = Query.person(before, person) if person != null else Query.unit(before, actor)
		var pool: Variant = owner.get("pools", {}).get(cost.pool)
		if cost.pool == "ap":
			total += p.supportApCost * amount
		elif pool != null and is_finite(pool.max) and pool.max > 0:
			total += p.supportPoolCost * amount / pool.max
	return total


static func support_used(agent: Dictionary, round: int, ability: String) -> bool:
	var used: Dictionary = agent.memory.get("supportUsed", {})
	return used.get("round") == round and ability in used.abilities


static func remember_support(agent: Dictionary, round: int, ability: String) -> void:
	var used: Dictionary = agent.memory.get("supportUsed", {})
	var abilities: Array = used.abilities.duplicate() if used.get("round") == round else []
	if ability not in abilities:
		abilities.append(ability)
	agent.memory["supportUsed"] = {"round": round, "abilities": abilities}
