extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Score = preload("res://game/ai/score.gd")
const Effects = preload("res://game/ai/score_effects.gd")
const Support = preload("res://game/ai/support.gd")
const Search = preload("res://game/ai/search.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Tactical = preload("res://game/ai/policies/tactical.gd")

const DEFAULTS := {"berserkAttack": 10, "berserkDistance": 1, "friendlyFirePenalty": 0,
	"berserkSupportBonusCap": 1, "berserkDefenseThreshold": 1, "berserkDefenseCap": 1.2}

static func policy() -> Dictionary:
	return {"id": "berserk", "band": 1, "propose": propose, "score": score}


static func _self_support(ctx: Dictionary, agent: Dictionary, candidate: Dictionary) -> Dictionary:
	var values := {"defense": 0.0, "offense": 0.0, "attack": 0.0}
	if candidate.has("move") or candidate.cmd.kind != "useAbility":
		return values
	var cmd: Dictionary = candidate.cmd
	var def: Variant = ctx.q.ability_def(cmd.ability)
	if Query.failed(def):
		return def
	if def.target.kind != "self" or not Support.is_support(def) or Support.support_used(agent, ctx.view.round, def.id):
		return values
	var outcome := Score.preview_outcome(ctx.q, ctx.view, cmd, null, 3, _inspect.bind(ctx, agent, def, values))
	if Query.failed(outcome):
		return outcome
	values["defense"] /= maxf(1, outcome.runs)
	values["offense"] /= maxf(1, outcome.runs)
	return values


static func _inspect(preview: Dictionary, before: Dictionary, ctx: Dictionary, agent: Dictionary, def: Dictionary, values: Dictionary) -> Variant:
	var after: Dictionary = preview.state
	var cost: Variant = Support.support_cost(ctx, agent.unit, def, before)
	if Query.failed(cost):
		return cost
	var delta: Variant = Support.support_delta(ctx, agent.unit, def, before, after)
	if Query.failed(delta):
		return delta
	values["defense"] += maxf(0, delta - cost)
	var changed: Variant = Effects.offensive_changed(ctx.q, before, after, [agent.unit])
	if Query.failed(changed):
		return changed
	if not changed:
		return null
	var attack: Variant = _next_attack(ctx, agent, after)
	if Query.failed(attack):
		return attack
	if attack > 0:
		var weights := Score.tactic_weights(ctx.q, before, agent.unit, def.id)
		if Query.failed(weights):
			return weights
		var hp: Variant = Score.hp_fraction(ctx.q, before, agent.unit)
		if Query.failed(hp):
			return hp
		values["offense"] += maxf(0, weights.get("buff", 0) * ctx.params.get("buff", 0.5) * (1.5 - hp) - cost)
		values["attack"] = maxf(values.attack, attack)
	return null


static func _next_attack(ctx: Dictionary, agent: Dictionary, after: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var p := DEFAULTS.merged(ctx.params, true)
	var actor: String = agent.unit
	var abilities: Variant = q.abilities_of(after, actor)
	if Query.failed(abilities):
		return abilities
	var attack := 0.0
	for ability: String in abilities:
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		var weights := Score.tactic_weights(q, after, actor, ability)
		if Query.failed(weights):
			return weights
		if def.target.kind == "self" or (weights.get("attack", 0) <= 0 and weights.get("attackArea", 0) <= 0):
			continue
		for id: String in Query.keys(after.units):
			if id == actor:
				continue
			var active: Variant = q.is_active(after, id)
			if Query.failed(active):
				return active
			if not active:
				continue
			var hostile_only: Variant = Search.pursuit_hostile_only(ctx, agent, "berserk")
			if Query.failed(hostile_only):
				return hostile_only
			if hostile_only:
				var hostile: Variant = q.hostile(after, actor, id)
				if Query.failed(hostile):
					return hostile
				if not hostile:
					continue
			var target := {"unit": id} if def.target.kind in ["unit", "part"] else {"cell": after.units[id].pos}
			var checked: Variant = q.check_ability(after, actor, ability, target)
			if Query.failed(checked):
				return checked
			if checked == null:
				attack = maxf(attack, p.berserkAttack + p.berserkDistance / (1.0 + q.distance(after.units[actor].pos, after.units[id].pos)))
	return attack


static func _nearest(ctx: Dictionary, agent: Dictionary, cell: Dictionary) -> Variant:
	var hostile: Variant = Search.pursuit_hostile_only(ctx, agent, "berserk")
	if Query.failed(hostile):
		return hostile
	var cells: Variant = Knowledge.search_cells(ctx, agent, hostile)
	if Query.failed(cells):
		return cells
	return Objectives.distance_to(ctx.q, cell, cells)


static func propose(ctx: Dictionary, agent: Dictionary) -> Variant:
	if not ctx.view.units.has(agent.unit):
		return []
	var attack_ctx := ctx.merged({"params": ctx.params.merged({"friendlyFirePenalty": DEFAULTS.friendlyFirePenalty}, true)}, true)
	var hostile: Variant = Search.pursuit_hostile_only(ctx, agent, "berserk")
	if Query.failed(hostile):
		return hostile
	var candidates: Variant = Tactical.propose_tactical(attack_ctx, agent, {"hostileOnly": hostile})
	if Query.failed(candidates):
		return candidates
	var filtered: Array = []
	for candidate: Dictionary in candidates:
		if candidate.cmd.kind == "useAbility":
			if candidate.cmd.get("target", {}).get("unit") == agent.unit:
				var benefit := _self_support(ctx, agent, candidate)
				if Query.failed(benefit):
					return benefit
				if benefit.defense > 0 or benefit.offense > 0:
					filtered.append(candidate)
			else:
				var weights := Score.tactic_weights(ctx.q, ctx.view, agent.unit, candidate.cmd.ability)
				if Query.failed(weights):
					return weights
				if weights.get("attack", 0) > 0 or weights.get("attackArea", 0) > 0:
					filtered.append(candidate)
		elif candidate.cmd.kind == "move" and not candidate.cmd.path.is_empty():
			var target: Variant = _nearest(ctx, agent, candidate.cmd.path.back())
			if Query.failed(target):
				return target
			var own: Variant = _nearest(ctx, agent, ctx.view.units[agent.unit].pos)
			if Query.failed(own):
				return own
			if target < own:
				filtered.append(candidate)
	return filtered


static func score(ctx: Dictionary, agent: Dictionary, candidate: Dictionary) -> Variant:
	var p := DEFAULTS.merged(ctx.params, true)
	var pos: Dictionary = ctx.view.units[agent.unit].pos
	var cmd: Dictionary = candidate.cmd
	if cmd.kind == "useAbility":
		var def: Variant = ctx.q.ability_def(cmd.ability)
		if Query.failed(def):
			return def
		if def.target.kind == "self":
			var benefit := _self_support(ctx, agent, candidate)
			if Query.failed(benefit):
				return benefit
			if benefit.offense > 0:
				return maxf(benefit.attack, p.berserkAttack) + minf(benefit.offense, p.berserkSupportBonusCap)
			if benefit.defense > 0:
				return p.berserkAttack * minf(p.berserkDefenseCap, benefit.defense / p.berserkDefenseThreshold)
			return -INF
		var aim: Dictionary = cmd.get("target", {})
		var target: Variant = Query.unit(ctx.view, aim.unit).get("pos") if aim.has("unit") else aim.get("cell")
		var distance: float = ctx.q.distance(candidate.get("move", pos), target) if target != null else 0.0
		return p.berserkAttack + p.berserkDistance / (1.0 + distance)
	if cmd.kind == "move":
		var nearest: Variant = _nearest(ctx, agent, cmd.path.back() if not cmd.path.is_empty() else pos)
		if Query.failed(nearest):
			return nearest
		return p.berserkDistance / (1.0 + nearest)
	return 0.0
