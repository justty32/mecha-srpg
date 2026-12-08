extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Ids = preload("res://game/core/ids.gd")
const Danger = preload("res://game/ai/danger.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const ObjectiveCache = preload("res://game/ai/objective_cache.gd")
const Score = preload("res://game/ai/score.gd")
const Support = preload("res://game/ai/support.gd")
const DEFAULTS := {"maxMoves": 8, "maxSupportMoves": 4}

static func is_attack(q: Variant, view: Dictionary, actor: String, ability: String) -> Variant:
	var def: Variant = q.ability_def(ability)
	if Query.failed(def):
		return def
	if def.mode != "activated":
		return false
	for tactic: String in ["attack", "attackArea", "disable"]:
		var value: Variant = q.eval_num(view, def.ai.tactics.get(tactic, 0), actor)
		if Query.failed(value):
			return value
		if value > 0:
			return true
	return false


static func build(ctx: Dictionary, agent: Dictionary, opts: Dictionary, enemies: Array, others: Array) -> Dictionary:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var actor: String = agent.unit
	var own_pos: Dictionary = view.units[actor].pos
	var targets: Variant = Knowledge.search_cells(ctx, agent, opts.get("hostileOnly", true))
	if Query.failed(targets):
		return targets
	var costs: Variant = q.reachable(view, actor)
	if Query.failed(costs):
		return costs
	var allow: Callable = opts.get("allowMove", Callable())
	var reachable: Array = []
	for key: String in Query.keys(costs):
		var cell := Query.cell_from_key(key)
		if not allow.is_valid() or allow.call(cell):
			reachable.append(cell)
	var limit := maxi(0, floori(opts.get("maxMoves", ctx.params.get("maxMoves", DEFAULTS.maxMoves))))
	var moves := reachable.duplicate()
	moves.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := Objectives.distance_to(q, a, targets)
		var db := Objectives.distance_to(q, b, targets)
		if da != db:
			return da < db
		var danger_a := Danger.danger_at(ctx.danger, a)
		var danger_b := Danger.danger_at(ctx.danger, b)
		return danger_a < danger_b if danger_a != danger_b else _cell_less(a, b))
	moves = moves.slice(0, limit)
	var fire: Variant = _firing_moves(ctx, actor, reachable, costs, enemies, limit)
	if Query.failed(fire):
		return fire
	_append_unique(moves, fire)
	if limit > 0 and agent.policy == "tactical":
		var support: Variant = _support_moves(ctx, agent, reachable, costs, others)
		if Query.failed(support):
			return support
		_append_unique(moves, support)
	if opts.get("maxMoves", -1) != 0 and agent.policy != "berserk" and opts.get("hostileOnly", true):
		var objective: Variant = _objective_moves(ctx, actor, own_pos, reachable)
		if Query.failed(objective):
			return objective
		_append_unique(moves, objective)
	var role: Variant = _role_moves(ctx, actor, own_pos, reachable, costs, limit)
	if Query.failed(role):
		return role
	_append_unique(moves, role)
	var role_keys: Dictionary = {}
	for cell: Dictionary in role:
		role_keys[Ids.cell_key(cell.x, cell.y)] = true
	return {"moves": moves, "roleKeys": role_keys}


static func _cell_less(a: Dictionary, b: Dictionary) -> bool:
	return a.x < b.x if a.x != b.x else a.y < b.y


static func _append_unique(into: Array, cells: Array) -> void:
	for cell: Dictionary in cells:
		if not into.any(func(c: Dictionary) -> bool: return c.x == cell.x and c.y == cell.y):
			into.append(cell)


static func _firing_moves(ctx: Dictionary, actor: String, reachable: Array, costs: Dictionary, enemies: Array, limit: int) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var ids: Variant = q.abilities_of(view, actor)
	if Query.failed(ids):
		return ids
	var abilities: Array = ids.duplicate()
	abilities.sort_custom(Query.utf16_less)
	var attacks: Array = []
	for ability: String in abilities:
		var attack: Variant = is_attack(q, view, actor, ability)
		if Query.failed(attack):
			return attack
		if attack:
			attacks.append(ability)
	var moves: Array = []
	for ability: String in attacks:
		if moves.size() >= limit:
			break
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		var reach: Variant = q.ability_range(view, actor, ability)
		if Query.failed(reach):
			return reach
		if def.target.kind not in ["unit", "ball", "line", "cone"]:
			continue
		for id: String in enemies:
			if moves.size() >= limit:
				break
			var target: Dictionary = view.units[id].pos
			var aim := {"unit": id} if def.target.kind == "unit" else {"cell": target}
			var checked: Variant = q.check_ability(view, actor, ability, aim)
			if Query.failed(checked):
				return checked
			if checked == null:
				continue
			var cell: Variant = _firing_cell(ctx, def, reach, reachable, costs, target)
			if Query.failed(cell):
				return cell
			if cell != null:
				_append_unique(moves, [cell])
	return moves


static func _firing_cell(ctx: Dictionary, def: Dictionary, reach: Dictionary, reachable: Array, costs: Dictionary, target: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var legal: Array = []
	for cell: Dictionary in reachable:
		var d: float = q.distance(cell, target)
		if d < reach.min or d > reach.max:
			continue
		if def.target.los:
			var clear: Variant = q.los(ctx.view, cell, target)
			if Query.failed(clear):
				return clear
			if not clear:
				continue
		legal.append(cell)
	legal.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca: float = costs[Ids.cell_key(a.x, a.y)]
		var cb: float = costs[Ids.cell_key(b.x, b.y)]
		if ca != cb:
			return ca < cb
		var da: float = q.distance(a, target)
		var db: float = q.distance(b, target)
		return da < db if da != db else _cell_less(a, b))
	return legal.front() if not legal.is_empty() else null


static func _support_moves(ctx: Dictionary, agent: Dictionary, reachable: Array, costs: Dictionary, others: Array) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var actor: String = agent.unit
	var cells := reachable.duplicate()
	cells.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca: float = costs[Ids.cell_key(a.x, a.y)]
		var cb: float = costs[Ids.cell_key(b.x, b.y)]
		return ca < cb if ca != cb else _cell_less(a, b))
	var moves: Array = []
	var limit := maxi(0, floori(ctx.params.get("maxSupportMoves", DEFAULTS.maxSupportMoves)))
	for cell: Dictionary in cells:
		if moves.size() >= limit:
			break
		var abilities: Variant = _support_abilities(q, view, agent)
		if Query.failed(abilities):
			return abilities
		if abilities.is_empty():
			break
		var path: Variant = q.path_to(view, actor, cell)
		if Query.failed(path):
			return path
		if path == null:
			continue
		var moved: Variant = q.preview_command(view, {"kind": "move", "actor": actor, "path": path})
		if Query.failed(moved):
			return moved
		if Query.failed(moved.result):
			return moved.result
		if not moved.result.ok:
			continue
		var legal: Variant = _legal_support(ctx, agent, moved.state, abilities, others)
		if Query.uses_native_adapter(q):
			ObjectiveCache.release(moved.state)
		if Query.failed(legal):
			return legal
		if legal:
			moves.append(cell)
	return moves


static func _support_abilities(q: Variant, view: Dictionary, agent: Dictionary) -> Variant:
	var ids: Variant = q.abilities_of(view, agent.unit)
	if Query.failed(ids):
		return ids
	var abilities: Array = []
	for id: String in ids:
		var def: Variant = q.ability_def(id)
		if Query.failed(def):
			return def
		if Support.is_support(def) and def.target.kind != "self" and not Support.support_used(agent, view.round, id):
			abilities.append(id)
	return abilities


static func _legal_support(ctx: Dictionary, agent: Dictionary, moved: Dictionary, abilities: Array, others: Array) -> Variant:
	var q: Variant = ctx.q
	var actor: String = agent.unit
	var local := ctx.merged({"view": moved}, true)
	local.erase("objectiveInfo")
	for ability: String in abilities:
		for unit: String in others:
			var hostile: Variant = q.hostile(ctx.view, actor, unit)
			if Query.failed(hostile):
				return hostile
			if hostile:
				continue
			var def: Variant = q.ability_def(ability)
			if Query.failed(def):
				return def
			var target := {"unit": unit} if def.target.kind in ["unit", "part"] else {"cell": moved.units[unit].pos}
			var checked: Variant = q.check_ability(moved, actor, ability, target)
			if Query.failed(checked):
				return checked
			if checked != null:
				continue
			var score: Variant = Score.score_candidate(local, agent, {"cmd": {"kind": "useAbility", "actor": actor, "ability": ability, "target": target}})
			if Query.failed(score):
				return score
			if score > 0:
				return true
	return false


static func _objective_moves(ctx: Dictionary, actor: String, from: Dictionary, reachable: Array) -> Variant:
	var objective: Array = []
	for cell: Dictionary in reachable:
		var value: Variant = Objectives.objective_move_value(ctx, actor, from, cell)
		if Query.failed(value):
			return value
		if value > 0:
			objective.append({"cell": cell, "value": value})
	objective.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.value > b.value if a.value != b.value else _cell_less(a.cell, b.cell))
	return objective.slice(0, maxi(0, floori(ctx.params.get("objMoves", Objectives.OBJECTIVE_DEFAULTS.objMoves)))).map(func(e: Dictionary) -> Dictionary: return e.cell)


static func _role_moves(ctx: Dictionary, actor: String, from: Dictionary, reachable: Array, costs: Dictionary, limit: int) -> Variant:
	var current: Variant = Score.range_gap(ctx, actor, from)
	if Query.failed(current):
		return current
	if current == null or current <= 0 or limit <= 0:
		return []
	var improving: Array = []
	for cell: Dictionary in reachable:
		var gap: Variant = Score.range_gap(ctx, actor, cell)
		if Query.failed(gap):
			return gap
		if gap < current:
			improving.append({"cell": cell, "gap": gap})
	improving.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.gap != b.gap:
			return a.gap < b.gap
		var da := Danger.danger_at(ctx.danger, a.cell)
		var db := Danger.danger_at(ctx.danger, b.cell)
		if da != db:
			return da < db
		var ca: float = costs[Ids.cell_key(a.cell.x, a.cell.y)]
		var cb: float = costs[Ids.cell_key(b.cell.x, b.cell.y)]
		return ca < cb if ca != cb else _cell_less(a.cell, b.cell))
	return improving.slice(0, limit).map(func(e: Dictionary) -> Dictionary: return e.cell)
