extends RefCounted

const State = preload("res://game/rules/state.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Effects = preload("res://game/rules/effects.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const MORALE_STAGES = ["steady", "shaken", "breaking", "fleeing"]

static func set_morale(ctx: Dictionary, person_id: String, stage: String) -> Variant:
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var before: String = p.morale
	if before == stage:
		return null
	var source := "morale:" + person_id
	var removed: Variant = Effects.remove_by_source(ctx, source)
	if State.failed(removed):
		return removed
	p["morale"] = stage
	runtime.moraleStreak[person_id] = 0
	if stage != "steady":
		var applied: Variant = Effects.apply_effect(ctx, "effect/morale-" + stage, {"person": person_id}, source)
		if State.failed(applied):
			return applied
	var event := State.emit(ctx, "MoraleChanged", {"person": person_id, "from": before, "to": stage})
	return event if State.failed(event) else null

static func morale_check(ctx: Dictionary, person_id: String, dc: float, _reason: String) -> Variant:
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var roll := Rng.d100(ctx.s.rng)
	var resolve: Variant = Contribs.role_attr(ctx, {"person": person_id}, "resolve")
	if State.failed(resolve):
		return resolve
	var success := roll < float(resolve) - dc
	var index := MORALE_STAGES.find(p.morale)
	var updated: Variant = null
	if not success:
		runtime.moraleStreak[person_id] = 0
		updated = set_morale(ctx, person_id, MORALE_STAGES[mini(index + 1, MORALE_STAGES.size() - 1)])
	elif index > 0:
		runtime.moraleStreak[person_id] = float(runtime.moraleStreak.get(person_id, 0)) + 1.0
		var threshold: Variant = State.constant(ctx, "moraleRecoverStreak")
		if State.failed(threshold):
			return threshold
		if runtime.moraleStreak[person_id] >= threshold:
			updated = set_morale(ctx, person_id, MORALE_STAGES[index - 1])
	else:
		runtime.moraleStreak[person_id] = 0
	return updated if State.failed(updated) else success

static func morale_event(ctx: Dictionary, event: String, person_ids: Array) -> Variant:
	for id: String in State.unique_sorted(person_ids):
		var tags: Variant = State.person_tags(ctx, id)
		if State.failed(tags):
			return tags
		var subject := {"person": id}
		for row: Dictionary in ctx.db.rules.moraleEvents:
			if row.event != event or row.get("immuneTags", []).any(func(t: String) -> bool: return t in tags):
				continue
			if row.get("personTags", []).any(func(t: String) -> bool: return t not in tags):
				continue
			if row.has("when"):
				var met := State.eval_cond(ctx, row["when"], subject)
				if not Result.is_ok(met):
					return met
				if not met.value:
					continue
			var dc := State.eval_num(ctx, row.dc, subject)
			if not Result.is_ok(dc):
				return dc
			var checked: Variant = morale_check(ctx, id, dc.value, event)
			if State.failed(checked):
				return checked
	return null

static func _seat_people(ctx: Dictionary, unit_id: String) -> Variant:
	var seats: Variant = State.seats_of(ctx, unit_id)
	return seats if State.failed(seats) else seats.map(func(s: Dictionary) -> String: return s.person)

static func register(hooks: Dictionary) -> void:
	hooks.register_verb.call("moraleCheck", _hook)
	hooks.on_signal.call("partBroken", "people.morale.part", 0, _part_broken)
	hooks.on_signal.call("unitDied", "people.morale.ally", 0, _ally_died)

static func _hook(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var ids: Variant = []
	if hc.self.has("person"):
		ids = [hc.self.person]
	elif hc.self.has("unit"):
		ids = _seat_people(ctx, hc.self.unit)
	if State.failed(ids):
		return ids
	for id: String in ids:
		var dc := State.eval_num(ctx, action.dc, {"person": id})
		if not Result.is_ok(dc):
			return dc
		var checked: Variant = morale_check(ctx, id, dc.value, "hook")
		if State.failed(checked):
			return checked
	return null

static func _part_broken(ctx: Dictionary, p: Dictionary) -> Variant:
	if not p.get("unit") is String:
		return null
	var ids: Variant = _seat_people(ctx, p.unit)
	return ids if State.failed(ids) else morale_event(ctx, "partBroken", ids)

static func _ally_died(ctx: Dictionary, p: Dictionary) -> Variant:
	if not p.get("unit") is String:
		return null
	var u := State.unit(ctx, p.unit)
	if State.failed(u):
		return u
	var ids := []
	for id: String in State.sorted_keys(ctx.s.units):
		if id != p.unit and ctx.s.rt.unitStatus.get(id) == "active" and ctx.s.units[id].owner == u.owner:
			var people: Variant = _seat_people(ctx, id)
			if State.failed(people):
				return people
			ids.append_array(people)
	return morale_event(ctx, "allyDeath", ids)
