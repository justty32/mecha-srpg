extends RefCounted
const Start = preload("res://game/ops/content/start.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const E = preload("res://game/ops/world/encounter.gd")
const Move = preload("res://game/ops/world/move.gd")
const Places = preload("res://game/ops/world/places.gd")
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var initial := Clone.clone_value(base.s)
	if not initial.ok: t.ok(false, "actor initial clone"); return false
	var s: Dictionary = initial.value; var ctx := Start.create_ops_ctx(s, loaded.db, loaded.world)
	t.ok(s.actors.size() >= 40 and s.actors.size() <= 200, "opening actor population bounds")
	var keys: Array = s.actors.keys(); keys.sort()
	for id in keys:
		t.eq(Actors.actor_passable(s, ctx, s.actors[id], s.actors[id].pos.cell).value, true, "opening actor passable " + id)
	var snapshot := Clone.clone_value(s); var rng_copy := Clone.clone_value(s.actorRng)
	if not snapshot.ok or not rng_copy.ok: t.ok(false, "actor planning snapshot clone"); return false
	var actor: Dictionary = s.actors[keys[0]]; var before: Dictionary = snapshot.value; var rng: Dictionary = rng_copy.value
	var plan := Actors.plan_actor(actor, s, ctx, rng)
	t.ok(plan.ok, "actor planning succeeds")
	if not plan.ok: return false
	t.eq(Compare.first_difference(s, before), "", "planning reads world without mutation")
	var repeat := Actors.plan_actor(plan.value, s, ctx, rng); t.ok(repeat.ok, "same day planning repeat")
	t.eq(Compare.first_difference(plan.value, repeat.value), "", "same day plan idempotent")
	var bounded_copy := Clone.clone_value(s)
	if not bounded_copy.ok: t.ok(false, "actor bounded clone"); return false
	var bounded: Dictionary = bounded_copy.value; var bounded_ctx := Start.create_ops_ctx(bounded, loaded.db, loaded.world)
	for n in 200:
		var actor_copy := Clone.clone_value(actor)
		if not actor_copy.ok: t.ok(false, "actor cap fixture clone"); return false
		bounded.actors["fake-%s" % n] = actor_copy.value
	var count: int = bounded.actors.size(); var old_rng: Dictionary = bounded.actorRng.duplicate()
	t.eq(Actors.spawn_actor(bounded, bounded_ctx, {"kind": "patrol", "at": bounded.ship.pos}).value, null, "actor limit stops spawning")
	t.eq(bounded.actors.size(), count, "population cap no addition"); t.eq(bounded.actorRng, old_rng, "cap no RNG")
	initial = Clone.clone_value(base.s)
	if not initial.ok: t.ok(false, "actor contact reset clone"); return false
	s = initial.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world); s["actors"] = {}
	var spawned := Actors.spawn_actor(s, ctx, {"kind": "patrol", "at": s.ship.pos, "faction": "base:faction-ops/migrant-crew", "str": 20})
	t.ok(spawned.ok and spawned.value != null, "spawn real patrol")
	if not spawned.ok or spawned.value == null: return false
	actor = spawned.value
	t.eq(E.actor_hostile(s, ctx, actor), false, "patrol initial neutral")
	t.ok(E.check_actor_contacts(s, ctx).ok, "docked contact query"); t.eq(s.has("pendingEncounter"), false, "safely docked ignores hostile contact")
	s.ship["drifting"] = true; s.factions["base:faction-ops/migrant-crew"]["rep"] = -30
	t.eq(E.actor_hostile(s, ctx, actor), true, "patrol rep threshold")
	var ship_power := E.estimate_ship_strength(s, ctx); t.ok(ship_power.ok and ship_power.value > 0, "armed piloted ship strength")
	old_rng = s.rng.duplicate()
	var rules := Places.world_rules(ctx)
	t.eq(E.speed_check(s, ctx, 100 * rules.value.actors.evadeSpeedRatio, 100).value, true, "speed exact automatic threshold")
	t.eq(s.rng, old_rng, "automatic speed success no RNG")
	t.ok(E.check_actor_contacts(s, ctx, actor.id).ok, "hostile contact offers encounter")
	t.ok(s.get("pendingEncounter") != null, "encounter snapshot created")
	if not s.get("pendingEncounter"): return false
	t.eq(s.pendingEncounter.loc, s.ship.pos, "encounter freezes location")
	snapshot = Clone.clone_value(s)
	if not snapshot.ok: t.ok(false, "actor pending snapshot clone"); return false
	var pending_before: Dictionary = snapshot.value; t.ok(Move.move_daily3(s, ctx).ok, "encounter blocks movement"); t.eq(Compare.first_difference(s, pending_before), "", "encounter freezes state RNG")
	var options := E.encounter_options(s, ctx); t.ok(options.ok, "four options"); t.eq(options.value.size(), 4, "encounter four choices")
	t.eq(E.choose_encounter(s, ctx, 0).error, "invalid-choice", "invalid encounter choice")
	t.eq(Compare.first_difference(s, pending_before), "", "invalid choice state unchanged")
	actor["kind"] = "swarm"; actor["def"] = "base:actor/swarm"
	options = E.encounter_options(s, ctx); t.eq(options.value[2].disabled, "裂獸無法交涉", "swarm cannot parley")
	snapshot = Clone.clone_value(s)
	if not snapshot.ok: t.ok(false, "actor disabled snapshot clone"); return false
	pending_before = snapshot.value; t.eq(E.choose_encounter(s, ctx, 3).error, "choice-disabled", "disabled parley rejected"); t.eq(Compare.first_difference(s, pending_before), "", "disabled choice state unchanged")
	t.eq(E.choose_encounter(s, ctx, 4).ok, true, "fight creates battle")
	t.ok(s.get("pendingBattle") != null, "intercept pending battle")
	t.eq(s.pendingBattle.trigger, "intercept", "intercept trigger")
	return true
