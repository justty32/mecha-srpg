extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Result = preload("res://game/core/result.gd")
const JsNumber = preload("res://game/core/js_number.gd")
const Registry = preload("res://game/content/registry.gd")

static func stat_value(base: float, contribs: Array, key: String) -> Variant:
	var relevant := []
	var number := base
	var sum := 0.0
	var product := 1.0
	for contrib: Dictionary in contribs:
		if contrib.path != key:
			continue
		if not (contrib.value is int or contrib.value is float):
			return Result.failure("貢獻值尚未求值")
		relevant.append(contrib)
		match contrib.op:
			"set": number = contrib.value
			"add": sum += float(contrib.value)
			"mul": product *= float(contrib.value)
	number = (number + sum) * product
	for contrib: Dictionary in relevant:
		match contrib.op:
			"min": number = minf(number, contrib.value)
			"max": number = maxf(number, contrib.value)
	return number

static func container(ctx: Dictionary, owner: Dictionary) -> Dictionary:
	return State.person(ctx, owner.person) if owner.has("person") else State.unit(ctx, owner.unit)

static func _changed(ctx: Dictionary, owner: Dictionary, path: String) -> Variant:
	if path.begins_with("self.pools.") and (path.ends_with(".max") or path.ends_with(".regen")):
		var key := path.substr(11, path.rfind(".") - 11)
		if not key.is_empty():
			var script: Variant = ModuleCache.resolve_module("pools")
			return script.recompute_pool(ctx, owner, key)
	return null

static func add_contrib(ctx: Dictionary, owner: Dictionary, c: Dictionary) -> Variant:
	var value := State.eval_num(ctx, c.value, owner)
	if not Result.is_ok(value):
		return value
	var state := container(ctx, owner)
	if State.failed(state):
		return state
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var id: String = "c" + JsNumber.format_number(runtime.nextContrib)
	runtime["nextContrib"] = float(runtime.nextContrib) + 1.0
	var contribution := c.duplicate()
	contribution["value"] = value.value
	contribution["id"] = id
	state.contribs.append(contribution)
	var changed: Variant = _changed(ctx, owner, c.path)
	return changed if State.failed(changed) else id

static func remove_contrib(ctx: Dictionary, owner: Dictionary, id: String) -> Variant:
	var state := container(ctx, owner)
	if State.failed(state):
		return state
	for index: int in range(state.contribs.size()):
		if state.contribs[index].id == id:
			var contribution: Dictionary = state.contribs.pop_at(index)
			var changed: Variant = _changed(ctx, owner, contribution.path)
			return changed if State.failed(changed) else true
	return false

static func remove_contribs_by_source(ctx: Dictionary, owner: Dictionary, source: String) -> Variant:
	var state := container(ctx, owner)
	if State.failed(state):
		return state
	var ids := []
	for contribution: Dictionary in state.contribs:
		if contribution.source == source:
			ids.append(contribution.id)
	for id: String in ids:
		var removed: Variant = remove_contrib(ctx, owner, id)
		if State.failed(removed):
			return removed
	return ids

static func person_attr(ctx: Dictionary, person_id: String, attr: String) -> Variant:
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	return stat_value(p.attrsBase.get(attr, 0), p.contribs, "self.attrs." + attr)

static func unit_attr(ctx: Dictionary, unit_id: String, attr: String) -> Variant:
	var frame := State.frame_view(ctx, unit_id)
	if State.failed(frame):
		return frame
	return stat_value(frame.baseAttrs.get(attr, 0), ctx.s.units[unit_id].contribs, "self.attrs." + attr)

static func role_attr(ctx: Dictionary, subject: Dictionary, role: String) -> Variant:
	var attr: Variant = Registry.attr_by_role(ctx.db.registries, role)
	if attr == null:
		return 0
	var uid: Variant = subject.get("unit")
	var person_value: Variant = 0
	if subject.has("person"):
		var p := State.person(ctx, subject.person)
		if State.failed(p):
			return p
		if uid == null:
			uid = p.get("seat", {}).get("mech")
		person_value = person_attr(ctx, subject.person, attr)
		if State.failed(person_value):
			return person_value
	if uid == null:
		return person_value
	var u := State.unit(ctx, uid)
	if State.failed(u):
		return u
	if role == "accuracy" and not subject.has("person") and u.controlMode == "scripted":
		var frame := State.frame_view(ctx, uid)
		if State.failed(frame):
			return frame
		if not frame.baseAttrs.has(attr):
			var accuracy: Variant = ctx.s.rt.get("scriptedAccuracyBase", ctx.db.rules.constants.get("scriptedAccuracyBase", 0))
			return stat_value(accuracy, u.contribs, "self.attrs." + attr)
	var unit_value: Variant = unit_attr(ctx, uid, attr)
	return unit_value if State.failed(unit_value) else float(person_value) + float(unit_value)

