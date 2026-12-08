extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Num = preload("res://game/core/numexpr.gd")
const Cond = preload("res://game/ops/content/cond.gd")

static func apply(s: Dictionary, ctx: Dictionary, input: Dictionary, scope: Dictionary) -> Dictionary:
	var items: Dictionary = s.roster.persons if input.target == "person" else s.mechs
	if not items.has(input.id): return Result.failure("缺少營運實體：%s" % input.id)
	var target: Dictionary = items[input.id]; var ref: Dictionary = {"effect": input.effect} if input.effect is String else input.effect
	var d: Dictionary = ctx.db.require_def("effect", ref.effect)
	if not Result.is_ok(d): return d
	var def: Dictionary = d.value
	if def.scope != input.target: return Result.failure("效果 %s scope 不符合 %s" % [def.id, input.target])
	if ref.has("chance"):
		var probability := Cond.eval_ops_num(s, ctx, ref.chance, scope)
		if not Result.is_ok(probability): return probability
		if not Rng.chance(s.rng, probability.value): return Result.success(null)
	var params: Dictionary = {}; var keys: Array = ref.get("params", {}).keys(); keys.sort()
	for key in keys:
		var value := Cond.eval_ops_num(s, ctx, ref.params[key], scope)
		if not Result.is_ok(value): return value
		params[key] = value.value
	var attrs: Dictionary
	if target.has("attrsBase"): attrs = target.attrsBase
	else:
		var frame: Dictionary = ctx.db.require_def("frame", target.frame)
		if not Result.is_ok(frame): return frame
		attrs = frame.value.baseAttrs
	var td: Dictionary = ctx.db.require_def("person" if target.has("attrsBase") else "frame", target.def if target.has("attrsBase") else target.frame)
	if not Result.is_ok(td): return td
	var ev := {"ref": Num.object_refs({"self": {"attrs": attrs, "pools": target.pools}, "params": params}), "hasTag": func(tag: String) -> bool: return tag in td.value.tags}
	var duration := Result.success(null) if def.clock.kind in ["permanent", "whileSource"] else Num.eval_num(def.clock.get("n", 0), ev)
	if not Result.is_ok(duration): return duration
	var mag := Num.eval_num(def.get("magnitude", 1), ev)
	if not Result.is_ok(mag): return mag
	var existing: Variant = null
	for e in target.effects:
		if e.effect == def.id: existing = e; break
	if existing != null and def.stack.policy == "ignore": return Result.success(null)
	if existing != null and def.stack.policy != "separate":
		match def.stack.policy:
			"refresh": existing["remaining"] = duration.value; existing["magnitude"] = mag.value
			"stack": existing["stacks"] = minf(def.stack.get("max", 9007199254740991), existing.stacks + 1); existing["remaining"] = duration.value
			_:
				if def.stack.mergeOp == "sumDur": existing["remaining"] = null if existing.remaining == null or duration.value == null else existing.remaining + duration.value
				else: existing["magnitude"] = maxf(existing.magnitude, mag.value) if def.stack.mergeOp == "maxMag" else existing.magnitude + mag.value
		return Result.success(null)
	s["effectCounter"] += 1; var uid: int = s.effectCounter
	var effect := {"uid": uid, "effect": def.id, "source": input.get("source", input.id), "scope": def.scope, "owner": {"person": input.id} if input.target == "person" else {"unit": input.id}, "remaining": duration.value, "magnitude": mag.value, "stacks": 1, "contribIds": []}
	if not params.is_empty(): effect["params"] = params
	for i in def.contribs.size():
		var id := "ops-effect-%s-%s" % [uid, i]
		var cloned := Clone.clone_value(def.contribs[i])
		if not Result.is_ok(cloned): return cloned
		var contribution: Dictionary = cloned.value
		var value := Num.eval_num(contribution.value, ev)
		if not Result.is_ok(value): return value
		contribution["id"] = id; contribution["source"] = effect.source; contribution["value"] = value.value
		target.contribs.append(contribution); effect.contribIds.append(id)
	target.effects.append(effect)
	return Result.success(null)
