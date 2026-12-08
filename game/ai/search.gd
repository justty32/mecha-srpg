extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Intent = preload("res://game/ai/intent.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Result = preload("res://game/core/result.gd")
const Ids = preload("res://game/core/ids.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const DEFAULTS := {"search": 1, "searchSpread": 2}

static func _whole(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and floorf(float(value)) == value


static func read_search_memory(agent: Dictionary) -> Variant:
	var memory: Variant = agent.memory.get("search")
	if not memory is Dictionary or memory.get("version") != 1 or not memory.get("route") is Array or not memory.get("visited") is Array:
		return null
	for waypoint: Variant in memory.route:
		if not waypoint is Dictionary or not waypoint.get("id") is String or not waypoint.get("cell") is Dictionary:
			return null
		if not _whole(waypoint.cell.get("x")) or not _whole(waypoint.cell.get("y")):
			return null
	for id: Variant in memory.visited:
		if not id is String:
			return null
	var copied := Clone.clone_value(memory)
	return copied.value if Result.is_ok(copied) else copied


static func pursuit_hostile_only(ctx: Dictionary, agent: Dictionary, policy: Variant = null) -> Variant:
	var id: String = agent.policy if policy == null else policy
	if id != "berserk":
		return true
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var abilities: Variant = q.abilities_of(view, agent.unit)
	if Query.failed(abilities):
		return abilities
	for ability: String in abilities:
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		if def.mode not in ["activated", "sustained"] or def.target.kind == "self" or def.target.friendly == "no":
			continue
		for tactic: String in ["attack", "attackArea"]:
			var weight: Variant = q.eval_num(view, def.ai.tactics.get(tactic, 0), agent.unit)
			if Query.failed(weight):
				return weight
			if weight > 0:
				return false
	return true


static func search_allowed(ctx: Dictionary, agent: Dictionary, policy: String, faction_params: Dictionary) -> Variant:
	if policy not in ["tactical", "berserk"] or ctx.params.get("search", DEFAULTS.search) == 0 or not ctx.view.units.has(agent.unit):
		return false
	var active: Variant = ctx.q.is_active(ctx.view, agent.unit)
	if Query.failed(active) or not active:
		return active
	var movable: Variant = Intent.mobile(ctx.q, ctx.view, agent.unit)
	if Query.failed(movable) or not movable:
		return movable
	if (ctx.assignment != null and ctx.assignment.get("intentMode") in ["gather", "regroup", "retreat"]):
		return false
	var intent := Intent.infer_intent(ctx.merged({"params": faction_params}, true))
	if Query.failed(intent):
		return intent
	return intent.kind not in ["guardNest", "hold", "survive", "escort", "reachExit"]


static func _by_cell(a: Dictionary, b: Dictionary) -> bool:
	return a.y < b.y if a.y != b.y else a.x < b.x


static func _cells(view: Dictionary, zones: Dictionary, owner: String) -> Array:
	var cells: Array = zones.get(owner, []).duplicate()
	cells.sort_custom(_by_cell)
	var seen: Dictionary = {}
	var sorted: Array = []
	for cell: Dictionary in cells:
		if not _whole(cell.x) or not _whole(cell.y) or cell.x < 0 or cell.y < 0 or cell.x >= view.map.width or cell.y >= view.map.height:
			continue
		var key := Ids.cell_key(cell.x, cell.y)
		if not seen.has(key):
			seen[key] = true
			sorted.append(cell)
	return sorted


static func _waypoint(kind: String, owner: String, cell: Dictionary) -> Dictionary:
	var encoded := JsJson.stringify([kind, owner, cell.x, cell.y])
	if not Result.is_ok(encoded):
		return encoded
	return {"id": encoded.value, "cell": cell.duplicate()}


static func build_search_route(ctx: Dictionary, agent: Dictionary) -> Dictionary:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var slot: String = ctx.slot
	var zones: Dictionary = Query.runtime(view).get("deployZones", {})
	var targets: Array = []
	var seen: Dictionary = {}
	for owner: String in Query.keys(zones):
		var hostile: Variant = Hostility.is_hostile_slot(q, view, slot, owner)
		if Query.failed(hostile):
			return hostile
		if not hostile:
			continue
		for cell: Dictionary in _cells(view, zones, owner):
			var key := Ids.cell_key(cell.x, cell.y)
			if not seen.has(key):
				seen[key] = true
				targets.append({"owner": owner, "cell": cell})
	var memory := {"version": 1, "route": [], "visited": []}
	if targets.is_empty():
		return memory
	var friends: Array = []
	for id: String in Query.keys(view.units):
		if view.units[id].owner != slot:
			continue
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var mobile: Variant = Intent.mobile(q, view, id)
		if Query.failed(mobile):
			return mobile
		if mobile:
			friends.append(id)
	var assigned: Array = []
	var chosen: Dictionary = targets[0]
	var spread := maxf(0, ctx.params.get("searchSpread", DEFAULTS.searchSpread))
	for i: int in friends.size():
		var start := floori(float(i * targets.size()) / friends.size())
		var index := start
		for scan: int in targets.size():
			var next := (start + scan) % targets.size()
			if Objectives.distance_to(q, targets[next].cell, assigned) >= spread:
				index = next
				break
		assigned.append(targets[index].cell)
		if friends[i] == agent.unit:
			chosen = targets[index]
			break
	var enemy := _waypoint("enemy", chosen.owner, chosen.cell)
	if Query.failed(enemy):
		return enemy
	var center := _waypoint("center", "", {"x": floori(float(view.map.width) / 2), "y": floori(float(view.map.height) / 2)})
	if Query.failed(center):
		return center
	memory.route.append(enemy)
	memory.route.append(center)
	var pos: Dictionary = view.units[agent.unit].pos
	var home := _cells(view, zones, slot)
	home.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: float = q.distance(pos, a)
		var db: float = q.distance(pos, b)
		return da > db if da != db else _by_cell(a, b))
	if not home.is_empty():
		var waypoint := _waypoint("home", slot, home[0])
		if Query.failed(waypoint):
			return waypoint
		memory.route.append(waypoint)
	return memory


static func _current(memory: Dictionary) -> Variant:
	for w: Dictionary in memory.route:
		if w.id not in memory.visited:
			return w
	return null


static func reduce_search_progress(ctx: Dictionary, agent: Dictionary, memory: Dictionary) -> Dictionary:
	var copied := Clone.clone_value(memory)
	if not Result.is_ok(copied):
		return copied
	var next: Dictionary = copied.value
	var distinct: Array = []
	for id: String in next.visited:
		if id not in distinct:
			distinct.append(id)
	var actor: Variant = ctx.view.units.get(agent.unit)
	if actor == null:
		return next
	next["visited"] = distinct
	for i: int in next.route.size():
		var current: Variant = _current(next)
		if current == null:
			break
		var perception: Variant = ctx.q.perception(ctx.view, agent.unit)
		if Query.failed(perception):
			return perception
		if ctx.q.distance(actor.pos, current.cell) > perception:
			break
		next.visited.append(current.id)
	next.visited.sort_custom(Query.utf16_less)
	return next


static func search_fallback_cells(ctx: Dictionary, agent: Dictionary) -> Variant:
	var pos: Variant = Query.unit(ctx.view, agent.unit).get("pos")
	if pos == null:
		return []
	var memory: Variant = read_search_memory(agent) if ctx.get("searchEnabled", false) == true else null
	if Query.failed(memory):
		return memory
	var current: Variant = _current(memory) if memory != null else null
	return [(current.cell if current != null else pos).duplicate()]
