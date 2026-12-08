extends RefCounted

const State = preload("res://game/rules/state.gd")
const Result = preload("res://game/core/result.gd")
const Ability = preload("res://game/rules/ability.gd")

static func check_target(ctx: Dictionary, u: Dictionary, a: Dictionary, target: Dictionary, selected: Variant, self_subject: Dictionary, target_subject: Variant) -> Variant:
	var cell: Variant = ctx.s.units[selected].pos if selected != null else target.get("cell")
	if cell == null or not State.in_bounds(ctx.s, cell):
		return {"code": "bad-target"}
	if a.target.kind in ["unit", "part"] and selected == null:
		if target.has("part") or a.packets.is_empty():
			return {"code": "bad-target"}
		var terrain := State.terrain_at(ctx, cell)
		if State.failed(terrain):
			return terrain
		if not terrain.has("destructible"):
			return {"code": "bad-target"}
	if a.target.kind == "self" and target.has("unit") and target.unit != u.id:
		return {"code": "bad-target"}
	if selected != null and target.has("cell") and State.distance(cell, target.cell) != 0:
		return {"code": "bad-target"}
	if selected != null and selected != u.id and not a.packets.is_empty():
		var terrain := State.terrain_at(ctx, cell)
		if State.failed(terrain):
			return terrain
		if terrain.cover >= 100:
			return {"code": "bad-target", "detail": "fully-covered"}
	if selected != null and a.target.kind != "self" and a.target.friendly in ["no", "only"]:
		var hostile: Variant = State.hostile(ctx, u.id, selected)
		if State.failed(hostile):
			return hostile
		if hostile != (a.target.friendly == "no"):
			return {"code": "bad-target"}
	var distance := State.distance(u.pos, cell)
	var minimum := State.eval_num(ctx, a.target.range.min, self_subject, target_subject)
	if not Result.is_ok(minimum):
		return minimum
	if distance < minimum.value:
		return {"code": "out-of-range"}
	var maximum := State.eval_num(ctx, a.target.range.max, self_subject, target_subject)
	if not Result.is_ok(maximum):
		return maximum
	if distance > maximum.value:
		return {"code": "out-of-range"}
	if a.target.los:
		var visible: Variant = Ability.los(ctx, u.pos, cell)
		if State.failed(visible):
			return visible
		if not visible:
			return {"code": "no-los"}
	if a.target.kind == "part" and not target.has("part") and not target.has("cell"):
		return {"code": "bad-part"}
	if target.has("part"):
		var part: Variant = ctx.s.units[selected].parts.get(target.part) if selected != null else null
		if selected == null or not a.get("partAim", {}).get("allowed", false) or part == null or part.broken:
			return {"code": "bad-part"}
	return null
