extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Omens = preload("res://game/ops/state/omens.gd")
const Names = preload("res://game/ops/crew/names.gd")
const GRADES: Array = ["D", "C", "B", "A", "S", "SS", "SSS"]

static func cockpit_growth(s: Dictionary, ctx: Dictionary, sortie: Dictionary, result: Dictionary) -> Dictionary:
	var growth: Variant = ctx.db.rules.get("cockpit", {}).get("growth")
	if growth == null: return Result.success(null)
	var ordered: Array = sortie.units.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.mech < b.mech)
	var driven: Array = []
	var tide: bool = s.clock.get("tide", 0) >= Omens.GREAT_TIDE
	var ancient: bool = false
	for u: Dictionary in result.units:
		var def: Variant = ctx.db.get_def("frame", u.state.frame)
		if def != null and def.cls == "ancient": ancient = true; break
	for index: int in range(ordered.size()):
		var selected: Dictionary = ordered[index]
		var entry: Variant = null
		for u: Dictionary in result.units:
			if u.id == selected.mech or u.id == "player-%s" % index: entry = u; break
		var mech: Variant = s.mechs.get(selected.mech)
		if entry == null or mech == null or not entry.state.get("core", false): continue
		var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
		if not Result.is_ok(frame): return frame
		var body: Dictionary = ctx.db.require_def("bodyplan", frame.value.bodyPlan)
		if not Result.is_ok(body): return body
		var seats: Array = []
		for p: Dictionary in body.value.parts: seats.append_array(p.get("seats", []))
		var ids: Array = entry.state.seats.values().filter(func(id: Variant) -> bool: return id != null and id != ""); ids.sort()
		for id: String in ids:
			var p: Variant = s.roster.persons.get(id)
			if p == null or driven.has(id) or not selected.seats.values().has(id) or (p.pools.has("hp") and p.pools.hp.cur <= 0): continue
			var def: Dictionary = ctx.db.require_def("person", p.def)
			if not Result.is_ok(def): return def
			if not ["human", "soul"].has(def.value.kind): continue
			driven.append(id)
			p["driveHours"] = p.get("driveHours", 0) + result.rounds * growth.driveHoursPerRound
			p["maxDrivenGrade"] = GRADES[maxi(GRADES.find(p.get("maxDrivenGrade", "D")), GRADES.find(frame.value.grade))]
			var owned: Array = []
			var abilities: Array = def.value.get("abilities", []).duplicate(); abilities.append_array(p.get("abilities", []))
			for ability_id: String in abilities:
				var ability: Dictionary = ctx.db.require_def("ability", ability_id)
				if not Result.is_ok(ability): return ability
				if not owned.has(ability.value.id): owned.append(ability.value.id)
			var hours: float = p.driveHours * (growth.soulGrowthFactor if def.value.kind == "soul" else 1)
			var grade: int = mini(GRADES.find(p.maxDrivenGrade), GRADES.find(growth.abilityGradeCap))
			if owned.size() >= growth.abilityCap or hours < (growth.abilityHours[owned.size()] if owned.size() < growth.abilityHours.size() else INF): continue
			var pool: Array = []
			for ability_id: String in growth.abilityPool:
				var ability: Dictionary = ctx.db.require_def("ability", ability_id)
				if not Result.is_ok(ability): return ability
				if not pool.has(ability.value.id): pool.append(ability.value.id)
			pool.sort()
			var eligible: Array = []
			for ability_id: String in pool:
				if owned.has(ability_id): continue
				var ability: Dictionary = ctx.db.require_def("ability", ability_id)
				if not Result.is_ok(ability): return ability
				if GRADES.find(ability.value.get("grade", "D")) <= grade: eligible.append(ability_id)
			if eligible.is_empty(): continue
			var draw: Dictionary = Rng.next_int(s.rng, eligible.size())
			if not Result.is_ok(draw): return draw
			var ability_id: String = eligible[draw.value]
			p["abilities"] = p.get("abilities", []).duplicate(); p.abilities.append(ability_id)
			var emitted: Dictionary = ctx.emit.call("AbilityGained", {"person": id, "ability": ability_id})
			if not Result.is_ok(emitted): return emitted
		if selected.get("crew") != "ai" or not ["alive", "retreated", "derelict-recovered"].has(entry.status): continue
		mech["crew"] = "ai"; mech["aiBattles"] = mech.get("aiBattles", 0) + 1
		if mech.aiBattles < growth.awakenMinAiBattles: continue
		var tide_hit: bool = tide and Rng.chance(s.rng, growth.awakenChanceTide)
		var ancient_hit: bool = ancient and Rng.chance(s.rng, growth.awakenChanceAncient)
		if not tide_hit and not ancient_hit: continue
		var identity: Dictionary = Ids.next_id(s, "person")
		if not Result.is_ok(identity): return identity
		var id: String = identity.value
		var created: Dictionary = load("res://game/ops/content/instantiate.gd").instantiate_person(ctx.db, id, growth.awakenSoulTemplate)
		if not Result.is_ok(created): return created
		var soul: Dictionary = created.value
		s.roster.persons[id] = soul; s.roster.employment[id] = {"since": s.clock.day, "wage": 0, "owed": 0, "mood": 0, "role": "pilot"}
		var named: Dictionary = Names.register_person_name(s, ctx, id)
		if not Result.is_ok(named): return named
		var seat: Variant = null
		for candidate: Dictionary in seats:
			if candidate.accepts.has("soul") and mech.seats.get(candidate.id) == null: seat = candidate; break
		if seat != null:
			mech.seats[seat.id] = id; soul["seat"] = {"mech": mech.id, "role": "soul"}; s.roster.employment[id]["seat"] = mech.id
			var human: bool = false
			for pid: Variant in mech.seats.values():
				if pid == null or pid == "": continue
				var def: Dictionary = ctx.db.require_def("person", s.roster.persons[pid].def)
				if not Result.is_ok(def): return def
				if def.value.kind == "human": human = true; break
			mech["controlMode"] = "shared" if human else "soul"
		mech["aiBattles"] = 0
		var emitted: Dictionary = ctx.emit.call("SoulAwakened", {"mech": mech.id, "person": id})
		if not Result.is_ok(emitted): return emitted
	return Result.success(null)
