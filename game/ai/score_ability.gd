extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Values = preload("res://game/ai/score_math.gd")
const Preview = preload("res://game/ai/score_preview.gd")
const Effects = preload("res://game/ai/score_effects.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Support = preload("res://game/ai/support.gd")
const Danger = preload("res://game/ai/danger.gd")

static func score_ability(ctx: Dictionary, agent: Dictionary, c: Dictionary, calc: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var cmd: Dictionary = c.cmd
	var state := view
	var steps := 0
	if c.has("move"):
		var path: Variant = q.path_to(view, agent.unit, c.move)
		if Query.failed(path):
			return path
		if path == null:
			return -INF
		var move: Variant = q.preview_command(view, {"kind": "move", "actor": agent.unit, "path": path})
		if Query.failed(move):
			return move
		if Query.failed(move.result):
			return move.result
		if not move.result.ok:
			return -INF
		state = move.state
		steps = path.size()
	var def: Variant = q.ability_def(cmd.ability)
	if Query.failed(def):
		return def
	var target: Variant = cmd.get("target", {}).get("unit", agent.unit if def.target.kind == "self" else null)
	var support: Variant = null
	if Support.is_support(def):
		support = Support.support_kind(ctx, def, agent.unit)
		if Query.failed(support):
			return support
		if Support.support_used(agent, view.round, cmd.ability):
			return -INF
	var inspection := {"support": 0.0, "offensive": false, "area": [], "effects": {}, "hits": {}}
	var details := {"ctx": ctx, "actor": agent.unit, "def": def, "cmd": cmd, "support": support, "p": calc.params,
		"state": state, "target": target, "destination": calc.destination, "inspection": inspection}
	var outcome := Preview.preview_outcome(q, state, cmd, null, Values.DEFAULTS.tries, _inspect.bind(details))
	if Query.failed(outcome):
		return outcome
	details["outcome"] = outcome
	var weights := Values.tactic_weights(q, state, agent.unit, cmd.ability)
	if Query.failed(weights):
		return weights
	var hit: Variant = q.hit_chance(state, agent.unit, cmd.ability, target, cmd.get("target", {}).get("part")) if target != null else 100
	if Query.failed(hit):
		return hit
	var score := 0.0
	var old_support := 0.0
	for tactic: String in Query.keys(weights):
		var value: Variant = _tactic_value(details, tactic)
		if Query.failed(value):
			return value
		var term: float = float(weights[tactic]) * calc.needs.get(tactic, 0) * value * (float(hit) / 100.0)
		if support != null and support.measured and tactic in ["heal", "buff", "protect"]:
			old_support += term
		else:
			score += term
	if support != null and support.measured:
		var useful: Variant = _support_value(details, weights, old_support)
		if Query.failed(useful):
			return useful
		if useful <= 0 and not ["attack", "attackArea", "disable", "debuff", "scout"].any(func(t: String) -> bool: return weights.get(t, 0) > 0):
			return -INF
		score += useful
	return score - calc.params.moveCost * steps - calc.danger + calc.objectiveMove


static func _inspect(preview: Dictionary, before: Dictionary, d: Dictionary) -> Variant:
	var ctx: Dictionary = d.ctx
	var after: Dictionary = preview.state
	var inspection: Dictionary = d.inspection
	if d.support != null and d.support.measured:
		var value: Variant = Support.support_delta(ctx, d.actor, d.def, before, after)
		if Query.failed(value):
			return value
		inspection["support"] += value
		if d.support.offensive and not inspection.offensive:
			var changed: Variant = Effects.offensive_changed(ctx.q, before, after, before.units.keys())
			if Query.failed(changed):
				return changed
			inspection["offensive"] = changed
	var affected: Array = []
	for event: Dictionary in preview.result.events:
		var target: Variant = event.payload.get("target")
		if event.type not in ["Hit", "Miss"] or event.payload.get("unit") != d.actor or event.payload.get("ability") != d.cmd.ability or not target is String:
			continue
		if target not in inspection.area:
			inspection.area.append(target)
		if target not in affected:
			affected.append(target)
		if event.type == "Hit":
			inspection.hits[target] = inspection.hits.get(target, 0) + 1
	if not d.def.effects.is_empty() and (d.def.ai.tactics.has("debuff") or d.def.ai.tactics.has("disable")):
		var values := Effects.debuff_values(ctx.q, before, after, d.actor, d.def, d.p, affected)
		if Query.failed(values):
			return values
		for id: String in values:
			inspection.effects[id] = float(inspection.effects.get(id, 0)) + values[id]
	return null


static func _support_value(d: Dictionary, weights: Dictionary, old_support: float) -> Variant:
	var sp := Support.SUPPORT_DEFAULTS.merged(d.ctx.params, true)
	var benefit: float = d.inspection.support / maxf(1, d.outcome.runs)
	var multiplier := maxf(
		maxf(weights.get("buff", 0) * d.p.buff * sp.supportBuffScale, weights.get("protect", 0) * d.p.protect),
		maxf(weights.get("heal", 0) * d.p.heal, weights.get("escape", 0) * sp.supportEscape))
	var cost: Variant = Support.support_cost(d.ctx, d.actor, d.def, d.state)
	if Query.failed(cost):
		return cost
	var measured: float = multiplier * benefit - cost
	return maxf(measured, old_support) if d.support.offensive and d.inspection.offensive else measured


static func _tactic_value(d: Dictionary, tactic: String) -> Variant:
	var ctx: Dictionary = d.ctx
	var q: Variant = ctx.q
	var state: Dictionary = d.state
	var target: Variant = d.target
	if tactic in ["attack", "disable", "debuff", "capture"]:
		return _target_tactic(d, tactic)
	if tactic == "attackArea":
		var ids: Dictionary = d.outcome.damage.duplicate()
		for id: String in d.outcome.killed:
			ids[id] = true
		var total := 0.0
		for id: String in Query.keys(ids):
			var value: Variant = _damage_value(d, id)
			if Query.failed(value):
				return value
			var hostile: Variant = q.hostile(state, d.actor, id)
			if Query.failed(hostile):
				return hostile
			total += value * (1.0 if hostile else -d.p.friendlyFirePenalty)
		return total
	if tactic in ["heal", "buff", "protect"]:
		var area: bool = d.def.target.kind in ["ball", "line", "cone"]
		var ids: Array = d.inspection.area if area else ([] if target == null else [target])
		var total := 0.0
		for id: String in ids:
			if not state.units.has(id):
				continue
			var hostile: Variant = q.hostile(state, d.actor, id)
			if Query.failed(hostile):
				return hostile
			if area or not hostile:
				var hp: Variant = Values.hp_fraction(q, state, id)
				if Query.failed(hp):
					return hp
				total += (1.5 - hp) * (-d.p.enemyBuffPenalty if hostile else 1.0)
		return total
	if tactic == "scout":
		return 1 + ctx.know.lastSeen.keys().filter(func(id: String) -> bool: return id not in ctx.know.visible).size()
	if tactic == "escape":
		return maxf(0, Danger.danger_at(ctx.danger, ctx.view.units[d.actor].pos) - Danger.danger_at(ctx.danger, d.destination))
	return 0.0


static func _target_tactic(d: Dictionary, tactic: String) -> Variant:
	var q: Variant = d.ctx.q
	var state: Dictionary = d.state
	var target: Variant = d.target
	var value: Variant = _damage_value(d, target) if target != null else 0.0
	if Query.failed(value):
		return value
	var focus: Variant = d.ctx.assignment.get("target") if d.ctx.assignment != null else null
	var objective := {"slot": d.ctx.slot, "params": d.ctx.params}
	if tactic == "capture" and target != null and state.units.has(target):
		var proximity: Variant = Values.capture_proximity(q, state, target)
		if Query.failed(proximity):
			return proximity
		var target_value: Variant = Values.target_value(q, state, target, focus, objective)
		if Query.failed(target_value):
			return target_value
		value += d.p.captureValue * proximity * target_value
	if tactic in ["debuff", "disable"]:
		for id: String in ([target] if target != null else d.inspection.area):
			if not state.units.has(id):
				continue
			var target_value: Variant = Values.target_value(q, state, id, focus, objective)
			if Query.failed(target_value):
				return target_value
			var effect: float = float(d.inspection.effects.get(id, 0)) / maxf(1, d.inspection.hits.get(id, 0)) * target_value
			var damage: Variant = _damage_value(d, id) if target == null else 0.0
			if Query.failed(damage):
				return damage
			var hit: Variant = q.hit_chance(state, d.actor, d.cmd.ability, id) if target == null else 100
			if Query.failed(hit):
				return hit
			var hostile: Variant = q.hostile(state, d.actor, id)
			if Query.failed(hostile):
				return hostile
			value += (effect + damage) * (float(hit) / 100.0) * (1.0 if hostile else -d.p.friendlyFirePenalty)
	var aimed_part: Variant = d.cmd.get("target", {}).get("part")
	if tactic == "disable" and target != null and aimed_part != null:
		var defs: Variant = q.part_defs(state, target)
		if Query.failed(defs):
			return defs
		var preference: Array = d.def.ai.get("targetPref", {}).get("parts", [])
		for part: Dictionary in defs:
			if part.id == aimed_part and part.functions.any(func(f: String) -> bool: return f in preference):
				value *= 1.5
				break
	return value


static func _damage_value(d: Dictionary, id: String) -> Variant:
	var ctx: Dictionary = d.ctx
	var q: Variant = ctx.q
	var state: Dictionary = d.state
	if not state.units.has(id):
		return 0.0
	var info: Dictionary = ctx.get("objectiveInfo", {})
	if info.is_empty():
		info = Objectives.objective_info(q, ctx.view, ctx.slot)
		if Query.failed(info):
			return info
	var factor := Objectives.objective_target_factor(info, id, ctx.params)
	var focus: Variant = ctx.assignment.get("target") if ctx.assignment != null else null
	var value: Variant = Values.value_with_focus(q, state, id, focus, d.p.focusBonus, factor)
	if Query.failed(value):
		return value
	var damage: float = d.outcome.damage.get(id, 0)
	var part: Variant = d.cmd.get("target", {}).get("part")
	var aimed := false
	if id == d.target and part != null:
		var hostile: Variant = q.hostile(state, d.actor, id)
		if Query.failed(hostile):
			return hostile
		if hostile:
			var cores: Variant = Values.lethal_parts(q, state, id)
			if Query.failed(cores):
				return cores
			aimed = cores.any(func(core: Dictionary) -> bool: return core.id == part)
	var hp: Variant = Values.part_hp(state.units[id].parts[part]) if aimed else Values.remaining_hp(q, state, id)
	if Query.failed(hp):
		return hp
	var ratio: float = damage / maxf(1, hp) * (d.p.partAimProgress if aimed else 1.0)
	var gap: Variant = Values.range_gap(ctx, d.actor, d.destination)
	if Query.failed(gap):
		return gap
	var preference: float = 1.0 if gap == null else 1.0 / (1.0 + ctx.params.rangeWeight * gap)
	var death: float = 0.0
	if id in d.outcome.killed:
		death = value * (-ctx.params.get("objSpare", Objectives.OBJECTIVE_DEFAULTS.objSpare) if id in info.spare else 1.0)
	return preference * (value * minf(2, maxf(ratio, damage / maxf(1, d.p.objHpScale)) if factor > 1 else ratio) + death)
