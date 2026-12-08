extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Ability = preload("res://game/rules/ability.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Resistance = preload("res://game/rules/resistance.gd")
const Result = preload("res://game/core/result.gd")

static func aim_info(ctx: Dictionary, actor: String, ability_id: String, target: String, part: Variant = null) -> Variant:
	var ability := State.require_def(ctx, "ability", ability_id)
	if State.failed(ability):
		return ability
	var from := State.unit(ctx, actor)
	if State.failed(from):
		return from
	var to := State.unit(ctx, target)
	if State.failed(to):
		return to
	var frame := State.frame_view(ctx, target)
	if State.failed(frame):
		return frame
	var body := State.require_def(ctx, "bodyplan", frame.bodyPlan)
	if State.failed(body):
		return body
	var body_radius: float = body.get("targetRadius", 1)
	var target_radius := body_radius
	if part != null:
		var parts: Variant = State.part_defs(ctx, target)
		if State.failed(parts):
			return parts
		var definition: Variant = State.find_id(parts, part)
		target_radius = body_radius * 0.35 if definition == null else definition.get("targetRadius", body_radius * 0.35)
	var terrain := State.terrain_at(ctx, to.pos)
	if State.failed(terrain):
		return terrain
	var cover := clampf(float(terrain.cover) / 100.0, 0.0, 1.0)
	var radius := maxf(0.0, target_radius) * sqrt(1.0 - cover)
	var d := State.distance(from.pos, to.pos)
	var dx := float(to.pos.x) - float(from.pos.x)
	var dy := float(to.pos.y) - float(from.pos.y)
	var length := sqrt(dx * dx + dy * dy)
	var motion: Dictionary = to.get("motion", {"dx": 0, "dy": 0})
	var constants: Dictionary = ctx.db.rules.constants
	var movement: Variant = ModuleCache.resolve_module("movement")
	var movable: Variant = movement.can_move(ctx, target)
	if State.failed(movable):
		return movable
	var lateral := 0.0
	if movable and length != 0.0:
		lateral = minf(constants.get("aimMaxLateralSpeed", 1.5), absf(float(motion.dx) * dy / length - float(motion.dy) * dx / length))
	var defender: Variant = State.commander_of(ctx, target)
	if State.failed(defender):
		return defender
	var commander: Variant = Ability.actor_person(ctx, actor, ability_id)
	if State.failed(commander):
		return commander
	var maneuverable: Variant = can_maneuver(ctx, target, from.pos)
	if State.failed(maneuverable):
		return maneuverable
	var maneuver := 0.0
	if maneuverable:
		var attr: Variant = Contribs.role_attr(ctx, Ability._subject(target, defender), "maneuver")
		if State.failed(attr):
			return attr
		maneuver = maxf(0.0, attr)
	var speed := minf(2.0, lateral + maneuver)
	var subject := Ability._subject(actor, commander)
	var accuracy: Variant = Contribs.role_attr(ctx, subject, "accuracy")
	if State.failed(accuracy):
		return accuracy
	var skill := clampf(50.0 / maxf(1.0, accuracy), 0.5, 2.0)
	var aim: Dictionary = ability.get("aim", {})
	var dispersion: float = aim.get("dispersion", constants.get("aimDispersion", 0.08))
	var delay: float = aim.get("trackingDelay", constants.get("aimTrackingDelay", 0.1))
	var projectile_speed := maxf(2.220446049250313e-16, aim.get("projectileSpeed", constants.get("aimProjectileSpeed", 20)))
	var kind: Variant = Resistance.attack_kind(ctx, actor, ability_id)
	if State.failed(kind):
		return kind
	var travel: float = aim.get("windup", constants.get("aimMeleeWindup", 0.8)) if kind == "melee" else d / projectile_speed
	var error := (d * dispersion + speed * (delay + travel)) * skill
	if part != null:
		var penalty := State.eval_num(ctx, ability.get("partAim", {}).get("penalty", 0), subject, {"unit": target})
		if not Result.is_ok(penalty):
			return penalty
		error *= 1.0 + float(penalty.value) / 100.0
	var chance := 100.0
	if ability.target.kind != "self" and ability.target.friendly != "only":
		if radius == 0.0 and error == 0.0:
			chance = 0.0
		elif error > radius:
			chance = 100.0 * pow(radius / error, 2)
	return {"chance": chance, "aim": {"radius": radius, "error": error, "distance": d,
		"lateral": lateral, "maneuver": maneuver, "cover": cover, "skill": skill}}

static func can_maneuver(ctx: Dictionary, id: String, from: Variant = null) -> Variant:
	var movement: Variant = ModuleCache.resolve_module("movement")
	var movable: Variant = movement.can_move(ctx, id)
	if State.failed(movable):
		return movable
	if not movable:
		return false
	var u := State.unit(ctx, id)
	if State.failed(u):
		return u
	var pos: Dictionary = u.pos
	var shot_x := float(pos.x) - float(from.x) if from != null else 0.0
	var shot_y := float(pos.y) - float(from.y) if from != null else 0.0
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if (dx == 0 and dy == 0) or (from != null and dx * shot_y == dy * shot_x):
				continue
			var cost: Variant = movement.step_cost(ctx, id, pos, {"x": float(pos.x) + dx, "y": float(pos.y) + dy})
			if State.failed(cost):
				return cost
			if cost != null:
				return true
	return false
