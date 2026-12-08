extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Roster = preload("res://game/ops/crew/roster.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Places = preload("res://game/ops/world/places.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func recruits_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if s.clock.phase != "neap": return Result.success(null)
	for pool: Dictionary in ctx.world.all("recruit"):
		if s.get("crew", {}).get("recruitDays", {}).get(pool.id) == s.clock.day: continue
		var rt: Dictionary = Shared.crew(s)
		var ids: Array = rt.candidates.keys(); ids.sort()
		for id: String in ids:
			if rt.candidates[id].pool == pool.id: rt.candidates.erase(id)
		var used: Array = []
		for p: Dictionary in s.roster.persons.values(): used.append(p.def)
		for c: Dictionary in rt.candidates.values(): used.append(c.person.def)
		var sorted: Array = pool.sources.duplicate(); sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.background < b.background)
		var sources: Array = []
		for source: Dictionary in sorted:
			var bg: Dictionary = ctx.world.require_def("background", source.background)
			if not Result.is_ok(bg): return bg
			var weight: Dictionary = Cond.eval_ops_num(s, ctx, source.weight)
			if not Result.is_ok(weight): return weight
			if weight.value <= 0 or not bg.value.has("person"): continue
			var person: Variant = ctx.db.get_def("person", bg.value.person)
			if person != null and person.kind == "human" and not used.has(person.id): sources.append({"def": bg.value, "weight": weight.value})
		for _i: int in range(pool.size):
			if sources.is_empty(): break
			var draw: Dictionary = Rng.pick_weighted(s.rng, sources, func(v: Dictionary) -> float: return v.weight)
			if not Result.is_ok(draw): return draw
			var bg: Dictionary = draw.value.def
			var identity: Dictionary = Ids.next_id(s, "candidate")
			if not Result.is_ok(identity): return identity
			var id: String = identity.value
			var created: Dictionary = load("res://game/ops/content/instantiate.gd").instantiate_person(ctx.db, id, bg.person)
			if not Result.is_ok(created): return created
			var person: Dictionary = created.value
			used.append(person.def)
			for j: int in range(sources.size() - 1, -1, -1):
				var def: Dictionary = ctx.db.require_def("person", sources[j].def.person)
				if not Result.is_ok(def): return def
				if def.value.id == person.def: sources.remove_at(j)
			var attrs: Array = bg.attrRanges.keys(); attrs.sort()
			for attr: String in attrs:
				var roll: Dictionary = Rng.roll_int(s.rng, bg.attrRanges[attr][0], bg.attrRanges[attr][1])
				if not Result.is_ok(roll): return roll
				person.attrsBase[attr] = roll.value
			var place: Dictionary = Places.require_place(s, ctx, pool.place)
			if not Result.is_ok(place): return place
			var fee: Dictionary = Cond.eval_ops_num(s, ctx, bg.hireFee)
			if not Result.is_ok(fee): return fee
			var cfg: Dictionary = Shared.rules(ctx)
			if not Result.is_ok(cfg): return cfg
			var wage: Dictionary = Cond.eval_ops_num(s, ctx, bg.wageMult)
			if not Result.is_ok(wage): return wage
			rt.candidates[id] = {"id": id, "pool": pool.id, "place": place.value.id, "background": bg.id, "culture": bg.culture, "person": person, "fee": fee.value, "wage": cfg.value.wageBase * wage.value, "traits": bg.get("traits", []).duplicate()}
		rt.recruitDays[pool.id] = s.clock.day
	return Result.success(null)

static func cmd_hire(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var candidate: Variant = s.get("crew", {}).get("candidates", {}).get(cmd.candidate)
	if candidate == null: return Shared.fail("unknown-candidate")
	for flag: String in s.places.get(candidate.place, {}).get("flags", []):
		if ["recovering", "blight-lost"].has(flag): return Shared.fail("recovering")
	var docked: Dictionary = load("res://game/ops/world/move.gd").is_docked(s, ctx, candidate.place)
	if not Result.is_ok(docked): return docked
	if not docked.value: return Shared.fail("not-docked")
	if s.roster.persons.size() >= s.ship.capacity.berths: return Shared.fail("no-berth")
	if candidate.fee < 0 or candidate.wage < 0 or not is_finite(candidate.fee + candidate.wage): return Shared.fail("invalid-terms")
	if s.ledger.balances.cash < candidate.fee: return Shared.fail("insufficient-cash")
	var identity: Dictionary = Ids.next_id(s, "person")
	if not Result.is_ok(identity): return identity
	var id: String = identity.value
	var copied: Dictionary = Clone.clone_value(candidate.person)
	if not Result.is_ok(copied): return copied
	var person: Dictionary = copied.value; person["id"] = id
	s.roster.persons[id] = person; s.roster.employment[id] = Shared.employment(s, candidate.wage)
	Shared.crew(s).cultures[id] = candidate.culture
	for effect: String in candidate.traits:
		var applied: Dictionary = Roster.apply_person_trait(s, ctx, id, effect)
		if not Result.is_ok(applied): return applied
	var prepared: Dictionary = Roster.prepare_growth(s, ctx, id)
	if not Result.is_ok(prepared): return prepared
	var spent: Dictionary = Shared.expense(s, ctx, "cash", candidate.fee, "Hired", {"person": id, "candidate": cmd.candidate})
	if not Result.is_ok(spent): return spent
	if candidate.fee == 0:
		var emitted: Dictionary = ctx.emit.call("Hired", {"person": id, "candidate": cmd.candidate})
		if not Result.is_ok(emitted): return emitted
	if s.ship.rooms.has("galley"): s.ship.rooms.galley.persons.append(id)
	Shared.crew(s).candidates.erase(cmd.candidate)
	return Shared.ok()

static func cmd_fire(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	if not s.roster.persons.has(cmd.person): return Shared.fail("unknown-person")
	for bond: Dictionary in s.get("crew", {}).get("bonds", {}).values():
		if bond.person == cmd.person: return Shared.fail("seat-locked")
	var owed: float = s.roster.employment.get(cmd.person, {}).get("owed", 0)
	if s.ledger.balances.cash < owed: return Shared.fail("unpaid-wages")
	var spent: Dictionary = Shared.expense(s, ctx, "cash", owed, "WagePaid", {"person": cmd.person, "amount": owed})
	if not Result.is_ok(spent): return spent
	var left: Dictionary = Roster.leave(s, ctx, cmd.person)
	return Shared.ok() if Result.is_ok(left) else left
