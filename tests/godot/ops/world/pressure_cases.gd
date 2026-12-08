extends RefCounted
const Clone = preload("res://game/core/clone_state.gd")
const Start = preload("res://game/ops/content/start.gd")
const Pressure = preload("res://game/ops/world/pressure.gd")
const Places = preload("res://game/ops/world/places.gd")
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var copied := Clone.clone_value(base.s)
	if not copied.ok: t.ok(false, "pressure ordinary fixture clone"); return false
	var state: Dictionary = copied.value
	var ctx := Start.create_ops_ctx(state, loaded.db, loaded.world)
	var added := Fixture.add_rift(state, ctx)
	if not added.ok: t.ok(false, "pressure ordinary fixture rift"); return false
	if not Fixture.day(state, ctx, 2).ok: t.ok(false, "pressure ordinary fixture day"); return false
	var rng := Clone.clone_value(state.rng)
	if not rng.ok: t.ok(false, "pressure before RNG clone"); return false
	var advanced := Pressure.pressure_daily2(state, ctx)
	t.ok(advanced.ok, "pressure：每日與蝕域月累積；平日不開裂縫")
	if not advanced.ok: return false
	var rules := Places.world_rules(ctx)
	var calendar: Dictionary = loaded.world.require_def("calendar", state.calendar)
	if not rules.ok or not calendar.ok: t.ok(false, "pressure formal rules/calendar"); return false
	t.eq(state.pressure, rules.value.pressure.daily + float(rules.value.pressure.blightPerMonth) / calendar.value.daysPerMonth, "ordinary pressure exact daily plus monthly blight")
	t.eq(state.rifts.size(), 1, "ordinary pressure does not open another rift")
	t.eq(Compare.first_difference(state.rng, rng.value), "", "ordinary pressure RNG unchanged")
	t.eq(Pressure.poisson(state.rng, 0).value, 0, "Poisson zero")
	t.eq(Pressure.poisson(state.rng, -1).ok, false, "Poisson negative rejects")
	var states: Array = []
	for index in 2:
		copied = Clone.clone_value(base.s)
		if not copied.ok: t.ok(false, "pressure spring fixture clone"); return false
		state = copied.value
		ctx = Start.create_ops_ctx(state, loaded.db, loaded.world)
		state["pressure"] = 40000
		if not Fixture.day(state, ctx, 14).ok: t.ok(false, "pressure spring fixture day"); return false
		advanced = Pressure.pressure_daily2(state, ctx)
		t.ok(advanced.ok, "spring high pressure run " + str(index))
		if not advanced.ok: return false
		states.append(state)
	t.eq(Compare.first_difference(states[0], states[1]), "", "pressure：大潮泊松與落點可重播、落點不重疊")
	var rifts: Array = states[0].rifts.values()
	t.ok(not rifts.is_empty(), "spring high pressure opens rifts")
	var sites: Dictionary = {}
	for rift: Dictionary in rifts:
		sites[rift.site] = true
		t.ok(states[0].places.has(rift.site), "spring rift references an actual place")
		t.eq(rift.phase, "opening", "spring rift opens in opening phase")
		t.ok(rift.width in ["D", "C", "B", "A", "S"], "spring rift width enum")
	t.eq(sites.size(), rifts.size(), "spring rift sites never overlap")
	return true
