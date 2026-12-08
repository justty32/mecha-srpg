extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Exits = preload("res://game/sim/exits.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")
const Session = preload("res://game/sim/session.gd")
const NumExpr = preload("res://game/core/numexpr.gd")
const ContentDb = preload("res://game/content/content_db.gd")
const Worker = preload("res://game/sim/probe_worker.gd")
const ScenarioId := "scenario/skirmish-whitegloves"
const NestId := "scenario/rift-edge-nest"
const Combined := "scenario/combined-arms-battlefield"


static func dynamic_setup(t: Variant, db: Variant) -> bool:
	var scenario: Dictionary = db.get_def("scenario", ScenarioId).duplicate(true)
	var map: Dictionary = db.get_def("map", scenario.map).duplicate(true)
	map["exitsBySlot"] = {"player": [], "third": [{"x": 0, "y": 0}]}
	scenario["mapDef"] = map
	var first: Dictionary = scenario.slots.player.units[0].persons[0]
	scenario["personStates"] = {first.id: {"id": "campaign-pilot", "def": first.id, "pools": {},
		"effects": [], "contribs": [], "morale": "steady", "will": {"burden": 5, "resonance": {}}, "attrsBase": {}, "xp": 23,
		"level": 1, "abilities": [], "driveHours": 0, "maxDrivenGrade": "C", "seat": {"unit": "previous"}}}
	var built := Run.scenario_to_setup(db, scenario, 1)
	t.ok(Result.is_ok(built), "dynamic scenario: " + str(built.get("error", "")))
	if not Result.is_ok(built):
		return false
	var setup: Dictionary = built.value.setup
	t.eq(setup.units.size(), 8, "eight scenario spawns")
	var occupied: Dictionary = {}
	for unit in setup.units:
		t.ok(not occupied.has(unit.pos), "zone deployment distinct")
		occupied[unit.pos.duplicate()] = true
		t.ok(map.deployZones[unit.owner].any(func(cell: Dictionary) -> bool: return cell.x == unit.pos.x and cell.y == unit.pos.y), "zone deployment")
	var pilot: Dictionary = setup.units.filter(func(unit: Dictionary) -> bool: return unit.id == "player-0")[0].persons[0]
	t.eq(pilot.id, "campaign-pilot", "campaign pilot identity")
	t.eq(pilot.state.xp, 23, "campaign pilot xp")
	t.eq(pilot.state.driveHours, 0, "campaign zero drive hours")
	t.eq(pilot.state.abilities, [], "campaign empty learned abilities")
	t.eq(pilot.state.has("seat"), false, "campaign seat replaced by scenario seat")
	pilot.state["xp"] = 99
	t.eq(scenario.personStates[first.id].xp, 23, "instance independent from campaign")
	t.eq(setup.map.exitsBySlot.player, [], "explicit empty exits")
	Oracle.match_full(t, setup.map.exitsBySlot.enemy, Exits.edge_cells(map.width, map.height, "right"), "enemy edge derivation")
	Oracle.match_full(t, setup.map.deployZones, map.deployZones, "deployment passed to runtime")
	var runtime: Dictionary = Rules.create_battle(db, setup, 1)
	t.ok(Result.is_ok(runtime), "dynamic battle " + str(runtime.get("error", "")))
	if not Result.is_ok(runtime):
		return false
	Oracle.match_full(t, runtime.value.rt.exitsBySlot, setup.map.exitsBySlot, "runtime exits")
	setup.map.exitsBySlot.third[0]["x"] = 1
	t.eq(runtime.value.rt.exitsBySlot.third[0].x, 0, "runtime owns its exits")
	t.eq(map.exitsBySlot.third[0].x, 0, "map retains input exits")
	t.eq(map.exitsBySlot.has("enemy"), false, "map receives no derived slot")
	var compact: Dictionary = scenario.duplicate(true)
	compact.mapDef["cells"] = {"rle": "%d." % (int(map.width) * int(map.height))}
	t.ok(Result.is_ok(Run.scenario_to_setup(db, compact, 1)), "valid RLE")
	compact.mapDef["cells"] = {"rle": "123456789."}
	t.eq(Run.scenario_to_setup(db, compact, 1).get("error"), "RLE 超出地圖大小", "oversized RLE")
	compact.mapDef["cells"] = {"rle": "0."}
	t.eq(Run.scenario_to_setup(db, compact, 1).get("error"), "非法 RLE", "invalid RLE")
	t.eq(Run.scenario_to_setup(db, scenario, 1, {"rounds": 0}).get("error"), "rounds 必須是正整數", "reject zero rounds")
	return true


static func allied_objectives(t: Variant, db: Variant) -> bool:
	var built := Run.scenario_to_setup(db, NestId, 1)
	if not Result.is_ok(built):
		t.eq(built.get("error"), null, "nest scenario")
		return false
	var setup: Dictionary = built.value.setup
	var ally: Dictionary = setup.units.filter(func(unit: Dictionary) -> bool: return unit.id == "ally-0")[0]
	ally["components"] = {"right-weapon": "component/autocannon-30"}
	var battle: Dictionary = Rules.create_battle(db, setup, 1)
	if not Result.is_ok(battle):
		t.eq(battle.get("error"), null, "nest battle")
		return false
	var state: Dictionary = battle.value
	var ctx: Dictionary = {"db": db, "s": state}
	var objective: Dictionary = setup.objectives[0]
	t.eq(objective.params.units, ["enemy-0"], "killTarget resolution")
	t.eq(Rules.hostile(ctx, "player-0", "ally-0"), false, "ally nonhostile")
	t.eq(Rules.hostile(ctx, "ally-0", "player-0"), false, "ally symmetric")
	t.eq(Rules.hostile(ctx, "player-0", "enemy-0"), true, "enemy hostile")
	t.eq(Rules.hostile_slots(ctx, "berserk", "berserk"), true, "berserk same slot")
	var rejected: Variant = Rules.check_ability(ctx, "ally-0", "ability/burst-30", {"unit": "player-0"})
	t.ok(rejected is Dictionary and rejected.get("code") == "bad-target", "friendly no rejection")
	var old: Dictionary = state.duplicate(true)
	old.rt.erase("allies")
	t.eq(Rules.hostile({"db": db, "s": old}, "player-0", "ally-0"), true, "old save hostility fallback")
	var world_snapshot := Worker.snapshot_db(db).duplicate(true)
	world_snapshot[3].faction["base:faction/selene-whitegloves"].relations["base:faction/migrant-crew"] = "ally"
	var world_db := ContentDb.create_content_db(world_snapshot[0], world_snapshot[1], world_snapshot[2], world_snapshot[3])
	t.ok(Result.is_ok(world_db), "create world relationship fixture content database")
	if not Result.is_ok(world_db):
		return false
	var world_build := Run.scenario_to_setup(world_db.value, ScenarioId, 1)
	if not Result.is_ok(world_build):
		t.eq(world_build.get("error"), null, "world relation build")
		return false
	t.eq(world_build.value.setup.allies.enemy, ["player"], "world ally forward")
	t.eq(world_build.value.setup.allies.player, ["enemy"], "world ally reverse")
	t.eq(Rules.objective_done(ctx, objective), false, "target alive")
	state.rt.unitStatus["enemy-0"] = "dead"
	Rules.dispatch_signal(ctx, "unitDied", {"unit": "enemy-0", "killer": "player-0"})
	Oracle.match_full(t, state.rt.outcome, {"winner": "player", "reason": "killTarget"}, "death signal outcome")
	var elimin := {"kind": "eliminate", "params": {}, "for": "player", "onComplete": "win"}
	t.eq(Rules.objective_done(ctx, elimin), false, "eliminate other active foes")
	for unit in state.units.values():
		if unit.owner == "enemy":
			state.rt.unitStatus[unit.id] = "dead"
	t.eq(Rules.objective_done(ctx, elimin), true, "eliminate ignores allies")
	elimin.params["slots"] = ["ally"]
	t.eq(Rules.objective_done(ctx, elimin), false, "eliminate explicit ally honored")
	var scenario: Dictionary = db.get_def("scenario", NestId).duplicate(true)
	scenario.objectives[0].params["target"] = "base:monster/reaper-c"
	var duplicates := Run.scenario_to_setup(db, scenario, 1)
	if not Result.is_ok(duplicates):
		return false
	var multiple: Dictionary = duplicates.value.setup.objectives[0]
	t.eq(multiple.params.units, ["enemy-1", "enemy-2", "enemy-3"], "multi target ordering")
	multiple.params["unit"] = "ally-0"
	t.eq(Rules.objective_done(ctx, multiple), false, "all unit and units targets must die")
	state.rt.unitStatus["ally-0"] = "dead"
	t.eq(Rules.objective_done(ctx, multiple), true, "all targeted units dead")
	scenario.objectives[0].params["target"] = "enemy-0"
	var direct := Run.scenario_to_setup(db, scenario, 1)
	if not Result.is_ok(direct):
		return false
	t.eq(direct.value.setup.objectives[0].params.unit, "enemy-0", "direct target instance")
	scenario.objectives[0].params["target"] = "missing-unit"
	var unchanged: Dictionary = scenario.duplicate(true)
	t.eq(Run.scenario_to_setup(db, scenario, 1).get("error"), "objective 目標不存在：missing-unit", "unknown target")
	Oracle.match_full(t, scenario, unchanged, "target lookup preserves source")
	return true


static func terrain_and_weapons(t: Variant, db: Variant, golden_db: Variant) -> bool:
	var sc: Dictionary = {"id": "scenario/seams", "map": "rtest:map/seams-globals", "objectives": [],
		"slots": {"player": {"faction": "faction/migrant-crew", "units": [{"mech": "frame/infantry", "at": "zone"}]}}}
	var built := Run.scenario_to_setup(golden_db, sc, 1)
	if not Result.is_ok(built):
		t.eq(built.get("error"), null, "globals setup")
		return false
	var made: Dictionary = Rules.create_battle(golden_db, built.value.setup, 1)
	if not Result.is_ok(made):
		return false
	var state: Dictionary = made.value
	state["round"] = 3
	var ctx: Dictionary = {"db": golden_db, "s": state}
	var eval_ctx: Variant = Rules.eval_ctx_for(ctx, {})
	var hp: Variant = golden_db.get_def("terrain", "terrain/ruin-wall").destructible.hp
	Oracle.match_full(t, state.map.featureHp, {"1,0": 17, "2,0": hp, "3,0": hp, "0,1": 0}, "feature hp precedence")
	Oracle.match_full(t, NumExpr.eval_num({"ref": "battle.tide"}, eval_ctx), Result.success(7), "tide at round three")
	Oracle.match_full(t, NumExpr.eval_num({"ref": "battle.light"}, eval_ctx), Result.success(0.4), "light global")
	state["round"] = 4
	Oracle.match_full(t, NumExpr.eval_num({"ref": "battle.tide"}, eval_ctx), Result.success(9), "tide dynamically updated")
	state.rt.globals["tide"] = {"ref": "battle.light"}
	t.ok(not Result.is_ok(NumExpr.eval_num({"ref": "battle.tide"}, eval_ctx)), "invalid tide path")
	state.rt.erase("globals")
	Oracle.match_full(t, NumExpr.eval_num({"ref": "battle.tide"}, eval_ctx), Result.success(0), "old global fallback")
	var fill: Dictionary = {"id": "fill", "map": {"width": 2, "height": 2, "exits": [], "fill": "terrain/ruin-wall",
		"cells": [{"at": {"x": 1, "y": 1}, "terrain": "terrain/plain"}]}, "units": [], "objectives": []}
	var filled: Dictionary = Rules.create_battle(db, fill, 1)
	if not Result.is_ok(filled):
		return false
	Oracle.match_full(t, filled.value.map.featureHp, {"0,0": hp, "1,0": hp, "0,1": hp}, "destructible fill")
	for lob in [false, true]:
		var combined := Run.scenario_to_setup(db, Combined, 2108)
		if not Result.is_ok(combined):
			return false
		if lob:
			for unit in combined.value.setup.units:
				if unit.id == "player-0":
					unit["pos"] = {"x": 5, "y": 6}
				if unit.id == "enemy-4":
					unit["pos"] = {"x": 10, "y": 6}
		var created := Session.create_session({"db": db, "sim": combined.value, "seed": 2108, "human": ["player", "enemy"]})
		if not Result.is_ok(created):
			t.eq(created.get("error"), null, "combined session")
			return false
		var session: Variant = created.value
		for index in range(20):
			if session.current_actor() == "player-0":
				break
			var turn: Dictionary = session.submit({"kind": "end", "actor": session.current_actor()})
			if not turn.ok:
				return false
		t.eq(session.current_actor(), "player-0", "combined actor")
		if lob:
			var blocked: Dictionary = session.preview({"kind": "useAbility", "actor": "player-0",
				"ability": "ability/burst-30", "target": {"unit": "enemy-4"}})
			t.eq(blocked.result.get("rejection", {}).get("code"), "no-los", "direct fire blocked")
			var ammo: Variant = session.state.units["player-0"].pools["star-shell"].cur
			var reply: Dictionary = session.submit({"kind": "useAbility", "actor": "player-0",
				"ability": "ability/mx-falling-star", "target": {"cell": {"x": 10, "y": 6}}})
			t.eq(reply.ok, true, "mortar over wall")
			t.eq(session.state.units["player-0"].pools["star-shell"].cur, ammo - 1, "mortar consumes ammo")
		else:
			var before: Variant = session.state.map.featureHp["9,6"]
			var command := {"kind": "useAbility", "actor": "player-0", "ability": "ability/burst-30", "target": {"cell": {"x": 9, "y": 6}}}
			t.eq(session.preview(command).result.ok, true, "wall preview accepted")
			t.eq(session.state.map.featureHp["9,6"], before, "wall preview unchanged")
			var reply: Dictionary = session.submit(command)
			t.eq(reply.ok, true, "wall fire accepted")
			t.ok(session.state.map.featureHp["9,6"] < before, "wall damaged")
	return true
