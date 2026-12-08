extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const Cache = preload("res://game/ai/objective_cache.gd")

const OBJECTIVE_DEFAULTS := {
	"objKill": 4, "objSpawner": 3, "objZoneClear": 2, "objIntercept": 3, "objSpare": 4,
	"objExit": 4, "objHold": 2, "objHoldStay": 4, "objContest": 1,
	"objEscort": 2, "escortRange": 2, "objBlock": 1, "objNoBlock": 8, "objMoves": 4,
	"objHunt": 0,
}

static func target_ids(params: Dictionary) -> Array:
	var ids: Array = []
	if params.get("unit") is String:
		ids.append(params.unit)
	if params.get("units") is Array:
		for id: Variant in params.units:
			if id is String and id not in ids:
				ids.append(id)
	return ids


static func _bonus(info: Dictionary, id: String, reason: String) -> void:
	if not info.bonusReasons.has(id):
		info.bonusReasons[id] = []
	info.bonusReasons[id].append(reason)
	info.killBonus[id] = info.killBonus.get(id, 0) + OBJECTIVE_DEFAULTS[reason]


static func is_cell(value: Variant) -> bool:
	return value is Dictionary and (value.get("x") is int or value.get("x") is float) and (value.get("y") is int or value.get("y") is float)


static func _spawner(q: Variant, view: Dictionary, id: String) -> Variant:
	var parts: Variant = q.part_defs(view, id)
	if Query.failed(parts):
		return parts
	if parts.any(func(part: Dictionary) -> bool: return "spawner" in part.functions):
		return true
	var tags: Variant = q.unit_tags(view, id)
	if Query.failed(tags):
		return tags
	if "spawner" in tags:
		return true
	var abilities: Variant = q.abilities_of(view, id)
	if Query.failed(abilities):
		return abilities
	for ability: String in abilities:
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		if "spawn" in def.tags or "summon" in def.tags:
			return true
	return false


static func objective_info(q: Variant, view: Dictionary, slot: String) -> Dictionary:
	var bucket := Cache.entries()
	var existing := Cache.slots(bucket, view)
	if existing.has(slot):
		return existing[slot]
	var info := _build_info(q, view, slot)
	if Query.failed(info):
		if existing.is_empty():
			Cache.release(view)
		return info
	existing[slot] = info
	return info


static func _build_info(q: Variant, view: Dictionary, slot: String) -> Dictionary:
	var info := {"killBonus": {}, "bonusReasons": {}, "spare": [], "holdZones": [], "contestZones": [],
		"exitUnits": [], "escortees": [], "interceptUnits": [], "friendlyExitUnits": [], "exitGoals": []}
	for objective: Dictionary in Query.runtime(view).get("objectives", []):
		if objective.onComplete not in ["win", "continue"]:
			continue
		var hostile: Variant = false if objective["for"] == slot else Hostility.is_hostile_slot(q, view, slot, objective["for"])
		if Query.failed(hostile):
			return hostile
		var friendly: bool = not hostile
		var ids := target_ids(objective.params)
		if friendly and objective.kind == "killTarget":
			for id: String in ids:
				_bonus(info, id, "objKill")
		if friendly and objective.kind == "capture":
			info.spare.append_array(ids)
		if objective.kind == "hold" and objective.params.get("zone") is Array:
			var zone: Array = objective.params.zone.filter(is_cell)
			if not zone.is_empty():
				info["holdZones" if friendly else "contestZones"].append(zone)
		if objective.kind in ["escort", "reachExit"]:
			var error: Variant = _add_exit_goal(q, view, slot, objective, ids, friendly, info)
			if Query.failed(error):
				return error
	for id: String in Query.keys(view.units):
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var hostile: Variant = Hostility.is_hostile_slot(q, view, slot, view.units[id].owner)
		if Query.failed(hostile):
			return hostile
		if not hostile:
			continue
		var spawner: Variant = _spawner(q, view, id)
		if Query.failed(spawner):
			return spawner
		if spawner:
			_bonus(info, id, "objSpawner")
		for zone: Array in info.holdZones:
			if _has_cell(q, view.units[id].pos, zone):
				_bonus(info, id, "objZoneClear")
				break
	return info


static func _add_exit_goal(q: Variant, view: Dictionary, slot: String, objective: Dictionary, ids: Array, friendly: bool, info: Dictionary) -> Variant:
	var active: Array = []
	for id: String in ids:
		if not view.units.has(id):
			continue
		var enabled: Variant = q.is_active(view, id)
		if Query.failed(enabled):
			return enabled
		if enabled:
			active.append(id)
	var exits: Variant = q.exits_for(view, objective["for"])
	if Query.failed(exits):
		return exits
	var units: Array = []
	for id: String in active:
		var owner: String = view.units[id].owner
		var hostile: Variant = false if friendly and owner == slot else Hostility.is_hostile_slot(q, view, slot, owner)
		if Query.failed(hostile):
			return hostile
		if friendly == hostile:
			continue
		units.append(id)
		if friendly:
			info.friendlyExitUnits.append(id)
			if owner == slot:
				info.exitUnits.append(id)
			if objective.kind == "escort":
				info.escortees.append(id)
		else:
			info.interceptUnits.append(id)
			_bonus(info, id, "objIntercept")
	info.exitGoals.append({"units": units, "exits": exits, "friendly": friendly})
	return null


static func objective_target_factor(info: Dictionary, id: String, params: Dictionary = {}) -> float:
	var total := 0.0
	for key: String in info.bonusReasons.get(id, []):
		total += params.get(key, OBJECTIVE_DEFAULTS[key])
	return 1 + total


static func distance_to(q: Variant, cell: Dictionary, zone: Array) -> float:
	var best := INF
	for other: Dictionary in zone:
		best = minf(best, q.distance(cell, other))
	return best


static func _progress(q: Variant, from: Dictionary, to: Dictionary, zone: Array) -> float:
	return 0.0 if zone.is_empty() else distance_to(q, from, zone) - distance_to(q, to, zone)


static func _has_cell(q: Variant, cell: Dictionary, zone: Array) -> bool:
	return zone.any(func(other: Dictionary) -> bool: return q.distance(cell, other) == 0)


static func objective_move_value(ctx: Dictionary, id: String, from: Dictionary, to: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var p := OBJECTIVE_DEFAULTS.merged(ctx.params, true)
	var info: Dictionary = ctx.get("objectiveInfo", {})
	if info.is_empty():
		info = objective_info(q, view, ctx.slot)
		if Query.failed(info):
			return info
	var value := 0.0
	var hunt: Variant = _hunt(ctx, info, from)
	if Query.failed(hunt):
		return hunt
	if hunt != null:
		value += p.objHunt * (q.distance(from, view.units[hunt].pos) - q.distance(to, view.units[hunt].pos))
	if id in info.exitUnits:
		for goal: Dictionary in info.exitGoals:
			if goal.friendly and id in goal.units:
				value += p.objExit * _progress(q, from, to, goal.exits)
	else:
		for zone: Array in info.holdZones:
			value += p.objHold * _progress(q, from, to, zone) + p.objHoldStay * (int(_has_cell(q, to, zone)) - int(_has_cell(q, from, zone)))
		var exits: Array = []
		for goal: Dictionary in info.exitGoals:
			if goal.friendly and not goal.units.is_empty():
				exits.append_array(goal.exits)
		value -= p.objNoBlock * (int(_has_cell(q, to, exits)) - int(_has_cell(q, from, exits)))
	for zone: Array in info.contestZones:
		value += p.objContest * _progress(q, from, to, zone)
	if id not in info.escortees and not info.escortees.is_empty():
		var pos: Dictionary = view.units[_nearest_unit(q, view, from, info.escortees)].pos
		value += p.objEscort * (maxf(0, q.distance(from, pos) - p.escortRange) - maxf(0, q.distance(to, pos) - p.escortRange))
	for goal: Dictionary in info.exitGoals:
		if goal.friendly or goal.exits.is_empty():
			continue
		for target: String in goal.units:
			var pos: Dictionary = view.units[target].pos
			var exits: Array = goal.exits.duplicate()
			exits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var da: float = q.distance(pos, a)
				var db: float = q.distance(pos, b)
				return da < db if da != db else (a.x < b.x if a.x != b.x else a.y < b.y))
			value += p.objBlock * (q.distance(from, exits[0]) - q.distance(to, exits[0]))
	return value


static func _hunt(ctx: Dictionary, info: Dictionary, from: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var targets: Array = []
	for id: String in info.bonusReasons:
		if not view.units.has(id):
			continue
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var hostile: Variant = Hostility.is_hostile_slot(q, view, ctx.slot, view.units[id].owner)
		if Query.failed(hostile):
			return hostile
		if hostile and ("objKill" in info.bonusReasons[id] or "objSpawner" in info.bonusReasons[id]):
			targets.append(id)
	return _nearest_unit(q, view, from, targets)


static func _nearest_unit(q: Variant, view: Dictionary, from: Dictionary, ids: Array) -> Variant:
	var best: Variant = null
	var nearest := INF
	for id: String in ids:
		var d: float = q.distance(from, view.units[id].pos)
		if d < nearest or (d == nearest and (best == null or Query.locale_less(id, best))):
			best = id
			nearest = d
	return best
