extends RefCounted

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Merc = preload("res://game/ops/war/merc.gd")

static func heal(s: Dictionary, ctx: Dictionary, c: Dictionary, multiplier: float, injuries: bool) -> Dictionary:
	var cfg: Dictionary = Shared.rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var roles: Array = []
	for e: Dictionary in s.roster.employment.values(): roles.append(e.role)
	for p: Dictionary in s.roster.persons.values():
		var dead: bool = false
		for d: Dictionary in s.roster.dead:
			if d.person == p.id: dead = true; break
		if dead: continue
		var person: Dictionary = ctx.db.require_def("person", p.def)
		if not Result.is_ok(person): return person
		var soul: bool = person.value.kind == "soul"
		var healer: bool = roles.has("technician" if soul else "medic")
		var mult: float = cfg.value.medicMult if healer else (cfg.value.medbayMult if s.ship.rooms.has("medbay") else 1)
		if p.pools.has("hp") and p.pools.hp.cur > 0: p.pools.hp["cur"] = min(p.pools.hp.max, p.pools.hp.cur + cfg.value.hpRegen * mult * (multiplier - 1))
		var expired: Array = []
		for e: Dictionary in p.effects:
			var effect: Dictionary = ctx.db.require_def("effect", e.effect)
			if not Result.is_ok(effect): return effect
			var def: Dictionary = effect.value
			if injuries and def.tags.has("injury:temporary") and def.clock.kind == "days" and e.remaining != null:
				e["remaining"] = max(0, e.remaining - 1)
				if e.remaining == 0: expired.append(e.uid)
			if not c.merc.get("cleansed", false):
				var terms: Dictionary = Merc.join_terms(ctx, c)
				if not Result.is_ok(terms): return terms
				if terms.value.supply == "arsenal":
					var merc_cfg: Dictionary = Merc.merc_rules(ctx, c)
					if not Result.is_ok(merc_cfg): return merc_cfg
					for id: String in merc_cfg.value.cleanse:
						var cleanse: Dictionary = ctx.db.require_def("effect", id)
						if not Result.is_ok(cleanse): return cleanse
						if cleanse.value.id == def.id: expired.append(e.uid); break
		var contribs: Array = []
		for e: Dictionary in p.effects:
			if expired.has(e.uid): contribs.append_array(e.contribIds)
		p["effects"] = p.effects.filter(func(e: Dictionary) -> bool: return not expired.has(e.uid))
		p["contribs"] = p.contribs.filter(func(e: Dictionary) -> bool: return not contribs.has(e.id))
	var terms: Dictionary = Merc.join_terms(ctx, c)
	if not Result.is_ok(terms): return terms
	if terms.value.supply == "arsenal": c.merc["cleansed"] = true
	return Result.success(null)
