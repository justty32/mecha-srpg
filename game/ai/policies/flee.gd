extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Intent = preload("res://game/ai/intent.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Danger = preload("res://game/ai/danger.gd")
const DEFAULTS := {"fleeRetreat": 100, "fleeDistance": 1, "dangerK": 0.05, "fleeExitDistance": 4}

static func policy() -> Dictionary:
	return {"id": "flee", "band": 1, "propose": propose, "score": score}


static func propose(ctx: Dictionary, agent: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var unit := Query.unit(view, agent.unit)
	if unit.is_empty():
		return []
	var mobile: Variant = Intent.mobile(q, view, agent.unit)
	if Query.failed(mobile):
		return mobile
	if not mobile:
		return []
	var exits: Variant = q.retreat_cells_for(view, unit.owner)
	if Query.failed(exits):
		return exits
	var candidates: Array = []
	if Objectives.distance_to(q, unit.pos, exits) == 0:
		candidates.append({"cmd": {"kind": "retreat", "actor": agent.unit}})
	var paths: Variant = Query.mobile_candidates(q, view, agent.unit)
	if Query.failed(paths):
		return paths
	return candidates + paths


static func score(ctx: Dictionary, agent: Dictionary, c: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var unit := Query.unit(view, agent.unit)
	if c.cmd.kind not in ["move", "retreat"]:
		return 0.0
	if unit.is_empty():
		return -INF
	var p := DEFAULTS.merged(ctx.params, true)
	if c.cmd.kind == "retreat":
		var retreats: Variant = q.retreat_cells_for(view, unit.owner)
		if Query.failed(retreats):
			return retreats
		return p.fleeRetreat if Objectives.distance_to(q, unit.pos, retreats) == 0 else -INF
	var from: Dictionary = unit.pos
	var to: Dictionary = c.cmd.path.back() if not c.cmd.path.is_empty() else from
	var enemies: Array = []
	for id: String in Query.keys(view.units):
		if id == agent.unit:
			continue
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
	var exits: Variant = q.retreat_cells_for(view, unit.owner)
	if Query.failed(exits):
		return exits
	var escape := Objectives.distance_to(q, to, enemies) - Objectives.distance_to(q, from, enemies) if not enemies.is_empty() else 0.0
	var exit_progress := Objectives.distance_to(q, from, exits) - Objectives.distance_to(q, to, exits) if not exits.is_empty() else 0.0
	return escape * p.fleeDistance - p.dangerK * (Danger.danger_at(ctx.danger, to) - Danger.danger_at(ctx.danger, from)) + exit_progress * p.fleeExitDistance
