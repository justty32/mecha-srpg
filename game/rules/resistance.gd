extends RefCounted

const State = preload("res://game/rules/state.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Definitions = preload("res://game/core/definitions.gd")
const Result = preload("res://game/core/result.gd")
const RESIST_TARGET_TAG = "kaiju"
const CONVENTIONAL_TAG = "conventional-arms"
const OUTER_LAYER_TAG = "outer"

static func weapon_essence(ctx: Dictionary, actor: Variant, ability_id: Variant) -> Variant:
	var ability := {}
	if ability_id != null:
		ability = State.require_def(ctx, "ability", ability_id)
		if State.failed(ability):
			return ability
	if CONVENTIONAL_TAG in ability.get("tags", []):
		return null
	if actor != null:
		var tags: Variant = State.unit_tags(ctx, actor)
		if State.failed(tags):
			return tags
		if CONVENTIONAL_TAG in tags:
			return null
	if ability.has("essence"):
		return ability.essence
	if actor != null:
		var frame := State.frame_view(ctx, actor)
		return frame if State.failed(frame) else frame.grade
	return null

static func conventional_factor(ctx: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var factor: Variant = runtime.get("conventionalFactor")
	return State.constant(ctx, "conventionalFactor") if factor == null else factor

static func resistance(ctx: Dictionary, actor: Variant, ability_id: Variant, target: String) -> Variant:
	var tags: Variant = State.unit_tags(ctx, target)
	if State.failed(tags):
		return tags
	if RESIST_TARGET_TAG not in tags or (actor == null and ability_id == null):
		return null
	var essence: Variant = weapon_essence(ctx, actor, ability_id)
	if State.failed(essence):
		return essence
	if essence == null:
		var factor: Variant = conventional_factor(ctx)
		if State.failed(factor):
			return factor
		var outer := []
		for layer: Dictionary in ctx.db.registries["layer-types"].values():
			if OUTER_LAYER_TAG in layer.get("tags", []):
				outer.append(layer.id)
		outer.sort()
		return {"factor": factor, "reach": outer}
	var frame := State.frame_view(ctx, target)
	if State.failed(frame):
		return frame
	var gap := Definitions.GRADES.find(frame.grade) - Definitions.GRADES.find(essence)
	if gap > 0:
		var per_grade: Variant = State.constant(ctx, "resistancePerGrade")
		if State.failed(per_grade):
			return per_grade
		return {"factor": pow(per_grade, gap)}
	return {"factor": 1}

static func attack_kind(ctx: Dictionary, actor: String, ability_id: String) -> Variant:
	var ability := State.require_def(ctx, "ability", ability_id)
	if State.failed(ability):
		return ability
	for kind: String in ["melee", "ranged"]:
		if kind in ability.tags:
			return kind
	var distance := State.eval_num(ctx, ability.target.range.max, {"unit": actor})
	if not Result.is_ok(distance):
		return distance
	var maximum: Variant = State.constant(ctx, "meleeRangeMax")
	if State.failed(maximum):
		return maximum
	return "melee" if distance.value <= maximum else "ranged"

static func damage_bonus(ctx: Dictionary, actor: String, ability_id: String, person_id: Variant = null) -> Variant:
	var kind: Variant = attack_kind(ctx, actor, ability_id)
	if State.failed(kind):
		return kind
	var key := "self.damage.%s" % kind
	var u := State.unit(ctx, actor)
	if State.failed(u):
		return u
	var mech: Variant = Contribs.stat_value(1, u.contribs, key)
	if State.failed(mech) or person_id == null:
		return mech
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	var person_bonus: Variant = Contribs.stat_value(1, p.contribs, key)
	return person_bonus if State.failed(person_bonus) else float(mech) * float(person_bonus)
