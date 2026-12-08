extends RefCounted

const GRADES: Array = ["D", "C", "B", "A", "S", "SS", "SSS"]

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, _actual: Variant) -> bool:
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	var ctx: Dictionary = args[1]
	var sortie: Dictionary = args[2]
	var result: Dictionary = args[3]
	var name: String = record.test
	var growth: Dictionary = ctx.db.rules.cockpit.growth
	if name.begins_with("驅動時數"):
		var selected: Dictionary = sortie.units[0]
		var entry: Dictionary = result.units[0]
		var driven: Array = entry.state.seats.values().filter(func(id: Variant) -> bool: return id != null and selected.seats.values().has(id)) if entry.state.get("core", false) else []
		for id: String in old.roster.persons:
			if not s.roster.persons.has(id): continue
			var expected: float = old.roster.persons[id].get("driveHours", 0) + (result.rounds * growth.driveHoursPerRound if driven.has(id) else 0)
			t.eq(s.roster.persons[id].get("driveHours", 0), expected, "source drive hours only seated core occupants")
	if name.begins_with("第一門檻"):
		for e: Dictionary in s.log.slice(old.log.size()):
			if e.type != "AbilityGained": continue
			var p: Dictionary = s.roster.persons[e.payload.person]
			t.eq(p.abilities.size(), 1, "source first ability threshold yields one ability")
			var frame: Dictionary = ctx.db.require_def("frame", s.mechs[sortie.units[0].mech].frame)
			if frame.ok:
				t.eq(p.maxDrivenGrade, frame.value.grade, "source maximum driven grade retained")
				var wanted: Dictionary = ctx.db.require_def("ability", growth.abilityPool[0] if frame.value.grade == "D" else growth.abilityPool[-1])
				if wanted.ok: t.eq(p.abilities, [wanted.value.id], "source D grade or S cap ability selected")
		for id: String in s.roster.persons:
			if old.roster.persons.get(id, {}).get("abilities", []).size() >= growth.abilityCap: t.eq(s.roster.persons[id].abilities.size(), growth.abilityCap, "source ability cap never expands")
	if name.begins_with("機魂能力門檻"):
		for id: String in old.roster.persons:
			if not s.roster.persons.has(id): continue
			var p: Dictionary = s.roster.persons[id]
			if not p.has("driveHours"): continue
			var reached: bool = p.driveHours * growth.soulGrowthFactor >= growth.abilityHours[0]
			t.eq(p.get("abilities", []).size(), 1 if reached else 0, "source soul growth factor threshold")
	if name.begins_with("AI 醒魂機率一"):
		t.eq(s.roster.persons.size(), old.roster.persons.size() + 1, "source AI awakening adds one soul")
		var events: Array = s.log.slice(old.log.size()).filter(func(e: Dictionary) -> bool: return e.type == "SoulAwakened")
		t.eq(events.size(), 1, "source AI awakening event once")
		if not events.is_empty():
			var id: String = events[0].payload.person
			var mech: String = events[0].payload.mech
			t.eq(s.roster.persons[id].def, growth.awakenSoulTemplate, "source awakened soul template")
			t.eq(s.roster.employment[id].role, "pilot", "source awakened employment pilot")
			t.ok(not s.roster.names[id].is_empty(), "source awakened soul registry name")
			t.eq(s.mechs[mech].seats.soul, id, "source awakened soul enters empty soul seat")
			t.eq(s.roster.persons[id].seat.mech, mech, "source awakened soul seat backlink")
			t.eq(s.mechs[mech].aiBattles, 0, "source AI battle counter resets")
			t.eq(s.mechs[mech].crew, "ai", "source AI crew retained")
	if name.begins_with("AI 醒魂機率零"):
		t.eq(s.log.filter(func(e: Dictionary) -> bool: return e.type == "SoulAwakened").size(), 0, "source zero chance or false awakening condition")
		if s.clock.tide < 3 and not result.units.any(func(u: Dictionary) -> bool:
			var frame: Variant = ctx.db.get_def("frame", u.state.frame)
			return frame != null and frame.cls == "ancient"):
			t.eq(s.rng, old.rng, "source no tide or ancient trigger consumes no awaken RNG")
	return true
