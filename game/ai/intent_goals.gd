extends RefCounted

const JsJson = preload("res://game/core/js_json.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Score = preload("res://game/ai/score_math.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const Objectives = preload("res://game/ai/objectives.gd")

static func update_intent(ctx: Dictionary, memory: Dictionary, p: Dictionary, intent: Dictionary, own: Array, select_commander: Callable) -> Variant:
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	var view: Dictionary = ctx.view
	var friends: Array = []
	for id: String in own:
		var active: Variant = q.is_active(s, id)
		if Query.failed(active):
			return active
		if active:
			friends.append(id)
	var enemies: Array = []
	for id: String in view.units:
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var hostile: Variant = Hostility.is_hostile_slot(q, view, ctx.slot, view.units[id].owner)
		if Query.failed(hostile):
			return hostile
		if hostile:
			enemies.append(id)
	var commander: Variant = memory.get("commander")
	if not _has_commander(commander) and not memory.get("leaderLost", false):
		commander = select_commander.call(ctx)
		if Query.failed(commander):
			return commander
		var person: Variant = null
		if _has_commander(commander):
			person = q.commander_of(s, commander)
			if Query.failed(person):
				return person
		memory["commander"] = Undefined.value() if commander == null else commander
		if _has_commander(commander):
			memory["leaderPerson"] = Undefined.value() if person == null else person
	if _has_commander(commander) and (Query.status(s, commander) == "dead" or _person_died(s, memory.get("leaderPerson"))):
		memory["leaderLost"] = true
	_record_damage(view, s.round, memory, p, enemies)
	var health := 0.0
	for id: String in friends:
		var fraction: Variant = Score.hp_fraction(q, s, id)
		if Query.failed(fraction):
			return fraction
		health += fraction
	var loss: float = 0.0 if own.is_empty() else 1.0 - health / own.size()
	var ratio: Variant = Score.force_ratio(q, s, view, ctx.slot)
	if Query.failed(ratio):
		return ratio
	var exits: Variant = q.retreat_cells_for(s, ctx.slot)
	if Query.failed(exits):
		return exits
	var rounds: Variant = Query.runtime(s).get("maxRounds")
	var remaining: float = INF if rounds == null else rounds - float(s.round)
	var escape: float = 0.0 if exits.is_empty() else ceilf(_travel(q, s, friends, exits, p)) + p.intentExitReserve
	var impossible := true
	for objective: Dictionary in intent.get("objectives", [{"kind": intent.kind, "params": {}}]):
		var needed: Variant = _required_time(ctx, memory, p, objective, friends, enemies)
		if Query.failed(needed):
			return needed
		var offensive: bool = objective.kind not in ["survive", "hold", "guardNest"]
		if needed != INF or objective.kind not in ["escort", "reachExit"]:
			if not needed > remaining - (escape if offensive else 0):
				impossible = false
				break
	if not memory.get("leaderLost", false) and s.round >= p.intentMinRound and not Query.runtime(s).get("noRetreat", false) \
		and not exits.is_empty() and impossible and (ratio < p.intentGiveUpRatio or loss >= p.intentGiveUpLoss):
		memory["retreat"] = true
	if not memory.has("rotations"):
		memory["rotations"] = {}
	return q.is_active(s, commander) if _has_commander(commander) else false


static func _has_commander(id: Variant) -> bool:
	return id is String and not id.is_empty()


static func _person_died(s: Dictionary, person: Variant) -> bool:
	return person is String and not person.is_empty() and s.log.events.any(func(e: Dictionary) -> bool:
		return e.type == "PersonDied" and e.payload.get("person") == person)


static func _record_damage(view: Dictionary, round: int, memory: Dictionary, p: Dictionary, enemies: Array) -> void:
	if memory.get("lastRound") == round:
		return
	var current: Dictionary = {}
	var damage := 0.0
	for id: String in enemies:
		var hp := Score.hp_of_parts(view.units[id].parts)
		current[id] = hp
		damage += maxf(0, memory.get("previousHp", {}).get(id, hp) - hp)
	memory["stalled"] = 0 if damage > 0 else memory.get("stalled", 0) + 1
	if memory.has("previousHp"):
		memory["damageRate"] = damage if not memory.has("damageRate") else p.intentDamageAlpha * damage + (1.0 - p.intentDamageAlpha) * memory.damageRate
	memory["previousHp"] = current
	memory["lastRound"] = round


static func _travel(q: Variant, s: Dictionary, friends: Array, cells: Array, p: Dictionary) -> float:
	if friends.is_empty() or cells.is_empty():
		return 0.0
	var nearest := INF
	for id: String in friends:
		nearest = minf(nearest, Objectives.distance_to(q, s.units[id].pos, cells))
	return nearest / p.intentTravelPerRound


static func _required_time(ctx: Dictionary, memory: Dictionary, p: Dictionary, objective: Dictionary, friends: Array, enemies: Array) -> Variant:
	var kind: String = objective.kind
	var params: Dictionary = objective.params
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	if kind == "survive":
		return maxf(0, float(params.get("rounds", 0)) - ctx.s.round)
	if kind == "guardNest":
		return 0.0
	if kind == "hold":
		var key := JsJson.stringify(objective)
		if not Result.is_ok(key):
			return key
		var count: int = Query.runtime(ctx.s).get("holdProgress", {}).get(key.value, {}).get("count", 0)
		var rounds := maxf(0, float(params.get("rounds", 0)) - count)
		return rounds + (_travel(q, ctx.s, friends, params.zone, p) if params.get("zone") is Array else 0.0)
	var targets := Objectives.target_ids(params)
	if kind in ["escort", "reachExit"]:
		return _exit_time(ctx, p, objective, targets)
	var named := kind in ["killTarget", "capture"]
	if named and targets.any(func(id: String) -> bool: return not view.units.has(id)):
		return -INF
	var hp := 0.0
	for id: String in (targets if named else enemies):
		if not named and params.get("slots") is Array and view.units[id].owner not in params.slots:
			continue
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var value: Variant = _lethal_hp(q, view, id) if named else Score.hp_of_parts(view.units[id].parts)
		if Query.failed(value):
			return value
		hp += value
	var damage: float = memory.get("damageRate", 0)
	if hp == 0:
		return 0.0
	if damage > 0:
		return hp / damage
	return INF if memory.get("stalled", 0) >= p.intentStallRounds else 0.0



static func _exit_time(ctx: Dictionary, p: Dictionary, goal: Dictionary, targets: Array) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var slot: String = goal.get("for", ctx.slot)
	var reach: bool = goal.kind == "reachExit"
	if reach:
		targets = [goal.params.unit] if goal.params.get("unit") is String else []
	if targets.is_empty():
		return INF
	var pending: Array = []
	for id: String in targets:
		var status: Variant = Query.status(view, id)
		if not ctx.s.units.has(id) or (reach and ctx.s.units[id].owner != slot) or (status != null and status not in ["active", "retreated"]):
			return INF
		if status == "retreated":
			continue
		if view.units.has(id):
			var active: Variant = q.is_active(view, id)
			if Query.failed(active):
				return active
			if not active:
				return INF
		pending.append(id)
	if pending.is_empty():
		return -INF
	var goal_exits: Variant = q.exits_for(view, slot)
	if Query.failed(goal_exits):
		return goal_exits
	var needed := -INF
	for id: String in pending:
		if not view.units.has(id):
			continue
		var target: Dictionary = view.units[id]
		var exits: Variant = q.retreat_cells_for(view, target.owner)
		if Query.failed(exits):
			return exits
		needed = maxf(needed, Objectives.distance_to(q, target.pos, goal_exits + exits) / p.intentTravelPerRound)
	return needed


static func _lethal_hp(q: Variant, view: Dictionary, id: String) -> Variant:
	var parts: Variant = q.part_defs(view, id)
	if Query.failed(parts):
		return parts
	var cores: Array = parts.filter(func(part: Dictionary) -> bool: return "core" in part.functions)
	var states: Dictionary = view.units[id].parts
	if cores.is_empty():
		return Score.hp_of_parts(states)
	var hp := 0.0
	for core: Dictionary in cores:
		if not states.has(core.id):
			return Score.hp_of_parts(states)
		var part: Dictionary = states[core.id]
		if part.broken:
			continue
		var layers: Variant = q.layer_defs(view, id, core.id)
		if Query.failed(layers):
			return layers
		if layers.size() != part.layers.size() or not layers.any(func(layer: Dictionary) -> bool: return layer.structural):
			return Score.hp_of_parts(states)
		var last := -1
		for i: int in range(layers.size() - 1, -1, -1):
			if layers[i].structural and not part.layers[i].broken:
				last = i
				break
		var part_hp := 0.0
		for i: int in range(last + 1):
			if not part.layers[i].broken and layers[i].ablative:
				part_hp += maxf(0, part.layers[i].hp)
		hp += part_hp
	return hp
