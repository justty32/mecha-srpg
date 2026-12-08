extends RefCounted

const Values = preload("res://game/ai/score_math.gd")
const Preview = preload("res://game/ai/score_preview.gd")
const Ability = preload("res://game/ai/score_ability.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Danger = preload("res://game/ai/danger.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const TACTICS := ["attack", "attackArea", "disable", "heal", "buff", "debuff", "escape", "protect", "capture", "scout"]

static func tactic_weights(q: Variant, s: Dictionary, actor: String, ability: String) -> Dictionary:
	return Values.tactic_weights(q, s, actor, ability)


static func lethal_parts(q: Variant, s: Dictionary, id: String) -> Variant:
	return Values.lethal_parts(q, s, id)


static func hp_fraction(q: Variant, s: Dictionary, id: String) -> Variant:
	return Values.hp_fraction(q, s, id)


static func preview_outcome(q: Variant, view: Dictionary, cmd: Dictionary, move: Variant = null, tries: float = Values.DEFAULTS.tries, inspect: Callable = Callable()) -> Dictionary:
	return Preview.preview_outcome(q, view, cmd, move, tries, inspect)


static func target_value(q: Variant, view: Dictionary, target: String, focus: Variant = null, objective: Variant = null) -> Variant:
	return Values.target_value(q, view, target, focus, objective)


static func force_ratio(q: Variant, s: Dictionary, view: Dictionary, slot: String) -> Variant:
	return Values.force_ratio(q, s, view, slot)


static func want(ctx: Dictionary, id: String, target: Variant = null) -> Dictionary:
	return Values.want(ctx, id, target)


static func range_gap(ctx: Dictionary, actor: String, cell: Dictionary) -> Variant:
	return Values.range_gap(ctx, actor, cell)


static func score_candidate(ctx: Dictionary, agent: Dictionary, candidate: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var cmd: Dictionary = candidate.cmd
	var view: Dictionary = ctx.view
	var p := Values.DEFAULTS.merged(ctx.params, true)
	if cmd.kind in ["engagePresence", "interact", "throwDebris"] or not view.units.has(agent.unit):
		return -INF
	var actor: Dictionary = view.units[agent.unit]
	var needs := want(ctx, agent.unit, cmd.get("target", {}).get("unit") if cmd.kind == "useAbility" else null)
	if Query.failed(needs):
		return needs
	match cmd.kind:
		"wait":
			return p.waitScore
		"end":
			return p.endScore
		"retreat":
			return _retreat(ctx, actor, agent.unit, needs)
		"eject":
			var hp: Variant = Values.hp_fraction(q, ctx.s, agent.unit)
			if Query.failed(hp):
				return hp
			return needs.survive * 5 if hp < p.ejectBelow and ctx.assignment != null and ctx.assignment.allowRetreat else 0
	var destination: Dictionary = candidate.get("move", cmd.path.back() if cmd.kind == "move" and not cmd.path.is_empty() else actor.pos)
	var objective_move: Variant = Objectives.objective_move_value(ctx, agent.unit, actor.pos, destination)
	if Query.failed(objective_move):
		return objective_move
	var danger: float = p.dangerK * maxf(0, Danger.danger_at(ctx.danger, destination) - Danger.danger_at(ctx.danger, actor.pos))
	if cmd.kind == "move":
		var targets: Variant = Knowledge.search_cells(ctx, agent)
		if Query.failed(targets):
			return targets
		var gap: Variant = range_gap(ctx, agent.unit, actor.pos)
		if Query.failed(gap):
			return gap
		var next: Variant = range_gap(ctx, agent.unit, destination)
		if Query.failed(next):
			return next
		var progress: float = ctx.params.rangeWeight * (gap - next) if gap != null and next != null else p.reposition * (Objectives.distance_to(q, actor.pos, targets) - Objectives.distance_to(q, destination, targets))
		return progress - danger + objective_move
	return Ability.score_ability(ctx, agent, candidate, {"params": p, "needs": needs, "destination": destination, "objectiveMove": objective_move, "danger": danger})


static func _retreat(ctx: Dictionary, actor: Dictionary, id: String, needs: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var exits: Variant = q.retreat_cells_for(ctx.view, actor.owner)
	if Query.failed(exits):
		return exits
	if Objectives.distance_to(q, actor.pos, exits) != 0:
		return -INF
	var info: Dictionary = ctx.get("objectiveInfo", {})
	if info.is_empty():
		info = Objectives.objective_info(q, ctx.view, ctx.slot)
		if Query.failed(info):
			return info
	for goal: Dictionary in info.exitGoals:
		if goal.friendly and id in goal.units and Objectives.distance_to(q, actor.pos, goal.exits) == 0:
			return maxf(needs.retreat * 10, ctx.params.get("objExit", Objectives.OBJECTIVE_DEFAULTS.objExit) * 10)
	return needs.retreat * 10
