extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Danger = preload("res://game/ai/danger.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Retreat = preload("res://game/ai/retreat.gd")
const Definitions = preload("res://game/core/definitions.gd")
const DEFAULTS := {
	"survive": 1, "heal": 1, "buff": 0.5, "attack": 1, "disable": 0.5, "debuff": 0.5, "capture": 0, "protect": 1, "scout": 0.3,
	"retreat": 1, "focusBonus": 1.5, "friendlyFirePenalty": 1, "enemyBuffPenalty": 1, "reposition": 0.3, "waitScore": 0, "endScore": 0.01,
	"ejectBelow": 0.15, "moveCost": 0.01, "dangerK": 0.01, "band": 0.8,
	"tries": 3, "scriptedPreviewSeed": 1026, "previewSeed": 1000, "previewStream": 7, "forceFloor": 1e-6,
	"retreatForceRatio": 0.5, "retreatMinRound": 3, "retreatDamage": 0.35,
	"objCapture": 2, "captureValue": 1, "debuffControl": 0.5, "debuffAttr": 0.02, "debuffMark": 0.25,
	"objHpScale": 200, "partAimProgress": 1,
}

static func tactic_weights(q: Variant, s: Dictionary, actor: String, ability: String) -> Dictionary:
	var def: Variant = q.ability_def(ability)
	if Query.failed(def):
		return def
	var weights: Dictionary = {}
	for key: String in Query.keys(def.ai.tactics):
		var weight: Variant = q.eval_num(s, def.ai.tactics[key], actor)
		if Query.failed(weight):
			return weight
		weights[key] = weight
	return weights


static func part_hp(part: Dictionary) -> float:
	var hp := 0.0
	for layer: Dictionary in part.get("layers", []):
		hp += layer.hp
	return hp


static func hp_of_parts(parts: Dictionary) -> float:
	var hp := 0.0
	for part: Dictionary in parts.values():
		hp += part_hp(part)
	return hp


static func remaining_hp(q: Variant, s: Dictionary, id: String) -> Variant:
	var parts: Variant = q.part_defs(s, id)
	if Query.failed(parts):
		return parts
	var hp := 0.0
	for part: Dictionary in parts:
		hp += part_hp(Query.unit(s, id).get("parts", {}).get(part.id, {}))
	return hp


static func max_hp(q: Variant, s: Dictionary, id: String, function: String = "") -> Variant:
	var parts: Variant = q.part_defs(s, id)
	if Query.failed(parts):
		return parts
	var hp := 0.0
	for part: Dictionary in parts:
		if not function.is_empty() and function not in part.functions:
			continue
		var layers: Variant = q.layer_defs(s, id, part.id)
		if Query.failed(layers):
			return layers
		var part_max := 0.0
		for layer: Dictionary in layers:
			part_max += layer.hp
		hp += part_max
	return hp


static func lethal_parts(q: Variant, view: Dictionary, id: String) -> Variant:
	var defs: Variant = q.part_defs(view, id)
	if Query.failed(defs):
		return defs
	var out: Array = []
	var parts: Dictionary = Query.unit(view, id).get("parts", {})
	for part: Dictionary in defs:
		if "core" not in part.functions or parts.get(part.id, {}).get("broken", false):
			continue
		var layers: Variant = q.layer_defs(view, id, part.id)
		if Query.failed(layers):
			return layers
		if layers.any(func(layer: Dictionary) -> bool: return layer.structural):
			out.append(part)
	return out


static func hp_fraction(q: Variant, s: Dictionary, id: String) -> Variant:
	var max_value: Variant = max_hp(q, s, id)
	if Query.failed(max_value):
		return max_value
	if max_value <= 0:
		return 0.0
	var hp: Variant = remaining_hp(q, s, id)
	if Query.failed(hp):
		return hp
	return clampf(float(hp) / max_value, 0, 1)


static func value_with_focus(q: Variant, view: Dictionary, target: String, focus: Variant, bonus: float, factor: float) -> Variant:
	var grade: Variant = q.unit_grade(view, target)
	if Query.failed(grade):
		return grade
	var threat: Variant = Danger.threat_of(q, view, target)
	if Query.failed(threat):
		return threat
	var fraction: Variant = hp_fraction(q, view, target)
	if Query.failed(fraction):
		return fraction
	return (1 + Definitions.GRADES.find(grade)) * (1.0 + threat) * (1.5 - fraction) * (bonus if target == focus else 1.0) * factor


static func target_value(q: Variant, view: Dictionary, target: String, focus: Variant = null, objective: Variant = null) -> Variant:
	var factor := 1.0
	var bonus: float = DEFAULTS.focusBonus
	if objective != null:
		var info: Dictionary = objective.get("info", {})
		if info.is_empty():
			info = Objectives.objective_info(q, view, objective.slot)
			if Query.failed(info):
				return info
		factor = Objectives.objective_target_factor(info, target, objective.params)
		bonus = objective.params.get("focusBonus", bonus)
	return value_with_focus(q, view, target, focus, bonus, factor)


static func _force(q: Variant, s: Dictionary, slot: String, own: bool) -> Variant:
	var total := 0.0
	for id: String in Query.keys(s.units):
		var hostile: Variant = Hostility.is_hostile_slot(q, s, slot, s.units[id].owner)
		if Query.failed(hostile):
			return hostile
		if hostile == own:
			continue
		var active: Variant = q.is_active(s, id)
		if Query.failed(active):
			return active
		if active:
			var threat: Variant = Danger.threat_of(q, s, id)
			if Query.failed(threat):
				return threat
			var hp: Variant = hp_fraction(q, s, id)
			if Query.failed(hp):
				return hp
			total += threat * hp
	return total


static func force_ratio(q: Variant, s: Dictionary, view: Dictionary, slot: String) -> Variant:
	var own: Variant = _force(q, s, slot, true)
	if Query.failed(own):
		return own
	var opponents: Variant = _force(q, view, slot, false)
	if Query.failed(opponents):
		return opponents
	return float(own) / maxf(DEFAULTS.forceFloor, opponents)


static func want(ctx: Dictionary, id: String, target: Variant = null) -> Dictionary:
	var p := DEFAULTS.merged(ctx.params, true)
	var hp: Variant = hp_fraction(ctx.q, ctx.s, id)
	if Query.failed(hp):
		return hp
	var survive: float = (1.0 - hp) * p.survive
	var commander: Variant = ctx.q.commander_of(ctx.s, id)
	if Query.failed(commander):
		return commander
	var morale: Variant = Query.person(ctx.s, commander).get("morale")
	var capture: float = p.capture
	if target != null:
		var info: Dictionary = ctx.get("objectiveInfo", {})
		if info.is_empty():
			info = Objectives.objective_info(ctx.q, ctx.view, ctx.slot)
			if Query.failed(info):
				return info
		if target in info.spare:
			capture += p.objCapture
	var ratio: Variant = force_ratio(ctx.q, ctx.s, ctx.view, ctx.slot)
	if Query.failed(ratio):
		return ratio
	var retreat: Variant = Retreat.should_retreat(ctx, morale, ratio, p, id)
	if Query.failed(retreat):
		return retreat
	return {"survive": survive, "attack": p.attack, "attackArea": p.attack, "disable": p.disable, "debuff": p.debuff,
		"capture": capture, "protect": p.protect, "heal": p.heal, "buff": p.buff,
		"scout": p.scout if ctx.know.visible.is_empty() else p.scout * 0.2, "escape": survive,
		"retreat": p.retreat if retreat else 0}


static func capture_proximity(q: Variant, view: Dictionary, id: String) -> Variant:
	var max_value: Variant = max_hp(q, view, id, "locomotion")
	if Query.failed(max_value):
		return max_value
	if max_value <= 0:
		return 0.0
	var defs: Variant = q.part_defs(view, id)
	if Query.failed(defs):
		return defs
	var hp := 0.0
	for part: Dictionary in defs:
		if "locomotion" in part.functions:
			hp += part_hp(view.units[id].parts.get(part.id, {}))
	return clampf(1.0 - hp / max_value, 0, 1)


static func range_gap(ctx: Dictionary, actor: String, cell: Dictionary) -> Variant:
	if ctx.params.get("rangeWeight", 0) <= 0:
		return null
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var d := INF
	for id: String in ctx.know.visible:
		if not view.units.has(id):
			continue
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var hostile: Variant = q.hostile(view, actor, id)
		if Query.failed(hostile):
			return hostile
		if hostile:
			d = minf(d, q.distance(cell, view.units[id].pos))
	if d == INF:
		return null
	var low := maxf(0, ctx.params.get("rangeMin", 0))
	var high := maxf(low, ctx.params.get("rangeMax", low))
	return maxf(maxf(low - d, 0), d - high)
