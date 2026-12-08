extends RefCounted
const Fixture = preload("res://tests/godot/ops/sim/policy_fixture.gd")
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Generate = preload("res://game/ops/sortie/scenario.gd")
const Sim = preload("res://game/sim/run.gd")
const Encounter = preload("res://game/ops/world/encounter.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Grid = preload("res://game/ops/world/grid.gd")

static func run(t: RefCounted, loaded: Dictionary) -> bool:
	var made := Fixture.create(loaded)
	if not F.ok(t, made, "intercept original battle fixture"): return false
	var f: Dictionary = made.value; var pos := Clone.clone_value(f.sortie.loc)
	if not pos.ok: return false
	f.s.ship["pos"] = pos.value; f.s["actors"] = {}
	var factions: Array = f.s.factions.keys().filter(func(id: String) -> bool: return not f.s.factions[id].get("forces", {}).get("units", []).is_empty())
	t.ok(not factions.is_empty(), "real campaign force exists")
	if factions.is_empty(): return false
	var faction: String = factions[0]; var force: Dictionary = f.s.factions[faction].forces
	var ready: Array = force.units.filter(func(unit: Dictionary) -> bool: return unit.readiness > 0)
	t.ok(not ready.is_empty(), "real force ready unit exists")
	if ready.is_empty(): return false
	ready[0]["count"] += 100
	pos = Clone.clone_value(f.s.ship.pos)
	if not pos.ok: return false
	var actor := {"id": "force-enemy", "kind": "force", "faction": faction, "pos": pos.value, "mp": 60, "str": 30, "stance": "hostile", "goal": {"type": "idle"}, "born": 0, "flags": []}
	f.s.actors[actor.id] = actor
	var third := Clone.clone_value(actor); var ally := Clone.clone_value(actor)
	if not third.ok or not ally.ok: return false
	third.value.merge({"id": "third", "kind": "swarm", "faction": "third-faction", "swarm": {"rift": "rift-test", "family": "insect", "grades": ["D"]}, "str": 10}, true)
	ally.value.merge({"id": "ally", "kind": "band", "stance": "friendly"}, true)
	f.s.actors["third"] = third.value; f.s.actors["ally"] = ally.value
	var input: Dictionary = f.sortie.duplicate()
	input.merge({"contract": Undefined.value(), "rift": Undefined.value(), "trigger": "intercept", "actors": [actor.id, "third", "ally"]}, true)
	var generated := Generate.generate_scenario(f.s, f.ctx, input)
	if not F.ok(t, generated, "force swarm third ally encounter generation"): return false
	var sc: Dictionary = generated.value; var available: float = 0
	for unit: Dictionary in force.units:
		if unit.readiness > 0: available += unit.count
	t.ok(sc.slots.enemy.units.size() <= available, "enemy formation bounded by ready force count")
	t.ok(not sc.slots.third.units.is_empty(), "hostile third party materialized")
	t.ok(not sc.slots.ally.units.is_empty(), "friendly ally materialized")
	F.same(t, sc.slots.player.allies, ["ally"], "player alliance includes friendly actor")
	if not F.ok(t, Sim.scenario_to_setup(f.ctx.db, sc, sc.seed), "three sided scenario loads real battle setup"): return false
	f.s.actors.ally["str"] = 180; f.s.actors.ally["kind"] = "caravan"
	var ally2 := Clone.clone_value(f.s.actors.ally); var third2 := Clone.clone_value(f.s.actors.third)
	if not ally2.ok or not third2.ok: return false
	ally2.value["id"] = "ally2"; third2.value["id"] = "third2"
	f.s.actors["ally2"] = ally2.value; f.s.actors["third2"] = third2.value
	input.actors.append_array(["ally2", "third2"])
	generated = Generate.generate_scenario(f.s, f.ctx, input)
	if not F.ok(t, generated, "crowded mixed encounter generation"): return false
	var crowded: Dictionary = generated.value; var occupied: Dictionary = {}; var total := 0
	var referenced: Dictionary = {}
	for slot: String in crowded.slots:
		var data: Dictionary = crowded.slots[slot]; var zone: Array = crowded.ops.map.deployZones[slot]
		t.ok(zone.size() >= data.units.size(), "deployment space holds slot " + slot)
		total += data.units.size()
		for cell: Dictionary in zone:
			var key := Grid.cell_key(cell)
			t.eq(occupied.has(key), false, "mixed deployment zones disjoint " + key)
			occupied[key] = true
			t.ok(cell.x > 0 and cell.x < crowded.ops.map.width and cell.y < crowded.ops.map.height, "deployment cell inside original bounds")
		for unit: Dictionary in data.units:
			for person: Dictionary in unit.get("persons", []): referenced[person.id] = true
	t.ok(crowded.slots.ally.units.size() <= 2, "ally capacity two")
	t.ok(crowded.slots.third.units.size() <= 4, "third capacity four")
	t.ok(total <= 16, "mixed encounter total capacity sixteen")
	t.ok(crowded.ops.get("forceIds", {}).values().all(func(id: String) -> bool: return "/ally2/" not in id and "/third2/" not in id), "omitted overflow actors have no force IDs")
	t.ok(crowded.get("personStates", {}).keys().all(func(id: String) -> bool: return referenced.has(id)), "only deployed persons retained")
	if not F.ok(t, Sim.scenario_to_setup(f.ctx.db, crowded, crowded.seed), "crowded mixed scenario loads real setup"): return false
	var sent: Array = sc.ops.get("forceIds", {}).values().filter(func(id: String) -> bool: return "/force-enemy/" in id)
	t.ok(not sent.is_empty(), "source force sent units")
	var before_count: float = 0
	for unit: Dictionary in force.units: before_count += unit.count
	var result := {"winner": "player", "reason": "eliminate", "rounds": 3, "units": [], "persons": [], "loot": [], "log": {"events": 1, "hash": "manual-battle"}}
	for id: String in sent: result.units.append({"id": id, "status": "dead", "state": f.s.mechs[f.sortie.units[0].mech]})
	if not F.ok(t, Encounter.settle_encounter_actors(f.s, f.ctx, input, result), "mixed encounter source force casualties settle"): return false
	var after_count: float = 0
	for unit: Dictionary in force.units: after_count += unit.count
	t.eq(after_count, before_count - sent.size(), "exact sent dead force units deducted")
	t.ok(f.s.actors.has(actor.id), "remaining force actor survives")
	if not f.s.actors.has(actor.id): return false
	t.eq(f.s.actors[actor.id].str, Forces.strength(force, Forces.model_power(f.ctx)), "force actor strength recomputed")
	t.ok(f.s.actors[actor.id].str > 0, "remaining force strength positive")
	return true
