extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Score = preload("res://game/ai/score.gd")
const Tactical = preload("res://game/ai/policies/tactical.gd")
const DEFAULTS := {"leash": 3, "swarmReturn": 1}

static func policy() -> Dictionary:
	return {"id": "swarm", "propose": propose, "score": score}


static func _parent_of(ctx: Dictionary, agent: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var own := Query.unit(view, agent.unit)
	if own.is_empty():
		return null
	var friends: Array = []
	for id: String in Query.keys(view.units):
		if id == agent.unit or view.units[id].owner != own.owner:
			continue
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if active:
			friends.append(id)
	if ctx.assignment != null and ctx.assignment.get("intentMode") == "gather" and ctx.assignment.get("protect") in friends:
		return ctx.assignment.protect
	if agent.memory.get("parent") in friends:
		return agent.memory.parent
	var spawners: Array = []
	for id: String in friends:
		var tags: Variant = q.unit_tags(view, id)
		if Query.failed(tags):
			return tags
		if "spawner" in tags:
			spawners.append(id)
	var pool := spawners if not spawners.is_empty() else friends
	var best: Variant = null
	var distance := INF
	for id: String in pool:
		var d: float = q.distance(own.pos, view.units[id].pos)
		if d < distance:
			distance = d
			best = id
	return best


static func propose(ctx: Dictionary, agent: Dictionary) -> Variant:
	var parent: Variant = _parent_of(ctx, agent)
	if Query.failed(parent):
		return parent
	if parent == null:
		return Tactical.propose_tactical(ctx, agent)
	var home: Dictionary = ctx.view.units[parent].pos
	var distance: float = ctx.q.distance(home, ctx.view.units[agent.unit].pos)
	var leash: float = ctx.params.get("leash", DEFAULTS.leash)
	if distance <= leash:
		return Tactical.propose_tactical(ctx, agent, {"allowMove": func(cell: Dictionary) -> bool: return ctx.q.distance(cell, home) <= leash})
	var support: Variant = Tactical.stationary_support(ctx, agent)
	if Query.failed(support):
		return support
	var moves: Variant = Query.mobile_candidates(ctx.q, ctx.view, agent.unit, func(cell: Dictionary) -> bool: return ctx.q.distance(cell, home) < distance)
	if Query.failed(moves):
		return moves
	return support + moves


static func score(ctx: Dictionary, agent: Dictionary, c: Dictionary) -> Variant:
	var parent: Variant = _parent_of(ctx, agent)
	if Query.failed(parent):
		return parent
	if parent != null and c.cmd.kind == "move":
		var home: Dictionary = ctx.view.units[parent].pos
		var pos: Dictionary = ctx.view.units[agent.unit].pos
		if ctx.q.distance(pos, home) > ctx.params.get("leash", DEFAULTS.leash):
			var dest: Dictionary = c.cmd.path.back() if not c.cmd.path.is_empty() else pos
			return float(ctx.params.get("swarmReturn", DEFAULTS.swarmReturn)) / (1.0 + ctx.q.distance(dest, home))
	return Score.score_candidate(ctx, agent, c)
