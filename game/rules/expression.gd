extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const Result = preload("res://game/core/result.gd")
const Num = preload("res://game/core/numexpr.gd")
const Definitions = preload("res://game/core/definitions.gd")

static func _state() -> Variant:
	return ModuleCache.resolve_module("state")

static func eval_ctx_for(ctx: Dictionary, self_subject: Dictionary, target: Variant = null) -> Dictionary:
	return {"ref": _resolve_ref.bind(ctx, self_subject, target), "hasTag": _has_tag.bind(ctx, self_subject)}

static func _has_tag(tag: String, ctx: Dictionary, subject: Dictionary) -> bool:
	var tags: Variant = []
	if subject.has("person"):
		tags = _state().person_tags(ctx, subject.person)
	elif subject.has("unit"):
		tags = _state().unit_tags(ctx, subject.unit)
	if _state().failed(tags):
		if ctx.has("_evalErrors"):
			ctx["_evalErrors"].append(tags)
		return false
	return tag in tags

static func eval_num(ctx: Dictionary, expression: Variant, subject: Dictionary, target: Variant = null) -> Dictionary:
	var isolated := ctx.duplicate()
	isolated["_evalErrors"] = []
	var result := Num.eval_num(expression, eval_ctx_for(isolated, subject, target))
	if not isolated["_evalErrors"].is_empty():
		return isolated["_evalErrors"][0]
	return result

static func _resolve_ref(path: String, ctx: Dictionary, self_subject: Dictionary, target: Variant) -> Variant:
	match path:
		"battle.round":
			return ctx.s.round
		"battle.light":
			var runtime: Dictionary = _state().rt(ctx.s)
			return runtime if _state().failed(runtime) else runtime.get("globals", {}).get("light", 0)
		"battle.tide":
			var runtime: Dictionary = _state().rt(ctx.s)
			if _state().failed(runtime):
				return runtime
			var round_only := func(global_path: String) -> Variant:
				return ctx.s.round if global_path == "battle.round" else Result.failure("不支援路徑：" + global_path)
			return Num.eval_num(runtime.get("globals", {}).get("tide", 0), {"ref": round_only})
	var keys := path.split(".")
	var subject: Variant = self_subject if keys[0] == "self" else target if keys[0] == "target" else null
	if subject == null or keys.size() < 2 or keys.size() > 4:
		return Result.failure("不支援路徑：" + path)
	var p := {}
	if subject.has("person"):
		p = _state().person(ctx, subject.person)
		if _state().failed(p):
			return p
	var uid: Variant = subject.get("unit", p.get("seat", {}).get("mech"))
	if keys[1] == "attrs" and keys.size() == 3:
		var contribs: Variant = ModuleCache.resolve_module("contribs")
		return contribs.person_attr(ctx, p.id, keys[2]) if not p.is_empty() else contribs.unit_attr(ctx, uid, keys[2]) if uid != null else 0
	if keys[1] == "pools" and keys.size() == 4 and keys[3] in ["cur", "max", "regen"]:
		var pool: Variant = p.get("pools", {}).get(keys[2])
		if pool == null and uid != null:
			var u: Variant = _state().unit(ctx, uid)
			if _state().failed(u):
				return u
			pool = u.pools.get(keys[2])
		if pool != null:
			return pool[keys[3]]
	if keys[1] == "grade" and keys.size() == 2 and uid != null:
		var frame: Variant = _state().frame_view(ctx, uid)
		return frame if _state().failed(frame) else Definitions.GRADES.find(frame.grade)
	if keys[1] == "resonance" and keys.size() == 2 and uid != null:
		var commander: Variant = _state().commander_of(ctx, uid)
		if _state().failed(commander):
			return commander
		if commander == null:
			return 0
		var commander_state: Variant = _state().person(ctx, commander)
		return commander_state if _state().failed(commander_state) else commander_state.will.resonance.get(ctx.s.units[uid].frame, 0)
	return Result.failure("不支援路徑：" + path)
static func eval_cond(ctx: Dictionary, expression: Variant, subject: Dictionary, target: Variant = null) -> Dictionary:
	var isolated := ctx.duplicate()
	isolated["_evalErrors"] = []
	var result := Num.eval_cond(expression, eval_ctx_for(isolated, subject, target))
	if not isolated["_evalErrors"].is_empty():
		return isolated["_evalErrors"][0]
	return result
