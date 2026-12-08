extends RefCounted

const State = preload("res://game/rules/state.gd")
const CockpitControl = preload("res://game/rules/control.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Effects = preload("res://game/rules/effects.gd")
const Pools = preload("res://game/rules/pools.gd")
const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")

static func resonance_score(ctx: Dictionary, person_id: String, req: Dictionary) -> Variant:
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	var def := State.require_def(ctx, "person", p.def)
	if State.failed(def):
		return def
	var beliefs := State.unique_sorted(req.beliefs)
	var denominator: int = beliefs.size() + req.get("deeds", []).size()
	if denominator == 0:
		return 1
	var score := 0.0
	for belief: String in beliefs:
		score += int(belief in def.will.beliefs)
		score += float(def.will.get("resonanceAffinity", {}).get(belief, 0))
	return clampf(score / float(denominator), 0.0, 1.0)

static func refresh_resonance(ctx: Dictionary, unit_id: String) -> Variant:
	var commander: Variant = State.commander_of(ctx, unit_id)
	if State.failed(commander) or commander == null:
		return commander
	var frame := State.frame_view(ctx, unit_id)
	if State.failed(frame):
		return frame
	var p := State.person(ctx, commander)
	if State.failed(p):
		return p
	var u: Dictionary = ctx.s.units[unit_id]
	var score: Variant = resonance_score(ctx, commander, frame.resonance) if frame.has("resonance") else 0
	if State.failed(score):
		return score
	p.will.resonance[u.frame] = score
	for part_id: String in State.sorted_keys(u.parts):
		var components: Dictionary = u.parts[part_id].components
		for slot: String in State.sorted_keys(components):
			var id: Variant = components[slot]
			if id == null:
				continue
			var component := State.require_def(ctx, "component", id)
			if State.failed(component):
				return component
			if component.has("resonance"):
				score = resonance_score(ctx, commander, component.resonance)
				if State.failed(score):
					return score
				p.will.resonance[id] = score
	return null

static func burden_of(ctx: Dictionary, unit_id: String) -> Variant:
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	var commander: Variant = State.commander_of(ctx, unit_id)
	if State.failed(commander):
		return commander
	var subject := {"unit": unit_id}
	if commander != null:
		subject["person"] = commander
	var frame := State.frame_view(ctx, unit_id)
	if State.failed(frame):
		return frame
	var base := State.eval_num(ctx, frame.get("burden", 0), subject)
	if not Result.is_ok(base):
		return base
	var value: float = base.value
	for part_id: String in State.sorted_keys(u.parts):
		var part: Dictionary = u.parts[part_id]
		if part.broken:
			continue
		var defs := []
		var hp_count := 0
		for slot: String in State.sorted_keys(part.components):
			if part.components[slot] == null:
				continue
			var component := State.require_def(ctx, "component", part.components[slot])
			if State.failed(component):
				return component
			defs.append({"def": component, "hp": hp_count if component.has("hp") else -1})
			if component.has("hp"):
				hp_count += 1
		for item: Dictionary in defs:
			var index: int = part.layers.size() - hp_count + item.hp
			if item.hp >= 0 and index >= 0 and index < part.layers.size() and part.layers[index].broken:
				continue
			var burden := State.eval_num(ctx, item.def.get("burden", 0), subject)
			if not Result.is_ok(burden):
				return burden
			value += float(burden.value)
	return value

static func go_berserk(ctx: Dictionary, unit_id: String) -> Variant:
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if runtime.berserkFrom.has(unit_id):
		return null
	runtime.berserkFrom[unit_id] = u.owner
	var changed: Variant = CockpitControl.set_control(ctx, unit_id, "berserk", "burden")
	if State.failed(changed):
		return changed
	u["owner"] = "berserk"
	var applied: Variant = Effects.apply_effect(ctx, "effect/berserk", {"unit": unit_id}, "berserk:" + unit_id)
	return applied if State.failed(applied) else null

static func recover_berserk(ctx: Dictionary, unit_id: String) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if not runtime.berserkFrom.has(unit_id):
		return null
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	u["owner"] = runtime.berserkFrom[unit_id]
	runtime.berserkFrom.erase(unit_id)
	var removed: Variant = Effects.remove_by_source(ctx, "berserk:" + unit_id)
	if State.failed(removed):
		return removed
	var mode := "pilot"
	for index: int in range(ctx.s.log.events.size() - 1, -1, -1):
		var e: Dictionary = ctx.s.log.events[index]
		if e.type == "ControlChanged" and e.payload.get("unit") == unit_id and e.payload.get("to") == "berserk":
			mode = e.payload.get("from", "pilot")
			break
	return CockpitControl.set_control(ctx, unit_id, mode, "recovered")

static func burden_tick(ctx: Dictionary, unit_id: String) -> Variant:
	var commander: Variant = State.commander_of(ctx, unit_id)
	if State.failed(commander) or commander == null:
		return commander
	var p := State.person(ctx, commander)
	if State.failed(p):
		return p
	var pool: Variant = p.pools.get("burden")
	if pool == null:
		return null
	var was_berserk: bool = ctx.s.rt.berserkFrom.has(unit_id)
	var burden: Variant = burden_of(ctx, unit_id)
	if State.failed(burden):
		return burden
	var changed: Variant = Pools.change_pool(ctx, {"person": commander}, "burden", burden, "burden")
	if State.failed(changed):
		return changed
	p.will["burden"] = pool.cur
	var limit: float = pool.max
	var resolve: Variant = Contribs.role_attr(ctx, {"person": commander, "unit": unit_id}, "resolve")
	if State.failed(resolve):
		return resolve
	if was_berserk:
		if pool.cur < limit or Rng.d100(ctx.s.rng) < resolve:
			return recover_berserk(ctx, unit_id)
	elif pool.cur >= 1.5 * limit:
		return go_berserk(ctx, unit_id)
	elif pool.cur >= limit:
		var roll := Rng.d100(ctx.s.rng)
		var factor: Variant = State.constant(ctx, "berserkCheckK")
		if State.failed(factor):
			return factor
		if roll >= float(resolve) - (float(pool.cur) - limit) / limit * float(factor):
			return go_berserk(ctx, unit_id)
	return null

static func register(hooks: Dictionary) -> void:
	hooks.on_signal.call("turnStartPre", "people.will.resonance", 20, _resonance_signal)
	hooks.on_signal.call("turnStartPost", "people.will.burden", 0, _burden_signal)

static func _resonance_signal(ctx: Dictionary, p: Dictionary) -> Variant:
	return refresh_resonance(ctx, p.unit) if p.get("unit") is String else null

static func _burden_signal(ctx: Dictionary, p: Dictionary) -> Variant:
	return burden_tick(ctx, p.unit) if p.get("unit") is String and not p.get("resumed", false) else null

