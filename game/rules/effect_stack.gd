extends RefCounted

const State = preload("res://game/rules/state.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const JsNumber = preload("res://game/core/js_number.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")

const UNIT_SCOPES = ["mech", "part", "layer"]
const FIELD_SCOPES = ["cell", "faction", "battle"]

static func _container(ctx: Dictionary, scope: String, target: Dictionary) -> Variant:
	if scope == "person":
		var p := State.person(ctx, target.get("person", ""))
		return p if State.failed(p) else p.effects
	if scope in UNIT_SCOPES:
		var u := State.unit(ctx, target.get("unit", ""))
		return u if State.failed(u) else u.effects
	var runtime := State.rt(ctx.s)
	return runtime if State.failed(runtime) else runtime.fieldEffects

static func _sorted(instances: Array) -> Array:
	instances.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.uid < b.uid)
	return instances

static func _all(ctx: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var instances := []
	for table: Dictionary in [ctx.s.units, ctx.s.persons]:
		for id: String in State.sorted_keys(table):
			instances.append_array(table[id].effects)
	instances.append_array(runtime.fieldEffects)
	return _sorted(instances)

static func _owner(inst: Dictionary) -> Variant:
	if inst.scope == "person":
		return {"person": inst.owner.person}
	if inst.scope in UNIT_SCOPES:
		return {"unit": inst.owner.unit}
	return null

static func _owner_id(inst: Dictionary) -> String:
	var owner: Variant = _owner(inst)
	return "field" if owner == null else owner.get("person", owner.get("unit"))

static func _matches(inst: Dictionary, target: Dictionary) -> bool:
	var o: Dictionary = inst.owner
	for key: String in ["person", "unit", "part", "layer", "faction"]:
		if target.has(key) and o.get(key) != target[key]:
			return false
	return not target.has("cell") or (o.has("cell") and State.distance(o.cell, target.cell) == 0)

static func _install(ctx: Dictionary, inst: Dictionary) -> Variant:
	var def := State.require_def(ctx, "effect", inst.effect)
	if State.failed(def):
		return def
	var list: Variant = _container(ctx, inst.scope, inst.owner)
	if State.failed(list):
		return list
	list.append(inst)
	var owner: Variant = _owner(inst)
	if owner != null:
		for c: Dictionary in def.contribs:
			var contribution := c.duplicate()
			contribution["source"] = "fx:" + JsNumber.format_number(inst.uid)
			var id: Variant = Contribs.add_contrib(ctx, owner, contribution)
			if State.failed(id):
				return id
			inst.contribIds.append(id)
	var actions: Variant = Hooks.run_actions(ctx, def.hooks.get("onApply", []), {"inst": inst, "self": inst.owner, "source": inst.source})
	if State.failed(actions):
		return actions
	return State.emit(ctx, "EffectApplied", {"uid": inst.uid, "effect": inst.effect, "owner": _owner_id(inst), "part": inst.owner.get("part"), "source": inst.source})

static func injury_effect_applies(ctx: Dictionary, def: Dictionary, target: Dictionary) -> bool:
	var id: String = def.id
	var local := id.substr(id.find(":") + 1)
	var pool := ""
	if "bleeding" in def.tags:
		pool = "blood"
	elif local == "effect/injury-cooling":
		pool = "heat"
	elif local == "effect/injury-power":
		pool = "charge"
	return pool.is_empty() or ctx.s.units.get(target.get("unit", ""), {}).get("pools", {}).has(pool)

static func _location(scope: String, target: Dictionary) -> Dictionary:
	var keys: Array = []
	match scope:
		"person": keys = ["person"]
		"mech": keys = ["unit"]
		"part": keys = ["unit", "part"]
		"layer": keys = ["unit", "part", "layer"]
		"cell": keys = ["cell"]
		"faction": keys = ["faction"]
	var location := {}
	for key: String in keys:
		if target.has(key):
			location[key] = target[key].duplicate() if key == "cell" else target[key]
	return location

static func _allowed(ctx: Dictionary, r: Dictionary, target: Dictionary, def: Dictionary) -> Variant:
	if not injury_effect_applies(ctx, def, target):
		return false
	if def.scope == "person" and not ctx.s.persons.has(target.get("person", "")):
		return false
	if def.scope in UNIT_SCOPES and not ctx.s.units.has(target.get("unit", "")):
		return false
	if r.has("chance"):
		var fraction := State.eval_num(ctx, r.chance, target)
		if not Result.is_ok(fraction):
			return fraction
		if not Rng.chance(ctx.s.rng, fraction.value):
			return false
	var tags: Variant = []
	if target.has("person"):
		tags = State.person_tags(ctx, target.person)
	elif target.has("unit"):
		tags = State.unit_tags(ctx, target.unit)
	if State.failed(tags):
		return tags
	for immune: String in def.get("immuneTags", []):
		if immune in tags:
			return false
	if def.has("save"):
		var attr: Variant = 0
		if target.has("person"):
			attr = Contribs.person_attr(ctx, target.person, def.save.attr)
		elif target.has("unit"):
			attr = Contribs.unit_attr(ctx, target.unit, def.save.attr)
		if State.failed(attr):
			return attr
		var roll := Rng.d100(ctx.s.rng)
		var dc := State.eval_num(ctx, def.save.dc, target)
		if not Result.is_ok(dc):
			return dc
		if roll < float(attr) - float(dc.value):
			return false
	return true

static func apply_effect(ctx: Dictionary, ref: Variant, target: Dictionary, source: String) -> Variant:
	var r: Dictionary = {"effect": ref} if ref is String else ref
	var def := State.require_def(ctx, "effect", r.effect)
	if State.failed(def):
		return def
	var allowed: Variant = _allowed(ctx, r, target, def)
	if State.failed(allowed):
		return allowed
	if not allowed:
		return null
	var location := _location(def.scope, target)
	var list: Variant = _container(ctx, def.scope, location)
	if State.failed(list):
		return list
	var same := func(e: Dictionary) -> bool:
		return e.uid >= 0 and e.effect == def.id and (not def.get("perPartSeparate", false) or e.owner.get("part") == location.get("part"))
	for pending: Dictionary in ctx.s.pending:
		if same.call(pending):
			var pending_list: Variant = _container(ctx, pending.scope, pending.owner)
			if State.failed(pending_list):
				return pending_list
			if is_same(pending_list, list):
				return null
	var existing := _sorted(list.filter(same))
	var remaining: Variant = null
	if def.scope in FIELD_SCOPES or def.clock.kind not in ["permanent", "whileSource"]:
		var clock := State.eval_num(ctx, def.clock.get("n", 1), target)
		if not Result.is_ok(clock):
			return clock
		remaining = clock.value
	var magnitude := State.eval_num(ctx, def.get("magnitude", 1), target)
	if not Result.is_ok(magnitude):
		return magnitude
	if not existing.is_empty():
		var first: Dictionary = existing[0]
		match def.stack.policy:
			"ignore": return first
			"refresh":
				first["remaining"] = remaining
				return first
			"stack":
				if existing.size() >= def.stack.get("max", INF):
					return null
			"merge":
				match def.stack.get("mergeOp"):
					"sumDur":
						first["remaining"] = null if first.remaining == null or remaining == null else float(first.remaining) + float(remaining)
					"maxMag": first["magnitude"] = maxf(first.magnitude, magnitude.value)
					_: first["magnitude"] = float(first.magnitude) + float(magnitude.value)
				first["stacks"] = float(first.stacks) + 1.0
				return first
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var inst := {"uid": runtime.nextUid, "effect": def.id, "source": source, "scope": def.scope,
		"owner": location, "remaining": remaining, "magnitude": magnitude.value, "stacks": 1, "contribIds": []}
	runtime["nextUid"] = float(runtime.nextUid) + 1.0
	if r.has("params"):
		var params := {}
		for key: String in State.sorted_keys(r.params):
			var value := State.eval_num(ctx, r.params[key], target)
			if not Result.is_ok(value):
				return value
			params[key] = value.value
		inst["params"] = params
	if ctx.s.pending.any(func(e: Dictionary) -> bool: return e.uid < 0):
		ctx.s.pending.append(inst)
	else:
		var installed: Variant = _install(ctx, inst)
		if State.failed(installed):
			return installed
	return inst

static func remove_effect(ctx: Dictionary, uid: float, reason: String) -> Variant:
	var pending := false
	for index: int in range(ctx.s.pending.size()):
		if ctx.s.pending[index].uid == uid and uid >= 0:
			ctx.s.pending.remove_at(index)
			pending = true
			break
	var instances: Variant = _all(ctx)
	if State.failed(instances):
		return instances
	for inst: Dictionary in instances:
		if inst.uid != uid:
			continue
		var list: Variant = _container(ctx, inst.scope, inst.owner)
		if State.failed(list):
			return list
		for index: int in range(list.size()):
			if is_same(list[index], inst):
				list.remove_at(index)
				break
		var owner: Variant = _owner(inst)
		if owner != null:
			for id: String in inst.contribIds:
				var removed: Variant = Contribs.remove_contrib(ctx, owner, id)
				if State.failed(removed):
					return removed
		var def := State.require_def(ctx, "effect", inst.effect)
		if State.failed(def):
			return def
		var actions: Variant = Hooks.run_actions(ctx, def.hooks.get("onExpire", []), {"inst": inst, "self": inst.owner, "source": inst.source})
		if State.failed(actions):
			return actions
		var event := State.emit(ctx, "EffectExpired", {"uid": uid, "effect": inst.effect, "owner": _owner_id(inst), "reason": reason})
		return event if State.failed(event) else true
	return pending
