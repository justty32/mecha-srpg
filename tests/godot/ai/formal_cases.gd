extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Policy = preload("res://game/ai/policy.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Score = preload("res://game/ai/score.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Query = preload("res://game/ai/rules_query.gd")

const SCENARIO := "scenario/skirmish-whitegloves"

class ProfileQuery:
	extends "res://game/ai/adapters/rules_adapter.gd"
	var replace := false
	var profile: Variant

	func frame_ai_profile(s: Dictionary, id: String) -> Variant:
		return profile if replace else super.frame_ai_profile(s, id)


static func run(t: RefCounted) -> bool:
	var loaded := Oracle.load_base()
	t.eq(loaded.errors, [], "正式 AI 內容")
	if not loaded.errors.is_empty():
		return false
	var db: Variant = loaded.db
	var cases: Dictionary = {
		"roles": _roles,
		"profile": _profiles,
		"round20": _formal_battle.bind(20),
		"round60": _formal_battle.bind(60),
	}
	var selected: Array[String] = []
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ai-formal-case="):
			var name := arg.trim_prefix("--ai-formal-case=")
			if not cases.has(name):
				t.ok(false, "未知正式 AI 案例 " + name)
				return false
			if name not in selected:
				selected.append(name)
	if selected.is_empty():
		selected.assign(cases.keys())
	var all_completed := true
	for name: String in selected:
		print("AI FORMAL BEGIN ", name)
		var run_case: Callable = cases[name]
		var completed: bool = run_case.call(t, db)
		print("AI FORMAL END ", name, " completed=", completed)
		all_completed = all_completed and completed
	return all_completed


static func _profiles(t: RefCounted, db: Variant) -> bool:
	var ids := Ai.policy_ids()
	for profile: Dictionary in db.all("aiprofile"):
		t.ok(profile.policy in ids, profile.id + " 正式策略已登記")
	return _default_profile(t, db)


static func _default_profile(t: RefCounted, db: Variant) -> bool:
	var found: Dictionary = db.require_def("scenario", SCENARIO)
	if not Result.is_ok(found):
		return false
	var scenario: Dictionary = found.value
	var sim := Run.scenario_to_setup(db, scenario.id, 1)
	if not Result.is_ok(sim):
		t.eq(sim.get("error"), "", "4v4 正式轉換")
		return false
	var result: Variant = Rules.create_battle(db, sim.value.setup, 1)
	if not Result.is_ok(result):
		t.eq(result.get("error"), "", "4v4 正式戰鬥建立")
		return false
	var ctx := {"db": db, "s": result.value}
	t.eq(scenario.rounds, 20, "4v4 原輪數")
	t.eq(sim.value.setup.noRetreat, true, "4v4 setup 禁撤")
	t.eq(ctx.s.rt.noRetreat, true, "4v4 建立後禁撤")
	t.eq(sim.value.setup.rules.scriptedAccuracyBase, 45, "4v4 無人機準度覆寫")
	for slot: String in ["player", "enemy"]:
		t.eq(scenario.slots[slot].units.size(), 4, "4v4 " + slot)
		t.eq(scenario.slots[slot].ai, "base:aiprofile/demo-hardclash", "4v4 正式積極 profile")
		t.eq(sim.value.slotProfiles[slot].policy, "tactical", "4v4 正式 tactical")
		t.eq(sim.value.slotProfiles[slot].params.band, 1, "4v4 band 1")
	for unit: Dictionary in scenario.slots.enemy.units:
		t.eq([unit.mech, unit.core, unit.crew], ["base:frame/moji-tern", false, "remote"], "4v4 敵方遙控")
	var pid: Variant = Rules.commander_of(ctx, "player-0")
	if Query.failed(pid) or pid == null:
		return false
	var pilot := {"unit": "player-0", "person": pid}
	var accuracy: Variant = Rules.role_attr(ctx, pilot, "accuracy")
	t.eq(Rules.role_attr(ctx, {"unit": "enemy-0"}, "accuracy"), 45, "無人機基準準度")
	ctx.s.rt.erase("scriptedAccuracyBase")
	t.eq(Rules.role_attr(ctx, pilot, "accuracy"), accuracy, "有人駕駛不受覆寫影響")
	t.eq(Rules.role_attr(ctx, {"unit": "enemy-0"}, "accuracy"), 0, "沒有覆寫的無人機準度")
	return true


static func _formal_battle(t: RefCounted, db: Variant, rounds: int) -> bool:
	var sim := Run.scenario_to_setup(db, SCENARIO, 1, {"rounds": rounds})
	if not Result.is_ok(sim):
		t.eq(sim.get("error"), "", "正式情境輪數覆寫")
		return false
	var ran := Run.run_battle({"db": db, "sim": sim.value, "seed": 1})
	if not Result.is_ok(ran):
		t.eq(ran.get("error"), "", "正式 AI 戰鬥")
		return false
	var value: Dictionary = ran.value
	if rounds == 20:
		var turns: int = value.state.log.events.filter(func(e: Dictionary) -> bool: return e.type == "TurnEnd").size()
		var waits: int = value.commands.filter(func(cmd: Dictionary) -> bool: return cmd.kind == "wait").size()
		t.ok(float(waits) / maxf(1, turns) < 0.5 or (value.result != null and value.result.winner != null), "skirmish 20 輪 Wait 比例")
	else:
		t.eq(value.stopped, "outcome", "60 輪只揭露預設真終局")
		t.ok(value.state.round <= 20, "20 輪內終局")
		t.ok(value.result != null and value.result.winner != null and value.result.reason != "timeout", "正式 profile 有勝方")
		t.ok(not value.commands.any(func(cmd: Dictionary) -> bool: return cmd.kind in ["retreat", "eject"]), "禁撤場沒有撤退或棄機")
		var annihilated := false
		for slot: String in ["player", "enemy"]:
			var units: Array = sim.value.setup.units.filter(func(entry: Dictionary) -> bool: return entry.owner == slot)
			annihilated = annihilated or units.all(func(entry: Dictionary) -> bool: return value.state.rt.unitStatus[entry.id] == "dead")
		t.ok(annihilated, "至少一方四台失去作戰能力")
	return true


static func _role_setup(db: Variant, frame: String, distance: int) -> Dictionary:
	var tank: Dictionary = db.require_def("frame", "frame/battlefield-tank")
	if not Result.is_ok(tank):
		return tank
	var actor: Dictionary = db.require_def("frame", "frame/" + frame)
	if not Result.is_ok(actor):
		return actor
	var setup := {"id": "roles", "map": {"width": 18, "height": 11, "fill": "terrain/plain", "exits": []},
		"objectives": [], "maxRounds": 20, "noRetreat": true, "units": [
			{"id": "a", "owner": "player", "frame": actor.value.id, "components": actor.value.get("defaultLoadout", {}),
				"pos": {"x": 6, "y": 5}, "persons": [{"id": "pa", "def": "person/ren-kasai", "seat": "pilot"}]},
			{"id": "ally", "owner": "player", "frame": tank.value.id, "components": tank.value.get("defaultLoadout", {}),
				"pos": {"x": 6, "y": 7}, "persons": [{"id": "pc", "def": "person/ren-kasai", "seat": "pilot"}]},
			{"id": "enemy", "owner": "enemy", "frame": tank.value.id, "components": tank.value.get("defaultLoadout", {}),
				"pos": {"x": 6 + distance, "y": 5}, "persons": [{"id": "pe", "def": "person/ren-kasai", "seat": "pilot"}]},
		]}
	var made: Variant = Rules.create_battle(db, setup, 3)
	if not Result.is_ok(made):
		return made
	var s: Dictionary = made.value
	var ctx := {"db": db, "s": s}
	var started: Variant = Rules.start_battle(ctx)
	if not Result.is_ok(started):
		return started
	for i: int in 12:
		if s.rt.active == "a":
			break
		var active: Variant = Rules.current_actor(s)
		if Query.failed(active):
			return active
		if active == null:
			return Result.failure("roles 無可行動單位")
		var reply: Dictionary = Rules.try_command(ctx, {"kind": "end", "actor": active})
		if not reply.ok:
			return Result.failure("roles 無法轉至 a：" + str(reply))
	if s.rt.active != "a":
		return Result.failure("roles a 未取得行動")
	var q := ProfileQuery.new(db)
	var know := Knowledge.update_knowledge(q, s, "player", Knowledge.empty_knowledge())
	if Query.failed(know):
		return know
	know["visible"] = ["enemy"]
	var rng := Rng.create_rng(3, 101)
	if not Result.is_ok(rng):
		return rng
	return Result.success({"q": q, "s": s, "slot": "player", "know": know, "assignment": null, "exec": Adapter.create_rules_exec(db),
		"rng": rng.value, "params": {"band": 1, "maxMoves": 4, "maxSupportMoves": 4, "retreatMinRound": 999, "intentMinRound": 999, "ejectBelow": 0}})


static func _roles(t: RefCounted, db: Variant) -> bool:
	for broken: bool in [false, true]:
		var built := _role_setup(db, "battlefield-engineer", 5)
		if not Result.is_ok(built):
			t.eq(built.get("error"), "", "工程機情境建立")
			return false
		var env: Dictionary = built.value
		env.s.units.ally.pools.heat["cur"] = 120
		if broken:
			env.s.units.a.parts.turret["broken"] = true
		else:
			env.s.persons.pa.pools.ap["cur"] = 2
		var commands: Variant = Agent.take_turn(env, Agent.create_agent("a", "tactical"), {"maxActions": 2})
		t.ok(commands is Array and not commands.any(func(cmd: Dictionary) -> bool:
			return cmd.kind == "useAbility" and cmd.ability.ends_with("m2-relieve-ally")), "扶架毀損或 AP 不足不上支援")
	for frame: String in ["battlefield-tank", "hound-mk2"]:
		var a := _role_setup(db, frame, 5)
		var b := _role_setup(db, frame, 5)
		if not Result.is_ok(a) or not Result.is_ok(b):
			return false
		a.value.q.replace = true
		b.value.q.replace = frame == "battlefield-tank"
		b.value.q.profile = {"policy": "tactical", "params": {"rangeWeight": 0}}
		var legacy: Variant = Agent.take_turn(a.value, Agent.create_agent("a", "tactical"), {"maxActions": 2})
		var zero: Variant = Agent.take_turn(b.value, Agent.create_agent("a", "tactical"), {"maxActions": 2})
		t.ok(legacy is Array and zero is Array, "角色變體正式回合")
		Oracle.equal(t, legacy, zero, frame + " rangeWeight=0 與無 profile 等價")
	var missile := _role_setup(db, "battlefield-missile-truck", 2)
	if not Result.is_ok(missile):
		return false
	var env: Dictionary = missile.value
	env["view"] = env.s
	env.know["visible"] = []
	env.params["rangeWeight"] = 1
	t.eq(Score.range_gap(env, "a", env.s.units.a.pos), null, "正式射程角色不讀未知距離")
	return _profile_order(t, db)


static func _profile_order(t: RefCounted, db: Variant) -> bool:
	var visits: Array = []
	var propose := func(ctx: Dictionary, agent: Dictionary) -> Array:
		visits.append(ctx.params.attack)
		return [{"cmd": {"kind": "end", "actor": agent.unit}}]
	var score := func(_ctx: Dictionary, _agent: Dictionary, _c: Dictionary) -> float: return 1.0
	Ai.register_policy({"id": "role-unit-probe", "propose": propose, "score": score})
	var order := [["tactical", null], ["scripted", null], ["berserk", null], ["tactical", "retreat"], ["tactical", "regroup"]]
	var valid := true
	for entry: Array in order:
		var built := _role_setup(db, "battlefield-tank", 5)
		if not Result.is_ok(built):
			t.eq(built.get("error"), "", "策略優先級情境")
			valid = false
			break
		var env: Dictionary = built.value
		var before: Dictionary = env.params.duplicate()
		env.q.replace = true
		env.q.profile = {"policy": "role-unit-probe", "params": {"attack": 9}}
		if entry[1] != null:
			env.s.rt["noRetreat"] = false
			env["assignment"] = {"unit": "a", "stance": "attack", "allowRetreat": true, "intentMode": entry[1]}
		var commands: Variant = Agent.take_turn(env, Agent.create_agent("a", entry[0]), {"maxActions": 1})
		t.ok(commands is Array, "策略優先級 " + str(entry))
		Oracle.equal(t, env.params, before, "合併 profile 不改共享參數")
	Policy._registry.erase("role-unit-probe")
	Oracle.equal(t, visits, [9], "預設 tactical 採 frame，腳本、失控策略、撤退及輪替優先")
	return valid
