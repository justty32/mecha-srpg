extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Danger = preload("res://game/ai/danger.gd")
const Score = preload("res://game/ai/score.gd")
const Tactical = preload("res://game/ai/policies/tactical.gd")
const DEFAULTS := {"rearDistance": 1, "rearCohesion": 0.2, "rearDanger": 0.05}

static func policy() -> Dictionary:
	return {"id": "regroup", "band": 1, "propose": propose, "score": score}


static func propose(ctx: Dictionary, agent: Dictionary) -> Variant:
	var support: Variant = Tactical.stationary_support(ctx, agent)
	if Query.failed(support):
		return support
	var moves: Variant = Query.mobile_candidates(ctx.q, ctx.view, agent.unit)
	if Query.failed(moves):
		return moves
	return support + moves


static func score(ctx: Dictionary, agent: Dictionary, c: Dictionary) -> Variant:
	if c.cmd.kind != "move":
		return Score.score_candidate(ctx, agent, c)
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var p := DEFAULTS.merged(ctx.params, true)
	var from: Dictionary = view.units[agent.unit].pos
	var to: Dictionary = c.cmd.path.back() if not c.cmd.path.is_empty() else from
	var enemies: Array = []
	var friends: Array = []
	for id: String in Query.keys(view.units):
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		var hostile: Variant = q.hostile(view, agent.unit, id)
		if Query.failed(hostile):
			return hostile
		if hostile:
			enemies.append(view.units[id].pos)
		elif id != agent.unit:
			friends.append({"id": id, "pos": view.units[id].pos})
	if enemies.is_empty():
		return 0.0
	var rear: Variant = null
	var farthest := -INF
	var rear_id := ""
	for friend: Dictionary in friends:
		var distance := Objectives.distance_to(q, friend.pos, enemies)
		if distance > farthest or (distance == farthest and Query.locale_less(friend.id, rear_id)):
			farthest = distance
			rear = friend.pos
			rear_id = friend.id
	return p.rearDistance * (Objectives.distance_to(q, to, enemies) - Objectives.distance_to(q, from, enemies)) \
		+ (p.rearCohesion * (q.distance(from, rear) - q.distance(to, rear)) if rear != null else 0.0) \
		- p.rearDanger * (Danger.danger_at(ctx.danger, to) - Danger.danger_at(ctx.danger, from))
