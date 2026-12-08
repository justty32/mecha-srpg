extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Result = preload("res://game/core/result.gd")

static func _owner_id(owner: Dictionary) -> String:
	return owner["person"] if owner.has("person") else owner["unit"]

static func pool_decls(ctx: Dictionary, owner: Dictionary) -> Variant:
	var state := Contribs.container(ctx, owner)
	if State.failed(state):
		return state
	if owner.has("person"):
		var person_def := State.require_def(ctx, "person", state.def)
		return person_def if State.failed(person_def) else person_def.pools.duplicate()
	var frame := State.frame_view(ctx, owner.unit)
	if State.failed(frame):
		return frame
	var decls: Array = frame.pools.duplicate()
	var components: Variant = _active_components(ctx, state)
	if State.failed(components):
		return components
	for c: Dictionary in components:
		decls.append_array(c.def.pools)
	append_crew_pools(ctx, state, decls)
	var merged := {}
	for d: Dictionary in decls:
		if merged.has(d.id):
			var old: Dictionary = merged[d.id]
			old["max"] = null if old.max == null or d.max == null else {"sum": [old.max, d.max]}
			old["regen"] = {"sum": [old.regen, d.regen]}
		else:
			merged[d.id] = d.duplicate()
	var output := []
	for id: String in State.sorted_keys(merged):
		output.append(merged[id])
	return output

static func append_crew_pools(ctx: Dictionary, u: Dictionary, decls: Array) -> void:
	if u.has("crew"):
		for d: Dictionary in ctx.db.rules.get("cockpit", {}).get("crewPools", {}).get(u.crew, []):
			if State.find_id(decls, d.id) == null:
				decls.append(d)

static func _active_components(ctx: Dictionary, state: Dictionary) -> Variant:
	var components := []
	for part_id: String in State.sorted_keys(state.parts):
		var p: Dictionary = state.parts[part_id]
		var on_part := []
		var with_hp := 0
		for slot: String in State.sorted_keys(p.components):
			if p.components[slot] == null:
				continue
			var def := State.require_def(ctx, "component", p.components[slot])
			if State.failed(def):
				return def
			on_part.append({"slot": slot, "part": part_id, "def": def, "layerOffset": with_hp if def.has("hp") else -1})
			if def.has("hp"):
				with_hp += 1
		for c: Dictionary in on_part:
			var idx: int = p.layers.size() - with_hp + c.layerOffset
			if not p.broken and (c.layerOffset < 0 or idx < 0 or idx >= p.layers.size() or not p.layers[idx].broken):
				components.append(c)
	components.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return State.key_precedes(a.slot, b.slot) or (a.slot == b.slot and State.key_precedes(a.part, b.part)))
	return components

static func recompute_pool(ctx: Dictionary, owner: Dictionary, pool: String) -> Variant:
	var state := Contribs.container(ctx, owner)
	if State.failed(state):
		return state
	var p: Variant = state.pools.get(pool)
	if p == null:
		return null
	var decls: Variant = pool_decls(ctx, owner)
	if State.failed(decls):
		return decls
	var decl: Variant = State.find_id(decls, pool)
	var fallback: Variant = decl
	if fallback == null and owner.has("unit"):
		for part_id: String in State.sorted_keys(state.parts):
			var components: Dictionary = state.parts[part_id].components
			for slot: String in State.sorted_keys(components):
				if components[slot] == null:
					continue
				var def := State.require_def(ctx, "component", components[slot])
				if State.failed(def):
					return def
				fallback = State.find_id(def.pools, pool)
				if fallback != null:
					break
			if fallback != null:
				break
	for field: String in ["max", "regen"]:
		var base: Variant = 0
		if decl != null:
			if decl[field] == null and field == "max":
				base = INF
			else:
				var evaluated := State.eval_num(ctx, decl[field], owner)
				if not Result.is_ok(evaluated):
					return evaluated
				base = evaluated.value
		var value: Variant = Contribs.stat_value(base, state.contribs, "self.pools.%s.%s" % [pool, field])
		if State.failed(value):
			return value
		p[field] = value
	if fallback != null and fallback.capKind == "hard":
		p["cur"] = maxf(fallback.min, minf(p.max, p.cur))
	return null

static func _depleted(ctx: Dictionary, owner: Dictionary, d: Dictionary) -> Variant:
	var effects: Variant = ModuleCache.resolve_module("effects")
	for effect: Variant in d.get("onDepleted", []):
		var applied: Variant = effects.apply_effect(ctx, effect, owner, "depleted:%s:%s" % [_owner_id(owner), d.id])
		if State.failed(applied):
			return applied
	var script: Variant = ModuleCache.resolve_module("hooks")
	return script.dispatch_signal(ctx, "poolDepleted", {
		"owner": _owner_id(owner), "kind": "person" if owner.has("person") else "unit", "pool": d.id})

static func _bounded(p: Dictionary, d: Dictionary, value: float) -> float:
	return maxf(d.min, minf(p.max, value) if d.capKind == "hard" else value)

static func change_pool(ctx: Dictionary, owner: Dictionary, pool: String, delta: float, reason: String) -> Variant:
	var state := Contribs.container(ctx, owner)
	if State.failed(state):
		return state
	var decls: Variant = pool_decls(ctx, owner)
	if State.failed(decls):
		return decls
	var p: Variant = state.pools.get(pool)
	var d: Variant = State.find_id(decls, pool)
	if p == null or d == null:
		return Result.failure("缺少池：%s.%s" % [_owner_id(owner), pool])
	var before: float = p.cur
	var after := _bounded(p, d, before + delta)
	p["cur"] = after
	var event := State.emit(ctx, "PoolChanged", {"owner": _owner_id(owner), "pool": pool, "from": before, "to": after, "reason": reason})
	if State.failed(event):
		return event
	var update: Variant = update_band(ctx, owner, pool)
	if State.failed(update):
		return update
	if before > d.min and after <= d.min:
		var depletion: Variant = _depleted(ctx, owner, d)
		if State.failed(depletion):
			return depletion
	return after - before

static func update_band(ctx: Dictionary, owner: Dictionary, pool: String) -> Variant:
	var state := Contribs.container(ctx, owner)
	if State.failed(state):
		return state
	var decls: Variant = pool_decls(ctx, owner)
	if State.failed(decls):
		return decls
	var p: Variant = state.pools.get(pool)
	if p == null:
		return null
	var d: Variant = State.find_id(decls, pool)
	var bands: Array = d.get("bands", []) if d != null else []
	var band := -1
	for index: int in range(bands.size()):
		var b: Dictionary = bands[index]
		var start := State.eval_num(ctx, b["from"], owner)
		if not Result.is_ok(start):
			return start
		if start.value > p.cur:
			continue
		if b.to != null:
			var finish := State.eval_num(ctx, b.to, owner)
			if not Result.is_ok(finish):
				return finish
			if p.cur >= finish.value:
				continue
		band = index
		break
	if p.band == band:
		return null
	p["band"] = band
	var source := "band:%s:%s" % [_owner_id(owner), pool]
	var effects: Variant = ModuleCache.resolve_module("effects")
	var removed: Variant = effects.remove_by_source(ctx, source)
	if State.failed(removed):
		return removed
	if band >= 0:
		for effect: Variant in bands[band].get("effects", []):
			var applied: Variant = effects.apply_effect(ctx, effect, owner, source)
			if State.failed(applied):
				return applied
	return null

static func _cost_owner(ctx: Dictionary, unit_id: String, person_id: Variant, cost: Dictionary) -> Variant:
	if cost.owner == "mech":
		return {"unit": unit_id}
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	if u.controlMode in ["instinct", "scripted"]:
		return {"unit": unit_id}
	return {"person": person_id} if person_id != null else null

static func can_pay(ctx: Dictionary, unit_id: String, person_id: Variant, costs: Array) -> Variant:
	var balances := {}
	for cost: Dictionary in costs:
		var owner: Variant = _cost_owner(ctx, unit_id, person_id, cost)
		if State.failed(owner):
			return owner
		if owner == null or not is_finite(cost.amount) or cost.amount < 0:
			return false
		var state := Contribs.container(ctx, owner)
		if State.failed(state):
			return state
		var decls: Variant = pool_decls(ctx, owner)
		if State.failed(decls):
			return decls
		var p: Variant = state.pools.get(cost.pool)
		var d: Variant = State.find_id(decls, cost.pool)
		if p == null or d == null:
			return false
		var key := JSON.stringify(["person" if owner.has("person") else "mech", _owner_id(owner), cost.pool])
		var current: float = balances.get(key, p.cur)
		var next := current + float(cost.amount) * (1 if d.get("inverted", false) else -1)
		if d.get("inverted", false):
			if next > p.max and not (cost.get("allowOverload", false) and d.capKind == "soft"):
				return false
		elif next < d.min:
			return false
		balances[key] = next
	return true

static func pay(ctx: Dictionary, unit_id: String, person_id: Variant, costs: Array, reason: String) -> Variant:
	var payable: Variant = can_pay(ctx, unit_id, person_id, costs)
	if State.failed(payable):
		return payable
	if not payable:
		return Result.failure("成本不可支付")
	for cost: Dictionary in costs:
		var owner: Variant = _cost_owner(ctx, unit_id, person_id, cost)
		if State.failed(owner):
			return owner
		if owner == null:
			return Result.failure("成本不可支付")
		var decls: Variant = pool_decls(ctx, owner)
		if State.failed(decls):
			return decls
		var d: Variant = State.find_id(decls, cost.pool)
		if d == null:
			return Result.failure("缺少池：" + cost.pool)
		var change: Variant = change_pool(ctx, owner, cost.pool, cost.amount if d.get("inverted", false) else -cost.amount, reason)
		if State.failed(change):
			return change
	return null

static func regen_tick(ctx: Dictionary, owner: Dictionary) -> Variant:
	var state := Contribs.container(ctx, owner)
	if State.failed(state):
		return state
	var decls: Variant = pool_decls(ctx, owner)
	if State.failed(decls):
		return decls
	decls.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return State.key_precedes(a.id, b.id))
	for d: Dictionary in decls:
		var p: Variant = state.pools.get(d.id)
		if p == null:
			continue
		var before: float = p.cur
		p["cur"] = before + float(p.regen)
		if d.has("decayCurve"):
			var baseline := State.eval_num(ctx, d.decayCurve.baseline, owner)
			if not Result.is_ok(baseline):
				return baseline
			var rate := State.eval_num(ctx, d.decayCurve.rate, owner)
			if not Result.is_ok(rate):
				return rate
			p["cur"] = float(p.cur) + (float(baseline.value) - float(p.cur)) * float(rate.value)
		p["cur"] = _bounded(p, d, p.cur)
		var event := State.emit(ctx, "PoolChanged", {"owner": _owner_id(owner), "pool": d.id, "from": before, "to": p.cur, "reason": "regen"})
		if State.failed(event):
			return event
		var update: Variant = update_band(ctx, owner, d.id)
		if State.failed(update):
			return update
		if p.cur <= d.min:
			var depleted: Variant = _depleted(ctx, owner, d)
			if State.failed(depleted):
				return depleted
	return null
