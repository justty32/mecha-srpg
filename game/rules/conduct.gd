extends RefCounted

const State = preload("res://game/rules/state.gd")
const Effects = preload("res://game/rules/effects.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")

static func conduct_rules(ctx: Dictionary, unit_id: String, part_id: String) -> Variant:
	var parts: Variant = State.part_defs(ctx, unit_id)
	if State.failed(parts):
		return parts
	var part: Variant = State.find_id(parts, part_id)
	var list: Array = [] if part == null else part.get("conduct", []).duplicate()
	var effects: Array = ctx.s.units[unit_id].effects.duplicate()
	effects.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.uid < b.uid)
	for e: Dictionary in effects:
		if not e.owner.has("part") or e.owner.part == part_id:
			var def := State.require_def(ctx, "effect", e.effect)
			if State.failed(def):
				return def
			list.append_array(def.get("conduct", []))
	return list

static func conduct(ctx: Dictionary, unit_id: String, part_id: String, when: String, layer_type: Variant, info: Dictionary) -> Variant:
	var rules: Variant = conduct_rules(ctx, unit_id, part_id)
	if State.failed(rules):
		return rules
	for rule: Dictionary in rules:
		if rule["when"] != when or (rule.has("layer") and rule.layer != layer_type):
			continue
		var seats: Variant = State.seats_of(ctx, unit_id)
		if State.failed(seats):
			return seats
		for seat: Dictionary in seats:
			if rule.to != "allSeats" and rule.to != seat.role:
				continue
			var target := {"unit": unit_id, "person": seat.person, "part": part_id}
			var fraction := State.eval_num(ctx, rule.get("chance", 1), target)
			if not Result.is_ok(fraction):
				return fraction
			var probability := clampf(float(fraction.value) + float(info.conductBonus), 0.0, 1.0)
			if probability <= 0 or (probability < 1 and not Rng.chance(ctx.s.rng, probability)):
				continue
			for effect: Variant in rule.effects:
				var applied: Variant = Effects.apply_effect(ctx, effect, target, unit_id)
				if State.failed(applied):
					return applied
			var payload := {"unit": unit_id, "part": part_id, "person": seat.person, "when": when, "layerType": layer_type}
			var event := State.emit(ctx, "Conducted", payload)
			if State.failed(event):
				return event
			payload["damageType"] = info.damageType
			payload["amount"] = info.amount
			var signaled: Variant = Hooks.dispatch_signal(ctx, "conducted", payload)
			if State.failed(signaled):
				return signaled
	return null
