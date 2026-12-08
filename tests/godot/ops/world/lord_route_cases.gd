extends RefCounted
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const Lords = preload("res://game/ops/world/lords.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Start = preload("res://game/ops/content/start.gd")
const Clock = preload("res://game/ops/state/clock.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Lifecycle = preload("res://game/ops/contracts/lifecycle.gd")
const Render = preload("res://game/ops/text/render.gd")

static func _activation(t: RefCounted, loaded: Dictionary) -> bool:
	var made := F.create(loaded)
	if not F.ok(t, made, "lord route initial campaign"): return false
	var f: Dictionary = made.value
	t.eq(Lords.lord_trace(f.s, f.ctx)[0].text, f.script.trace.present, "initial lord trace")
	var panel := Render.render(f.s, [], loaded.world, loaded.db)
	if not F.ok(t, panel, "lord trace real text screen"): return false
	t.eq(panel.value.panels.namedLords[0].text, f.script.trace.present, "lord trace panel")
	t.ok(panel.value.room.desc.any(func(line: String) -> bool: return f.script.trace.present in line), "lord trace in room description")
	var before := Clone.clone_value({"rng": f.s.rng, "war": f.s.warRng, "actor": f.s.actorRng})
	if not F.ok(t, before, "lord RNG snapshot"): return false
	if not F.ok(t, Lords.init_named_lords(f.s, f.ctx, "base:start/default", 1), "lord repeat initialization"): return false
	F.same(t, {"rng": f.s.rng, "war": f.s.warRng, "actor": f.s.actorRng}, before.value, "lord initialization preserves three RNG streams")
	var copy := Clone.clone_value(f.s)
	if not F.ok(t, copy, "lord wrong start clone"): return false
	copy.value.erase("namedLords")
	if not F.ok(t, Lords.init_named_lords(copy.value, Start.create_ops_ctx(copy.value, loaded.db, loaded.world), "test:start/no-script", 1), "lord other start"): return false
	t.ok(F.undefined_field(copy.value, "namedLords"), "other start named lord field is undefined")
	var calendar: Dictionary = loaded.world.require_def("calendar", f.s.calendar)
	if not F.ok(t, calendar, "lord calendar"): return false
	var candidates := Lords.northward_candidates(f.ctx, f.script, calendar.value)
	if not F.ok(t, candidates, "lord northward candidates"): return false
	t.ok(not candidates.value.is_empty() and f.lord.northwardDay in candidates.value, "chosen northward day belongs to nonempty candidates")
	for day: int in candidates.value:
		var sky := Clock.sky_at(day, calendar.value, loaded.world.all("omen"))
		if not F.ok(t, sky, "candidate sky"): return false
		t.ok(sky.value.clock.month >= f.script.windowMonths[0] and sky.value.clock.month <= f.script.windowMonths[1] and sky.value.clock.tide >= f.script.minTide, "candidate month and tide bounds")
	var repeat := F.create(loaded)
	if not F.ok(t, repeat, "same seed lord campaign"): return false
	t.eq(repeat.value.lord.northwardDay, f.lord.northwardDay, "same seed northward day")
	f = repeat.value
	if not F.ok(t, F.at_day(f, f.lord.northwardDay), "advance to northward day"): return false
	if not F.ok(t, Lords.named_lords_daily2(f.s, f.ctx), "four station northward daily2"): return false
	t.ok(f.lord.moved, "lord moved without accepted contract")
	F.same(t, f.lord.visited, [0, 1, 2, 3], "all four route stations visited")
	F.same(t, f.lord.loc, f.script.route[3].loc, "lord reaches fourth station")
	t.eq(f.lord.sinceDay, f.lord.northwardDay, "northward since day")
	t.eq(Lords.lord_trace(f.s, f.ctx)[0].text, f.script.trace.northward, "northward trace")
	t.eq(f.s.pendingContracts.size(), 3, "three pending northward contracts")
	for type: String in f.script.news.slice(0, 4):
		t.eq(f.s.log.filter(func(event: Dictionary) -> bool: return event.type == type).size(), 1, "northward news emitted once " + type)
	var event_count: int = f.s.log.size()
	if not F.ok(t, Lords.named_lords_daily2(f.s, f.ctx), "repeat northward daily2"): return false
	t.eq(f.s.log.size(), event_count, "repeated northward has no new events")
	t.eq(f.s.pendingContracts.size(), 3, "repeated northward has no new contracts")
	if not F.ok(t, Lifecycle.contracts_daily2(f.s, f.ctx), "northward contracts lifecycle"): return false
	t.eq(f.s.contracts.values().filter(func(contract: Dictionary) -> bool: return "wanchao-" in contract.template).size(), 3, "three northward contracts offered")
	if not F.ok(t, F.at_day(f, f.lord.northwardDay + f.script.observationDays + 1), "advance beyond observation"): return false
	if not F.ok(t, Lords.named_lords_daily2(f.s, f.ctx), "lord observation expiration"): return false
	t.eq(Lords.lord_trace(f.s, f.ctx)[0].text, f.script.trace.gone, "expired lord trace")
	var scout: Array = f.s.contracts.values().filter(func(contract: Dictionary) -> bool: return contract.template == f.script.contracts[0].template)
	t.ok(not scout.is_empty(), "scout contract exists")
	if scout.is_empty(): return false
	t.eq(scout[0].status, "expired", "scout contract expires with trace")
	return true

static func _rift_choice(t: RefCounted, loaded: Dictionary) -> bool:
	var left := F.create(loaded); var right := F.create(loaded)
	if not F.ok(t, left, "lord batch campaign") or not F.ok(t, right, "lord daily campaign"): return false
	var a: Dictionary = left.value; var b: Dictionary = right.value
	var day: int = a.lord.northwardDay
	var rift: Dictionary = a.s.rifts.values()[0]
	for f: Dictionary in [a, b]:
		for vector: Array in [["z-near", 1, "C", "opening"], ["a-near", -1, "B", "opening"], ["sealed", 0, "D", "sealed"]]:
			var copy := Clone.clone_value(rift)
			if not F.ok(t, copy, "northward rift clone"): return false
			var at := Loc.loc_at(f.ctx, f.script.route[3].loc.map, {"x": 132 + vector[1], "y": 92})
			if not F.ok(t, at, "northward rift location"): return false
			copy.value["id"] = vector[0]; copy.value["at"] = at.value; copy.value["width"] = vector[2]; copy.value["phase"] = vector[3]
			f.s.rifts[vector[0]] = copy.value
	if not F.ok(t, F.at_day(a, day), "batch northward date") or not F.ok(t, Lords.named_lords_daily2(a.s, a.ctx), "batch northward route"): return false
	for d: int in range(day - 2, day + 1):
		if not F.ok(t, F.at_day(b, d), "daily northward date") or not F.ok(t, Lords.named_lords_daily2(b.s, b.ctx), "daily northward route"): return false
	F.same(t, a.lord, b.lord, "batch and daily lord state identical")
	t.eq(a.lord.northRift, "a-near", "equal distance uses lexicographic rift")
	t.eq(a.s.rifts["a-near"].width, "A", "north rift width capped at A")
	t.eq(a.s.rifts["z-near"].width, "C", "other equal distance rift unchanged")
	t.eq(a.s.rifts.sealed.width, "D", "sealed closer rift unchanged")
	F.same(t, Lords.route_grades(a.s, a.script, a.lord.loc, ["D", "C"], "a-near"), ["D", "C"], "explicit boosted source rift does not stack")
	F.same(t, Lords.route_grades(a.s, a.script, a.lord.loc, ["D", "C"]), ["D", "C", "B"], "northward route adds one grade")
	F.same(t, Lords.route_grades(a.s, a.script, a.lord.loc, ["A"]), ["D", "C", "B", "A"], "route cap A")
	if not F.ok(t, F.at_day(a, day + 1), "next route day"): return false
	F.same(t, Lords.route_grades(a.s, a.script, a.lord.loc, ["D"]), ["D"], "route bonus lasts northward day only")
	var passed := F.create(loaded)
	if not F.ok(t, passed, "default northward branch campaign"): return false
	if not F.ok(t, F.at_day(passed.value, passed.value.lord.northwardDay), "default northward branch date"): return false
	if not F.ok(t, Lords.named_lords_daily2(passed.value.s, passed.value.ctx), "default northward branch"): return false
	t.eq(passed.value.lord.northBranch, "passed", "no eligible north rift uses passed branch")
	return true

static func run(t: RefCounted, _base: Dictionary, loaded: Dictionary) -> bool:
	return _activation(t, loaded) and _rift_choice(t, loaded)
