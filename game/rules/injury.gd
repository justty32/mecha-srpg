extends RefCounted

const State = preload("res://game/rules/state.gd")
const Effects = preload("res://game/rules/effects.gd")
const Pools = preload("res://game/rules/pools.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Morale = preload("res://game/rules/morale.gd")
const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")

static func injury_candidates(ctx: Dictionary, damage_type: String, layer_type: Variant, permanent: bool) -> Array:
	return ctx.db.rules.injuries.filter(func(row: Dictionary) -> bool:
		return row.permanent == permanent and row.weight > 0 and (row.damageTypes.is_empty() or damage_type in row.damageTypes) and (row.layerTypes.is_empty() or (layer_type != null and layer_type in row.layerTypes)))

static func _pick(ctx: Dictionary, candidates: Array) -> Variant:
	if candidates.is_empty():
		return null
	var picked := Rng.pick_weighted(ctx.s.rng, candidates, func(row: Dictionary) -> Variant: return row.weight)
	return picked.value if Result.is_ok(picked) else picked

static func resolve_conduct_injury(ctx: Dictionary, person_id: String, info: Dictionary) -> Variant:
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	var hp: Variant = p.pools.get("hp")
	var factor: Variant = State.constant(ctx, "conductDamageFactor")
	if State.failed(factor):
		return factor
	var damage := maxf(0.0, float(info.amount) * float(factor))
	if hp != null:
		var changed: Variant = Pools.change_pool(ctx, {"person": person_id}, "hp", -damage, "conduct")
		if State.failed(changed):
			return changed
	var injury: Variant = _pick(ctx, injury_candidates(ctx, info.damageType, info.layerType, false))
	if State.failed(injury):
		return injury
	if hp != null:
		var threshold: Variant = State.constant(ctx, "permanentThreshold")
		if State.failed(threshold):
			return threshold
		if damage >= float(threshold) * float(hp.max):
			var chance: Variant = State.constant(ctx, "permanentChance")
			if State.failed(chance):
				return chance
			if Rng.chance(ctx.s.rng, chance):
				var candidates := injury_candidates(ctx, info.damageType, info.layerType, true)
				if not candidates.is_empty():
					injury = _pick(ctx, candidates)
					if State.failed(injury):
						return injury
			var morale_result: Variant = Morale.morale_event(ctx, "heavyInjury", [person_id])
			if State.failed(morale_result):
				return morale_result
	if injury != null:
		var applied: Variant = Effects.apply_effect(ctx, injury.effect, {"person": person_id}, "injury:" + person_id)
		if State.failed(applied):
			return applied
	return null

static func kill_person(ctx: Dictionary, person_id: String, unit_id: Variant) -> Variant:
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	if ctx.s.log.events.any(func(e: Dictionary) -> bool: return e.type == "PersonDied" and e.payload.get("person") == person_id):
		return null
	var uid: Variant = unit_id if unit_id != null else p.get("seat", {}).get("mech")
	if p.pools.has("hp"):
		p.pools.hp["cur"] = 0
	if uid != null:
		var u := State.unit(ctx, uid)
		if State.failed(u):
			return u
		for seat: String in State.sorted_keys(u.seats):
			if u.seats[seat] == person_id:
				u.seats[seat] = null
	p.erase("seat")
	var payload := {"person": person_id, "unit": uid}
	var event := State.emit(ctx, "PersonDied", payload)
	if State.failed(event):
		return event
	return Hooks.dispatch_signal(ctx, "personDied", payload)

static func register(hooks: Dictionary) -> void:
	hooks.on_signal.call("conducted", "people.injury.conduct", 0, _conducted)
	hooks.on_signal.call("poolDepleted", "people.injury.death", 0, _depleted)

static func _conducted(ctx: Dictionary, p: Dictionary) -> Variant:
	if p.get("person") is String and p.get("damageType") is String and (p.get("amount") is int or p.get("amount") is float):
		return resolve_conduct_injury(ctx, p.person, {"damageType": p.damageType, "layerType": p.get("layerType") if p.get("layerType") is String else null, "amount": p.amount})
	return null

static func _depleted(ctx: Dictionary, p: Dictionary) -> Variant:
	if p.get("kind") == "person" and p.get("pool") == "hp" and p.get("owner") is String:
		return kill_person(ctx, p.owner, null)
	return null
