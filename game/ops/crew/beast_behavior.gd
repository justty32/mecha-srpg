extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Restraint = preload("res://game/ops/crew/restraint.gd")
const Cond = preload("res://game/ops/content/cond.gd")

static func family_behavior(s: Dictionary, ctx: Dictionary, id: String, cfg: Dictionary) -> Dictionary:
	var beast: Dictionary = s.restraint.beasts[id]
	var mech: Dictionary = s.mechs[id]
	var effects: Variant = load("res://game/ops/content/opseffect.gd")
	var species: Dictionary = effects.beast_species(ctx, mech.frame)
	var rule: Variant = null
	for r: Dictionary in cfg.behaviors:
		if r.species == species.id: rule = r; break
	var rt: Dictionary = Shared.crew(s)
	var sustained: bool = s.flags.get("sustainedMonth:" + id) == s.clock.month + 1
	var molt: Variant = rt.molting.get(id)
	var instantiate: Variant = load("res://game/ops/content/instantiate.gd")
	if molt != null and s.clock.day >= molt.until and sustained:
		var created: Dictionary = instantiate.instantiate_mech(ctx.db, id, molt.to)
		if not Result.is_ok(created): return created
		var replacement: Dictionary = created.value; replacement["seats"] = {}; replacement["controlMode"] = "instinct"
		s.mechs[id] = replacement; rt.molting.erase(id); s.flags.erase("molting:" + id)
		var days: float
		if rule != null and rule.get("molt", {}).has("days"): days = rule.molt.days
		else:
			var month: Dictionary = Shared.month_days(s, ctx)
			if not Result.is_ok(month): return month
			days = month.value
		beast["nextMolt"] = s.clock.day + days
		var emitted: Dictionary = ctx.emit.call("Molted", {"mech": id})
		if not Result.is_ok(emitted): return emitted
	elif molt == null and rule != null and rule.has("molt"):
		if not beast.has("nextMolt"): beast["nextMolt"] = s.clock.day + rule.molt.days
		if s.clock.day >= beast.nextMolt and sustained:
			var allowed: bool = true
			if species.get("behaviors", {}).has("molt"):
				var condition: Dictionary = Cond.eval_ops_cond(s, ctx, species.behaviors.molt.when, {"mech": id})
				if not Result.is_ok(condition): return condition
				allowed = condition.value
			if allowed:
				rt.molting[id] = {"until": s.clock.day + rule.molt.window, "to": rule.molt.to}; s.flags["molting:" + id] = 1
				for part: Dictionary in mech.parts.values():
					var slots: Array = part.components.keys(); slots.sort()
					for slot: String in slots:
						var item: Variant = part.components[slot]
						var def_id: Variant = item
						for c: Dictionary in s.inventory.components:
							if c.id == item: def_id = c.def; break
						var def: Variant = ctx.db.get_def("component", def_id) if def_id != null and def_id != "" else null
						if def != null and def.tags.has("restraint"): part.components[slot] = null
				for effect: String in species.get("behaviors", {}).get("molt", {}).get("duringMoltEffects", []):
					var applied: Dictionary = effects.apply_ops_effect(s, ctx, {"applyEffect": {"target": "mech", "id": id, "effect": effect}})
					if not Result.is_ok(applied): return applied
				var emitted: Dictionary = ctx.emit.call("MoltStarted", {"mech": id})
				if not Result.is_ok(emitted): return emitted
	if rule != null and rule.has("brood") and sustained and s.clock.phase == "spring" and beast.get("broodDay") != s.clock.day and s.restraint.slots.has(null):
		var identity: Dictionary = Ids.next_id(s, "mech")
		if not Result.is_ok(identity): return identity
		var created: Dictionary = instantiate.instantiate_mech(ctx.db, identity.value, rule.brood.child)
		if not Result.is_ok(created): return created
		var admitted: Dictionary = Restraint.admit_beast(s, ctx, created.value)
		if not Result.is_ok(admitted): return admitted
		if admitted.value:
			beast["broodDay"] = s.clock.day
			var emitted: Dictionary = ctx.emit.call("Brooded", {"mech": id, "child": created.value.id})
			if not Result.is_ok(emitted): return emitted
	if rule != null and not rule.get("mutate", {}).get("frames", []).is_empty() and sustained and s.clock.dom == 1 and beast.get("nextMutate", 0) <= s.clock.day:
		var draw: Dictionary = Rng.next_int(s.rng, rule.mutate.frames.size())
		if not Result.is_ok(draw): return draw
		var created: Dictionary = instantiate.instantiate_mech(ctx.db, id, rule.mutate.frames[draw.value])
		if not Result.is_ok(created): return created
		var replacement: Dictionary = created.value; replacement["seats"] = {}; replacement["controlMode"] = "instinct"; s.mechs[id] = replacement
		var month: Dictionary = Shared.month_days(s, ctx)
		if not Result.is_ok(month): return month
		beast["nextMutate"] = s.clock.day + month.value
		var emitted: Dictionary = ctx.emit.call("Mutated", {"mech": id})
		if not Result.is_ok(emitted): return emitted
	return Result.success(null)
