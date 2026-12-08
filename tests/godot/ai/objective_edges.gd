extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Strategy = preload("res://game/ai/strategy.gd")
const Danger = preload("res://game/ai/danger.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Policy = preload("res://game/ai/policy.gd")
const Score = preload("res://game/ai/score.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Files = preload("res://game/platform/content_files.gd")
const Stub = preload("res://tests/godot/ai/stub_rules.gd")
const Result = preload("res://game/core/result.gd")

const RIFLE := "stub:ability/rifle"

static func run(t: RefCounted) -> bool:
	var data := Oracle.read("turns")
	var defs := Files.read_json("res://tests/godot/fixtures/ai/abilities.json")
	if not Result.is_ok(data) or not Result.is_ok(defs):
		return false
	var q := Stub.new(defs.value)
	var initial: Dictionary = data.value[0].before
	_priorities(t, _context(q, initial))
	_missions(t, _context(q, initial))
	_mission_choices(t, _context(q, initial))
	_hunt(t, _context(q, initial))
	_engagements(t, _context(q, initial))
	return true


static func _context(q: Variant, state: Dictionary) -> Dictionary:
	var s := state.duplicate(true)
	s.units.a["pos"] = {"x": 2, "y": 2}
	s.units.b["pos"] = {"x": 4, "y": 1}
	s.units.mate["pos"] = {"x": 2, "y": 0}
	s.units.a["controlMode"] = "pilot"
	s.units.b["controlMode"] = "pilot"
	s.stub.units.a["abilities"] = [RIFLE]
	s.stub.units.b["abilities"] = [RIFLE]
	s.stub.units.a["perception"] = 30
	s.rt["exits"] = [{"x": 0, "y": 2}]
	s.rt["allies"] = {"blue": ["ally"], "ally": ["blue"]}
	q.slots = func(state_value: Dictionary, a: String, b: String) -> bool:
		return a == "berserk" or b == "berserk" or (a != b and b not in state_value.rt.allies.get(a, []))
	_add(s, "z", "red", {"x": 4, "y": 3}, "b")
	var ctx := {"q": q, "s": s, "slot": "blue", "params": {"maxMoves": 0, "band": 1}, "danger": {}, "assignment": null,
		"rng": state.rng.duplicate()}
	_refresh(ctx)
	return ctx


static func _add(s: Dictionary, id: String, owner: String, cell: Dictionary, source: String = "a") -> void:
	s.units[id] = s.units[source].duplicate(true).merged({"id": id, "owner": owner, "pos": cell}, true)
	s.stub.units[id] = s.stub.units[source].duplicate(true).merged({"id": id, "owner": owner, "pos": cell, "perception": 30}, true)
	s.rt.unitStatus[id] = "active"
	s.order.append(id)


static func _objective(kind: String, params: Dictionary, slot: String = "blue") -> Dictionary:
	return {"kind": kind, "params": params, "for": slot, "onComplete": "win"}


static func _refresh(ctx: Dictionary) -> void:
	ctx["know"] = Knowledge.update_knowledge(ctx.q, ctx.s, ctx.slot, Knowledge.empty_knowledge())
	ctx["view"] = Knowledge.masked_state(ctx.q, ctx.s, ctx.slot, ctx.know)


static func _shot(id: String) -> Dictionary:
	return {"cmd": {"kind": "useAbility", "actor": "a", "ability": RIFLE, "target": {"unit": id}}}


static func _select(ctx: Dictionary, candidates: Variant = null) -> Variant:
	var policy := Ai.get_policy("tactical")
	var agent := Agent.create_agent("a", "tactical")
	if candidates == null:
		candidates = policy.propose.call(ctx, agent)
	if Query.failed(candidates):
		return candidates
	var scores: Array = []
	for candidate: Dictionary in candidates:
		var result: Variant = policy.score.call(ctx, agent, candidate)
		if Query.failed(result):
			return result
		scores.append({"c": candidate, "score": result})
	return Policy.select_candidate(ctx.rng, scores, 1)


static func _priorities(t: RefCounted, ctx: Dictionary) -> void:
	ctx.s.rt["objectives"] = [_objective("killTarget", {"unit": "z", "units": ["z"]})]
	_refresh(ctx)
	var info := Objectives.objective_info(ctx.q, ctx.view, ctx.slot)
	t.ok(is_same(info, Objectives.objective_info(ctx.q, ctx.view, ctx.slot)), "共用決策快照的目標情報")
	t.eq(info.bonusReasons.z, ["objKill"], "目標 ID 去重")
	Oracle.equal(t, _select(ctx, [_shot("b"), _shot("z")]), _shot("z"), "指定擊殺候選與集火")
	t.eq(Strategy.create_default_strategy().round_plan(ctx)[0].target, "z", "策略同步指定目標")
	ctx.params["objKill"] = 0
	Oracle.equal(t, _select(ctx, [_shot("b"), _shot("z")]), _shot("b"), "取消指定權重按鍵排序")
	ctx.params.erase("objKill")
	ctx.s.rt["objectives"] = [_objective("hold", {"zone": [{"x": 4, "y": 3}], "rounds": 2})]
	_refresh(ctx)
	Oracle.equal(t, _select(ctx, [_shot("b"), _shot("z")]), _shot("z"), "清守區敵人")
	ctx.s.rt["objectives"] = [_objective("escort", {"unit": "z"}, "red")]
	_refresh(ctx)
	Oracle.equal(t, _select(ctx, [_shot("b"), _shot("z")]), _shot("z"), "優先攔截敵方被護送者")
	ctx.s.rt["objectives"] = [_objective("killTarget", {"units": ["z"]}, "ally")]
	_refresh(ctx)
	Oracle.equal(t, _select(ctx, [_shot("b"), _shot("z")]), _shot("z"), "共享同盟擊殺任務")
	var d := Danger.danger_map(ctx.q, ctx.view, ctx.slot, ctx.know)
	ctx.s.units.z["owner"] = "ally"
	_refresh(ctx)
	var allied := Danger.danger_map(ctx.q, ctx.view, ctx.slot, ctx.know)
	t.ok(allied.get("4,3", 0) < d.get("4,3", 0), "同盟不貢獻危險")
	ctx.s.units.z["owner"] = "red"
	ctx.s.rt["objectives"] = []
	for source: String in ["part", "unitTag", "spawn", "summon"]:
		ctx.s.stub.units.z = ctx.s.stub.units.b.duplicate(true)
		match source:
			"part":
				ctx.s.stub.units.z["parts"] = ctx.q.part_defs(ctx.s, "b")
				ctx.s.stub.units.z.parts[0].functions.append("spawner")
			"unitTag":
				ctx.s.stub.units.z["tags"] = ["spawner"]
			_:
				ctx.q.abilities["spawn-test"] = ctx.q.abilities[RIFLE].merged({"id": "spawn-test", "tags": [source], "ai": {"tactics": {}}}, true)
				ctx.s.stub.units.z.abilities.append("spawn-test")
		_refresh(ctx)
		t.eq(Objectives.objective_info(ctx.q, ctx.view, ctx.slot).bonusReasons.z, ["objSpawner"], source + " 孵化源")
		var hidden: Dictionary = ctx.view.duplicate(true)
		hidden.units.erase("z")
		t.eq(Objectives.objective_info(ctx.q, hidden, ctx.slot).killBonus.has("z"), false, source + " 隱藏孵化源不讀取")
	ctx.s.stub.units.z = ctx.s.stub.units.b.duplicate(true)
	ctx.s.rt["objectives"] = [_objective("capture", {"unit": "z"}, "ally")]
	ctx.s.units.z.parts.torso.layers[0]["hp"] = 10
	ctx.s.units.z.parts.torso.layers[1]["hp"] = 10
	ctx.s.stub.units.z["parts"] = [
		{"id": "torso", "functions": ["core"], "layers": [{"type": "armor", "hp": 10}, {"type": "structure", "hp": 10}]},
		{"id": "legs", "functions": ["locomotion"], "layers": [{"type": "armor", "hp": 20}, {"type": "structure", "hp": 20}]},
	]
	_refresh(ctx)
	t.ok(Score.score_candidate(ctx, Agent.create_agent("a", "tactical"), _shot("z")) < 0, "不殺同盟的俘獲目標")
	ctx.params["objSpare"] = 0
	t.ok(Score.score_candidate(ctx, Agent.create_agent("a", "tactical"), _shot("z")) > 0, "俘獲罰分由 profile 覆寫")
	ctx.params.erase("objSpare")
	ctx.s.stub.units.z.erase("parts")
	ctx.s.units.z.parts.torso.layers[0]["hp"] = 40
	ctx.s.units.z.parts.torso.layers[1]["hp"] = 30
	_refresh(ctx)
	t.ok(Score.score_candidate(ctx, Agent.create_agent("a", "tactical"), _shot("z")) > 0, "可打殘不會致死的俘獲目標")


static func _missions(t: RefCounted, ctx: Dictionary) -> void:
	var s: Dictionary = ctx.s
	var from := {"x": 2, "y": 2}
	var right := {"x": 3, "y": 2}
	var exit := {"x": 4, "y": 2}
	var own := {"x": 0, "y": 2}
	s.stub.units.a["abilities"] = []
	s.units.b["pos"] = {"x": 8, "y": 2}
	s.units.z["pos"] = {"x": 9, "y": 3}
	s.rt["objectives"] = [_objective("hold", {"zone": [own], "rounds": 2})]
	_refresh(ctx)
	var selected: Variant = _select(ctx)
	t.eq(selected.cmd.path.back(), own, "守區任務突破 maxMoves 限制")
	ctx.params["objMoves"] = 0
	t.eq(_select(ctx).cmd.kind, "end", "關閉額外任務移動")
	ctx.params["objMoves"] = 4
	s.rt["exitsBySlot"] = {"blue": [own], "ally": [exit], "red": [own], "foe": [{"x": 9, "y": 2}]}
	s.rt["objectives"] = [_objective("escort", {"unit": "mate"}, "ally"), _objective("escort", {"unit": "b"}, "foe")]
	ctx.params["objEscort"] = 0
	ctx.params["objBlock"] = 0
	_refresh(ctx)
	t.eq(Objectives.objective_move_value(ctx, "a", from, exit), -8, "盟軍出口避免擋道")
	t.eq(Objectives.objective_move_value(ctx, "a", from, own), 0, "不借自己的出口")
	ctx.params["objNoBlock"] = 0
	ctx.params["objBlock"] = 1
	t.eq(Objectives.objective_move_value(ctx, "a", from, right), 1, "攔截任務自己的 foe 出口")
	var goals := Objectives.objective_info(ctx.q, ctx.view, ctx.slot)
	Oracle.equal(t, goals.exitGoals.map(func(g: Dictionary) -> Array: return g.exits), [[exit], [{"x": 9, "y": 2}]], "逐任務出口形狀")
	s.rt["objectives"] = [_objective("escort", {"unit": "a"}), _objective("escort", {"unit": "a"}, "ally")]
	_refresh(ctx)
	t.eq(Objectives.objective_move_value(ctx, "a", from, right), 0, "相反的逐任務進展抵銷")
	s.rt["exitsBySlot"] = {"blue": [], "ally": []}
	_refresh(ctx)
	t.eq(Objectives.objective_move_value(ctx, "a", from, right), 0, "明列空出口不當作可達目標")
	s.rt.erase("exitsBySlot")
	s.rt["exits"] = []
	_refresh(ctx)
	t.eq(Objectives.objective_move_value(ctx, "a", from, right), 0, "舊空出口不把四邊當任務出口")
	s.rt["exitsBySlot"] = {"blue": [own], "ally": [exit]}
	s.rt["objectives"] = [_objective("escort", {"unit": "a"}, "ally")]
	s.rt["noRetreat"] = true
	_refresh(ctx)
	t.ok(Objectives.objective_move_value(ctx, "a", from, right) > 0, "禁撤仍保留到任務出口的進展")
	s.rt["noRetreat"] = false
	var agent := Agent.create_agent("a", "tactical")
	var retreat := {"cmd": {"kind": "retreat", "actor": "a"}}
	s.units.a["pos"] = own
	_refresh(ctx)
	t.eq(Score.score_candidate(ctx, agent, retreat), 0, "合法撤離格不是任務出口")
	s.units.a["pos"] = exit
	_refresh(ctx)
	t.eq(Score.score_candidate(ctx, agent, retreat), -INF, "任務出口未必可下撤退")
	s.rt.exitsBySlot["blue"] = [exit]
	_refresh(ctx)
	t.eq(Score.score_candidate(ctx, agent, retreat), 40, "合法撤離且符合任務出口")


static func _engagements(t: RefCounted, ctx: Dictionary) -> void:
	var s: Dictionary = ctx.s
	s.units.erase("mate")
	for i: int in 6:
		_add(s, "a%d" % i, "blue", {"x": i + 1, "y": 0})
	_refresh(ctx)
	var strategy := Strategy.create_default_strategy()
	var plans: Variant = strategy.round_plan(ctx)
	t.eq(plans.size(), 7, "七台可分配單位")
	for id: String in ["b", "z"]:
		t.eq(plans.filter(func(a: Dictionary) -> bool: return a.get("target") == id).size(), 3, "接敵上限 " + id)
	ctx.params["maxEngage"] = 1
	t.eq(strategy.round_plan(ctx).filter(func(a: Dictionary) -> bool: return a.has("target")).size(), 2, "可設接敵上限")
	ctx.params.erase("maxEngage")
	for i: int in 6:
		s.units.erase("a%d" % i)
	s.stub.units.z["grade"] = "SSS"
	_refresh(ctx)
	t.eq(strategy.round_plan(ctx)[0].target, "z", "同近距離先打高價值")
	s.units.z["pos"] = {"x": 11, "y": 3}
	_refresh(ctx)
	t.eq(strategy.round_plan(ctx)[0].target, "b", "距離超過集火容差改近敵")


static func _mission_choices(t: RefCounted, ctx: Dictionary) -> void:
	var s: Dictionary = ctx.s
	var pos: Dictionary = s.units.a.pos
	var advance := _shot("b")
	advance["move"] = {"x": 3, "y": 2}
	var agent := Agent.create_agent("a", "tactical")
	s.rt["objectives"] = [_objective("hold", {"zone": [pos], "rounds": 2})]
	_refresh(ctx)
	var held: Variant = Score.score_candidate(ctx, agent, advance)
	ctx.params["objHold"] = 0
	ctx.params["objHoldStay"] = 0
	t.ok(Score.score_candidate(ctx, agent, advance) > held, "原地守區，並扣移動後出手的離區分")
	ctx.params.erase("objHold")
	ctx.params.erase("objHoldStay")
	s.stub.units.a["abilities"] = []
	s.units.b["pos"] = {"x": 8, "y": 2}
	s.units.z["pos"] = {"x": 9, "y": 2}
	for kind: String in ["reachExit", "escort"]:
		s.units.a["pos"] = pos
		s.rt["objectives"] = [_objective(kind, {"unit": "a"})]
		ctx.params.erase("objExit")
		_refresh(ctx)
		var command: Variant = _select(ctx)
		t.ok(command.cmd.kind == "move" and command.cmd.path.back() == s.rt.exits[0], kind + " 朝任務出口移動")
		ctx.params["objExit"] = 0
		t.eq(_select(ctx).cmd.kind, "end", kind + " 關閉出口權重")
		s.units.a["pos"] = s.rt.exits[0]
		ctx.params.erase("objExit")
		_refresh(ctx)
		t.eq(_select(ctx).cmd.kind, "retreat", kind + " 在合法出口撤離")
	s.units.a["pos"] = pos
	s.units.mate["pos"] = {"x": 0, "y": 2}
	s.rt["objectives"] = [_objective("escort", {"unit": "mate"})]
	ctx.params["maxMoves"] = 8
	_refresh(ctx)
	var path := {"cmd": {"kind": "move", "actor": "a", "path": [{"x": 3, "y": 2}]}}
	var escort: float = Score.score_candidate(ctx, agent, path)
	ctx.params["objEscort"] = 0
	t.ok(Score.score_candidate(ctx, agent, path) > escort, "護衛超過護送半徑扣分")
	s.units.erase("mate")
	s.rt["objectives"] = [_objective("hold", {"zone": [{"x": 0, "y": 2}], "rounds": 2}, "red")]
	ctx.params["maxMoves"] = 0
	_refresh(ctx)
	t.eq(_select(ctx).cmd.path.back(), {"x": 0, "y": 2}, "爭奪敵方守區")
	ctx.params["objContest"] = 0
	t.eq(_select(ctx).cmd.kind, "end", "關閉爭奪權重")


static func _hunt(t: RefCounted, ctx: Dictionary) -> void:
	ctx.s.stub.units.a["abilities"] = []
	ctx.s.units.b["pos"] = {"x": 6, "y": 2}
	ctx.s.units.z["pos"] = {"x": 8, "y": 2}
	for spawner: bool in [false, true]:
		ctx.s.rt["objectives"] = [] if spawner else [_objective("killTarget", {"unit": "b"})]
		ctx.s.stub.units.b["tags"] = ["spawner"] if spawner else []
		ctx.params["objHunt"] = 0.3
		_refresh(ctx)
		var choice: Variant = _select(ctx)
		t.ok(choice.cmd.kind == "move" and choice.cmd.path.back().x > 2, "objHunt 追可見指定目標或母體")
		ctx.params["objHunt"] = 0
		t.eq(_select(ctx).cmd.kind, "end", "關閉追擊權重")
		ctx.params["objHunt"] = 0.3
		ctx.view.units.erase("b")
		Oracle.equal(t, _select(ctx).cmd, {"kind": "end", "actor": "a"}, "不追 s 中隱藏的任務目標")
