extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Score = preload("res://game/ai/score.gd")
const Tactical = preload("res://game/ai/policies/tactical.gd")

static func policy() -> Dictionary:
	return {"id": "sentinel", "propose": propose, "score": score}


static func propose(ctx: Dictionary, agent: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var pos: Variant = Query.unit(view, agent.unit).get("pos")
	if pos == null:
		return []
	var old: Variant = agent.memory.get("home")
	var anchor: Dictionary = old if Objectives.is_cell(old) else pos
	var home: Dictionary = ctx.assignment.get("hold", anchor) if ctx.assignment != null else anchor
	var distance: float = q.distance(pos, home)
	var candidates: Variant
	if distance == 0:
		candidates = Tactical.propose_tactical(ctx, agent, {"maxMoves": 0})
		if Query.failed(candidates):
			return candidates
		candidates = candidates.filter(func(c: Dictionary) -> bool: return c.cmd.kind in ["useAbility", "end"])
	else:
		var support: Variant = Tactical.stationary_support(ctx, agent)
		if Query.failed(support):
			return support
		var moves: Variant = Query.mobile_candidates(q, view, agent.unit, func(cell: Dictionary) -> bool: return q.distance(cell, home) < distance)
		if Query.failed(moves):
			return moves
		candidates = support + moves
	if not Objectives.is_cell(old):
		agent.memory["home"] = pos.duplicate()
	return candidates


static func score(ctx: Dictionary, agent: Dictionary, c: Dictionary) -> Variant:
	var pos: Variant = Query.unit(ctx.view, agent.unit).get("pos")
	var old: Variant = agent.memory.get("home")
	var home: Variant = old if Objectives.is_cell(old) else pos
	if ctx.assignment != null:
		home = ctx.assignment.get("hold", home)
	if c.cmd.kind == "move" and pos != null and home != null and ctx.q.distance(pos, home) > 0:
		var dest: Dictionary = c.cmd.path.back() if not c.cmd.path.is_empty() else pos
		return 1.0 / (1.0 + ctx.q.distance(dest, home))
	return Score.score_candidate(ctx, agent, c)
