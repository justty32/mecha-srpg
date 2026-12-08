extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Ids = preload("res://game/core/ids.gd")
const Intent = preload("res://game/ai/intent.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Score = preload("res://game/ai/score.gd")
const Support = preload("res://game/ai/support.gd")
const Moves = preload("res://game/ai/policies/tactical_moves.gd")

static func policy() -> Dictionary:
	return {"id": "tactical", "propose": propose_tactical, "score": Score.score_candidate}


static func propose_tactical(ctx: Dictionary, agent: Dictionary, opts: Dictionary = {}) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var actor: String = agent.unit
	if not view.units.has(actor):
		return []
	var active: Variant = q.is_active(view, actor)
	if Query.failed(active):
		return active
	if not active:
		return []
	var own: Dictionary = view.units[actor]
	var others: Array = []
	var enemies: Array = []
	for id: String in Query.keys(view.units):
		if id == actor:
			continue
		active = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		others.append(id)
		var hostile: Variant = q.hostile(view, actor, id) if opts.get("hostileOnly", true) else true
		if Query.failed(hostile):
			return hostile
		if hostile:
			enemies.append(id)
	var move_data := Moves.build(ctx, agent, opts, enemies, others)
	if Query.failed(move_data):
		return move_data
	var candidates: Array = []
	for move: Variant in [null] + move_data.moves:
		var state := view
		if move != null:
			var path: Variant = q.path_to(view, actor, move)
			if Query.failed(path):
				return path
			if path == null:
				continue
			var cmd := {"kind": "move", "actor": actor, "path": path}
			var preview: Variant = q.preview_command(view, cmd)
			if Query.failed(preview):
				return preview
			if Query.failed(preview.result):
				return preview.result
			if not preview.result.ok:
				continue
			state = preview.state
			candidates.append({"cmd": cmd})
		var actions: Variant = _actions(q, state, agent, move, enemies, opts)
		if Query.failed(actions):
			return actions
		candidates.append_array(actions)
	var filtered: Variant = _filter_moves(ctx, actor, candidates, move_data.roleKeys)
	if Query.failed(filtered):
		return filtered
	candidates = filtered
	if actor not in Query.runtime(view).get("waitUsed", []):
		candidates.append({"cmd": {"kind": "wait", "actor": actor}})
	candidates.append({"cmd": {"kind": "end", "actor": actor}})
	var mobile: Variant = Intent.mobile(q, view, actor)
	if Query.failed(mobile):
		return mobile
	if mobile:
		var exits: Variant = q.retreat_cells_for(view, own.owner)
		if Query.failed(exits):
			return exits
		if Objectives.distance_to(q, own.pos, exits) == 0:
			candidates.append({"cmd": {"kind": "retreat", "actor": actor}})
	var commander: Variant = q.commander_of(view, actor)
	if Query.failed(commander):
		return commander
	if commander != null:
		candidates.append({"cmd": {"kind": "eject", "actor": actor}})
	return candidates


static func _actions(q: Variant, state: Dictionary, agent: Dictionary, move: Variant, enemies: Array, opts: Dictionary) -> Variant:
	var actor: String = agent.unit
	var ids: Variant = q.abilities_of(state, actor)
	if Query.failed(ids):
		return ids
	var abilities: Array = ids.duplicate()
	abilities.sort_custom(Query.utf16_less)
	var candidates: Array = []
	for ability: String in abilities:
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		var support := Support.is_support(def)
		if (opts.get("supportOnly", false) and not support) or (support and Support.support_used(agent, state.round, ability)):
			continue
		if def.mode not in ["activated", "sustained"] or (def.mode == "sustained" and ability in state.units[actor].sustained):
			continue
		var targets: Variant = _targets(q, state, actor, def, enemies, opts.get("hostileOnly", true))
		if Query.failed(targets):
			return targets
		for target: Dictionary in targets:
			var check: Variant = q.check_ability(state, actor, ability, target)
			if Query.failed(check):
				return check
			if check == null:
				var candidate: Dictionary = {"move": move.duplicate()} if move != null else {}
				candidate["cmd"] = {"kind": "useAbility", "actor": actor, "ability": ability, "target": target}
				candidates.append(candidate)
	return candidates


static func _targets(q: Variant, state: Dictionary, actor: String, def: Dictionary, enemies: Array, hostile_only: bool) -> Variant:
	var kind: String = def.target.kind
	if kind == "self":
		return [{"unit": actor}]
	if kind in ["cell", "ball", "line", "cone"]:
		return _cell_targets(q, state, actor, def, enemies)
	var targets: Array = []
	if kind not in ["unit", "part"]:
		return targets
	for id: String in Query.keys(state.units):
		var active: Variant = q.is_active(state, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var hostile: Variant = q.hostile(state, actor, id) if hostile_only else false
		if Query.failed(hostile):
			return hostile
		if hostile_only and not hostile and def.target.friendly == "no":
			continue
		if kind == "unit":
			targets.append({"unit": id})
		if def.get("partAim", {}).get("allowed", false):
			if not hostile_only:
				hostile = q.hostile(state, actor, id)
				if Query.failed(hostile):
					return hostile
			var aimed: Variant = _part_targets(q, state, id, def, hostile)
			if Query.failed(aimed):
				return aimed
			targets.append_array(aimed)
	return targets


static func _cell_targets(q: Variant, state: Dictionary, actor: String, def: Dictionary, enemies: Array) -> Variant:
	var ids := enemies.duplicate()
	if def.target.kind != "cell" and def.target.friendly != "no":
		for id: String in Query.keys(state.units):
			var active: Variant = q.is_active(state, id)
			if Query.failed(active):
				return active
			if not active:
				continue
			var hostile: Variant = q.hostile(state, actor, id)
			if Query.failed(hostile):
				return hostile
			if not hostile:
				ids.append(id)
	var targets: Array = []
	var seen: Dictionary = {}
	for id: String in ids:
		var cell: Dictionary = state.units[id].pos
		var key := Ids.cell_key(cell.x, cell.y)
		if not seen.has(key):
			targets.append({"cell": cell.duplicate()})
			seen[key] = true
	return targets


static func _part_targets(q: Variant, state: Dictionary, id: String, def: Dictionary, hostile: bool) -> Variant:
	var lethal: Variant = Score.lethal_parts(q, state, id) if hostile else []
	if Query.failed(lethal):
		return lethal
	var defs: Variant = q.part_defs(state, id)
	if Query.failed(defs):
		return defs
	var targets: Array = []
	var pref: Array = def.ai.get("targetPref", {}).get("parts", [])
	for part: Dictionary in defs:
		if state.units[id].parts.get(part.id, {}).get("broken", false):
			continue
		if lethal.any(func(core: Dictionary) -> bool: return core.id == part.id) or pref.any(func(f: String) -> bool: return f in part.functions):
			targets.append({"unit": id, "part": part.id})
	return targets


static func _filter_moves(ctx: Dictionary, actor: String, candidates: Array, role_keys: Dictionary) -> Variant:
	var pos: Dictionary = ctx.view.units[actor].pos
	var ready: Dictionary = {}
	for c: Dictionary in candidates:
		if c.cmd.kind != "useAbility":
			continue
		var attack: Variant = Moves.is_attack(ctx.q, ctx.view, actor, c.cmd.ability)
		if Query.failed(attack):
			return attack
		if attack:
			var cell: Dictionary = c.get("move", pos)
			ready[Ids.cell_key(cell.x, cell.y)] = true
	if ready.is_empty():
		return candidates
	var filtered: Array = []
	for c: Dictionary in candidates:
		if c.cmd.kind == "move":
			var dest: Dictionary = c.cmd.path.back() if not c.cmd.path.is_empty() else pos
			var key := Ids.cell_key(dest.x, dest.y)
			if not ready.has(key) and not role_keys.has(key):
				var value: Variant = Objectives.objective_move_value(ctx, actor, pos, dest)
				if Query.failed(value):
					return value
				if value <= 0:
					continue
		filtered.append(c)
	return filtered


static func stationary_support(ctx: Dictionary, agent: Dictionary) -> Variant:
	var candidates: Variant = propose_tactical(ctx, agent, {"maxMoves": 0, "supportOnly": true})
	if Query.failed(candidates):
		return candidates
	var support: Array = []
	for c: Dictionary in candidates:
		if not c.has("move") and c.cmd.kind == "useAbility":
			var score: Variant = Score.score_candidate(ctx, agent, c)
			if Query.failed(score):
				return score
			if score > 0:
				support.append(c)
	return support
