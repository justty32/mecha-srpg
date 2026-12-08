extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const Score = preload("res://game/ai/score_math.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Intent = preload("res://game/ai/intent.gd")
const DEFAULTS := {"attackRatio": 0.8, "holdRatio": 0.4, "maxEngage": 3, "focusDistance": 2}

var id := "default"
var _engagements: Dictionary = {}
var _intent: Dictionary = {}

static func create_default_strategy() -> RefCounted:
	return new()


func deploy(ctx: Dictionary) -> Variant:
	var own: Variant = Knowledge.own_units(ctx.q, ctx.s, ctx.slot)
	if Query.failed(own):
		return own
	return own.map(func(unit: String) -> Dictionary: return {"unit": unit, "cell": ctx.s.units[unit].pos.duplicate()})


func round_plan(ctx: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	var view: Dictionary = ctx.view
	var p := DEFAULTS.merged(ctx.params, true)
	var own: Variant = Knowledge.own_units(q, s, ctx.slot)
	if Query.failed(own):
		return own
	var enemies: Array = []
	for unit: String in Query.keys(view.units):
		var hostile: Variant = Hostility.is_hostile_slot(q, view, ctx.slot, view.units[unit].owner)
		if Query.failed(hostile):
			return hostile
		if not hostile:
			continue
		var active: Variant = q.is_active(view, unit)
		if Query.failed(active):
			return active
		if active:
			enemies.append(unit)
	var ratio: Variant = Score.force_ratio(q, s, view, ctx.slot)
	if Query.failed(ratio):
		return ratio
	var stance := "attack" if ratio >= p.attackRatio else ("defend" if ratio >= p.holdRatio else "hold")
	var focus: Variant = _focus(ctx, enemies)
	if Query.failed(focus):
		return focus
	var counts: Dictionary = {}
	var engagements: Dictionary = {}
	var plans: Array = []
	for unit: String in own:
		var assignment := {"unit": unit, "stance": stance, "allowRetreat": ratio < p.holdRatio}
		var target: Variant = _target(ctx, unit, enemies, focus, p, counts)
		if target != null:
			assignment["target"] = target
			engagements[unit] = target
			counts[target] = counts.get(target, 0) + 1
		if stance == "defend":
			var protect: Variant = _protect(ctx, unit, own)
			if Query.failed(protect):
				return protect
			if protect != null:
				assignment["protect"] = protect
		plans.append(assignment)
	var copied := Clone.clone_value(_intent)
	if not Result.is_ok(copied):
		return copied
	var next: Dictionary = copied.value
	var error: Variant = Intent.plan_intent(ctx, next, plans)
	if Query.failed(error):
		return error
	_intent = next
	_engagements = engagements
	return plans


func _focus(ctx: Dictionary, enemies: Array) -> Variant:
	if enemies.is_empty():
		return null
	var info := Objectives.objective_info(ctx.q, ctx.view, ctx.slot)
	if Query.failed(info):
		return info
	var target: Variant = null
	var best := -INF
	for unit: String in enemies:
		var parts: Dictionary = ctx.view.units[unit].parts
		var hp := 0.0
		for key: String in Query.keys(parts):
			hp += Score.part_hp(parts[key])
		var value: Variant = Score.target_value(ctx.q, ctx.view, unit, null, {"slot": ctx.slot, "params": ctx.params, "info": info})
		if Query.failed(value):
			return value
		var score: float = value / maxf(1, hp)
		if score > best:
			target = unit
			best = score
	return target


func _target(ctx: Dictionary, unit: String, enemies: Array, focus: Variant, p: Dictionary, counts: Dictionary) -> Variant:
	var pos: Dictionary = ctx.s.units[unit].pos
	var best: Variant = null
	var min_distance := INF
	var focus_distance := INF
	for enemy: String in enemies:
		if counts.get(enemy, 0) >= p.maxEngage:
			continue
		var distance: float = ctx.q.distance(pos, ctx.view.units[enemy].pos)
		if enemy == focus:
			focus_distance = distance
		if distance < min_distance:
			min_distance = distance
			best = enemy
	if best != null and focus_distance - min_distance <= p.focusDistance:
		return focus
	return best


func _protect(ctx: Dictionary, unit: String, own: Array) -> Variant:
	var protect: Variant = null
	var fraction := INF
	for friend: String in own:
		if friend == unit:
			continue
		var hp: Variant = Score.hp_fraction(ctx.q, ctx.s, friend)
		if Query.failed(hp):
			return hp
		if hp < fraction:
			fraction = hp
			protect = friend
	return protect


func on_event(event: Dictionary) -> void:
	var unit: Variant = event.payload.get("unit")
	if event.type != "UnitDied" or not unit is String:
		return
	for engaged: String in Query.keys(_engagements):
		if engaged == unit or _engagements[engaged] == unit:
			_engagements.erase(engaged)
