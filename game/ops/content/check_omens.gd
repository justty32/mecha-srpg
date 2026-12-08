extends RefCounted
const Omens = preload("res://game/ops/state/omens.gd")
const Ctx = preload("res://game/ops/content/check_context.gd")
const OMEN_LAYERS := ["moon", "distance", "eclipse", "sky", "season", "scripted"]
const OMEN_EFFECT_KINDS := ["tide", "spawn", "blight", "unitEffect", "ops", "event", "rule", "faction"]

static func omen_errors(world: RefCounted) -> Array:
	var errors: Array = []; var cals: Array = world.all("calendar")
	for def in world.all("omen"):
		var at: String = def.id
		if def.get("layer") not in OMEN_LAYERS: errors.append("%s.layer: invalid" % at)
		if not def.get("cycle") and def.get("at", []).is_empty() and not def.get("emerge"): errors.append("%s: needs cycle, at or emerge" % at)
		for effect in def.get("effects", []):
			if effect.get("kind") not in OMEN_EFFECT_KINDS: errors.append("%s.effects: unknown kind %s" % [at, effect.get("kind", "undefined")])
		if def.has("tideDelta") and not Ctx.integer(def.tideDelta): errors.append("%s.tideDelta: invalid" % at)
		if def.has("setTide") and (not Ctx.integer(def.setTide) or def.setTide < 0 or def.setTide > 4): errors.append("%s.setTide: must be 0..4" % at)
		if def.get("emerge"):
			if def.emerge.get("layer") not in OMEN_LAYERS or not Ctx.integer(def.emerge.get("min"), true) or def.emerge.min < 0: errors.append("%s.emerge: invalid" % at)
			for id in def.emerge.get("requires", []):
				if world.get_def("omen", id) == null: errors.append("%s.emerge.requires: missing reference %s" % [at, id])
		for cal in cals:
			if def.get("cycle"):
				var cycle: Dictionary = def.cycle; var period: float = cycle.periodMonths * cal.daysPerMonth
				if not cycle.periodMonths > 0 or not Ctx.integer(period, true): errors.append("%s.cycle.periodMonths: must give whole days under %s" % [at, cal.id])
				elif not Ctx.integer(cycle.get("durationDays"), true) or cycle.durationDays < 1 or cycle.durationDays > period: errors.append("%s.cycle.durationDays: must be 1..%s" % [at, int(period)])
				if not Ctx.integer(cycle.get("offsetDays"), true): errors.append("%s.cycle.offsetDays: invalid" % at)
				elif (def.get("tideDelta") or def.has("setTide")) and Ctx.integer(period, true) and period > 0 and Ctx.integer(cycle.get("durationDays"), true):
					var epoch: int = int(cal.get("epochMonth", 0) * cal.daysPerMonth); var hits := false
					for i in int(minf(cycle.durationDays, period)):
						if Omens.stage(posmod(int(cycle.offsetDays) + i - epoch, int(cal.daysPerMonth)) + 1, cal) == "spring": hits = true; break
					if not hits: errors.append("%s.cycle: tide modifier window never covers a spring day (%s)" % [at, cal.id])
			for i in def.get("at", []).size():
				var a: Dictionary = def.at[i]
				if not Ctx.integer(a.get("month"), true) or a.month < 0 or not Ctx.integer(a.get("dom")) or a.dom < 1 or a.dom > cal.daysPerMonth: errors.append("%s.at[%s]: invalid month/dom" % [at, i])
	return errors
