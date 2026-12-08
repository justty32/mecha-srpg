extends RefCounted
const Result = preload("res://game/core/result.gd")
const Places = preload("res://game/ops/world/places.gd")

static func physical_condition(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	for component in s.inventory.components:
		if component.id != id: continue
		var d: Dictionary = ctx.db.require_def("component", component.def)
		if not Result.is_ok(d): return d
		var hp: Variant = d.value.get("hp")
		if hp == null and d.value.has("layersAdd"):
			hp = 0.0
			for l in d.value.layersAdd: hp += l.layer.hp
		return Result.success(1 if not component.has("layerHp") or not hp else float(component.layerHp) / hp)
	var mech: Variant = s.mechs.get(id)
	if mech == null: return Result.success(1)
	var f: Dictionary = ctx.db.require_def("frame", mech.frame)
	if not Result.is_ok(f): return f
	var body: Dictionary = ctx.db.require_def("bodyplan", f.value.bodyPlan)
	if not Result.is_ok(body): return body
	var maximum := 0.0; var current := 0.0
	for p in body.value.parts:
		for l in p.layers: maximum += l.hp
	var keys: Array = mech.parts.keys(); keys.sort()
	for p in keys:
		for l in mech.parts[p].layers: current += maxf(0, l.hp)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	return Result.success((current / maximum if maximum != 0 else 1) * rules.value.market.frameReadiness)
