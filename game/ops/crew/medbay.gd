extends RefCounted

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")

static func medbay_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var cfg_result: Dictionary = Shared.rules(ctx)
	if not Result.is_ok(cfg_result): return cfg_result
	var cfg: Dictionary = cfg_result.value
	var ids: Array = s.roster.employment.keys(); ids.sort()
	var roles: Array = []
	for id: String in ids: roles.append(s.roster.employment[id].role)
	ids = s.roster.persons.keys(); ids.sort()
	for id: String in ids:
		var p: Dictionary = s.roster.persons[id]
		var found: Dictionary = ctx.db.require_def("person", p.def)
		if not Result.is_ok(found): return found
		var soul: bool = found.value.kind == "soul"
		var healer: bool = roles.has("technician" if soul else "medic")
		var mult: float = cfg.medicMult if healer else (cfg.medbayMult if s.ship.rooms.has("medbay") else 1)
		if p.pools.has("hp") and p.pools.hp.cur > 0: p.pools.hp["cur"] = min(p.pools.hp.max, p.pools.hp.cur + cfg.hpRegen * mult)
		var expired: Array = []
		for effect: Dictionary in p.effects:
			found = ctx.db.require_def("effect", effect.effect)
			if not Result.is_ok(found): return found
			var def: Dictionary = found.value
			if not def.tags.has("injury:temporary") or def.clock.kind != "days" or effect.remaining == null or (soul and not healer): continue
			effect["remaining"] = max(0, effect.remaining - 1)
			if effect.remaining == 0: expired.append(effect.uid)
		var contribs: Array = []
		for e: Dictionary in p.effects:
			if expired.has(e.uid): contribs.append_array(e.contribIds)
		p["effects"] = p.effects.filter(func(e: Dictionary) -> bool: return not expired.has(e.uid))
		p["contribs"] = p.contribs.filter(func(c: Dictionary) -> bool: return not contribs.has(c.id))
	return Result.success(null)
