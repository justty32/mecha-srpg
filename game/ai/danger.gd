extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const Ids = preload("res://game/core/ids.gd")

const ZOC := 0.5
const LAST_SEEN_RADIUS := 2
const LAST_SEEN_DANGER := 1.0

static func threat_of(q: Variant, s: Dictionary, id: String) -> Variant:
	var abilities: Variant = q.abilities_of(s, id)
	if Query.failed(abilities):
		return abilities
	var ordered: Array = abilities.duplicate()
	ordered.sort_custom(Query.utf16_less)
	var total := 0.0
	for ability: String in ordered:
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		for key: String in ["attack", "attackArea", "disable"]:
			var value: Variant = q.eval_num(s, def.ai.tactics.get(key, 0), id)
			if Query.failed(value):
				return value
			total += value
	return maxf(0, total)


static func _add_around(danger: Dictionary, q: Variant, view: Dictionary, center: Dictionary, radius: float, value: Callable) -> Variant:
	for y: int in range(maxi(0, ceili(center.y - radius)), mini(view.map.height - 1, floori(center.y + radius)) + 1):
		for x: int in range(maxi(0, ceili(center.x - radius)), mini(view.map.width - 1, floori(center.x + radius)) + 1):
			var cell := {"x": x, "y": y}
			var distance: float = q.distance(center, cell)
			var in_bounds: Variant = q.in_bounds(view, cell)
			if Query.failed(in_bounds):
				return in_bounds
			if in_bounds and distance <= radius:
				var key := Ids.cell_key(x, y)
				danger[key] = float(danger.get(key, 0)) + float(value.call(distance))
	return null


static func _attack_range(q: Variant, view: Dictionary, id: String) -> Variant:
	var abilities: Variant = q.abilities_of(view, id)
	if Query.failed(abilities):
		return abilities
	var ordered: Array = abilities.duplicate()
	ordered.sort_custom(Query.utf16_less)
	var radius := -INF
	for ability: String in ordered:
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		var attack: Variant = q.eval_num(view, def.ai.tactics.get("attack", 0), id)
		if Query.failed(attack):
			return attack
		if attack <= 0:
			attack = q.eval_num(view, def.ai.tactics.get("attackArea", 0), id)
			if Query.failed(attack):
				return attack
		if attack > 0:
			var limits: Variant = q.ability_range(view, id, ability)
			if Query.failed(limits):
				return limits
			radius = maxf(radius, limits.max)
	return radius


static func danger_map(q: Variant, view: Dictionary, slot: String, know: Dictionary) -> Dictionary:
	var danger: Dictionary = {}
	for id: String in Query.keys(view.units):
		var unit: Dictionary = view.units[id]
		var hostile: Variant = Hostility.is_hostile_slot(q, view, slot, unit.owner)
		if Query.failed(hostile):
			return hostile
		if not hostile:
			continue
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var radius: Variant = _attack_range(q, view, id)
		if Query.failed(radius):
			return radius
		if radius == -INF:
			continue
		var reach := 0.0
		var costs: Variant = q.reachable(view, id)
		if Query.failed(costs):
			return costs
		for key: String in Query.keys(costs):
			reach = maxf(reach, q.distance(unit.pos, Query.cell_from_key(key)))
		var threat: Variant = threat_of(q, view, id)
		if Query.failed(threat):
			return threat
		var error: Variant = _add_around(danger, q, view, unit.pos, reach + radius, func(_d: float) -> float: return threat)
		if Query.failed(error):
			return error
		error = _add_around(danger, q, view, unit.pos, 1, func(d: float) -> float: return threat * ZOC if d == 1 else 0.0)
		if Query.failed(error):
			return error
	for id: String in Query.keys(know.lastSeen):
		if not view.units.has(id):
			var error: Variant = _add_around(danger, q, view, know.lastSeen[id].cell, LAST_SEEN_RADIUS, func(_d: float) -> float: return LAST_SEEN_DANGER)
			if Query.failed(error):
				return error
	return danger


static func danger_at(danger: Dictionary, cell: Dictionary) -> float:
	return danger.get(Ids.cell_key(cell.x, cell.y), 0.0)
