extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Search = preload("res://game/ai/search.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Policy = preload("res://game/ai/policy.gd")
const Intent = preload("res://game/ai/intent.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Files = preload("res://game/platform/content_files.gd")
const Stub = preload("res://tests/godot/ai/stub_rules.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")

static func run(t: RefCounted) -> bool:
	var turns := Oracle.read("turns")
	var search := Oracle.read("search")
	var defs := Files.read_json("res://tests/godot/fixtures/ai/abilities.json")
	if not Result.is_ok(turns) or not Result.is_ok(search) or not Result.is_ok(defs):
		return false
	var q := Stub.new(defs.value)
	var state: Dictionary = turns.value[0].before
	_retry_and_limit(t, q, state)
	_search_submission(t, q, state)
	_search_gate(t, q, state)
	_search_readonly(t, q, search.value.initial)
	_visibility(t, q, state)
	return true


static func _env(q: Variant, state: Dictionary) -> Dictionary:
	var rng := Rng.create_rng(31, 101)
	if not Result.is_ok(rng):
		return rng
	return {"q": q, "s": state, "slot": "blue", "know": Knowledge.empty_knowledge(),
		"assignment": null, "params": {"band": 1, "dangerK": 0}, "rng": rng.value, "exec": q.exec}


static func _retry_and_limit(t: RefCounted, q: Variant, state: Dictionary) -> void:
	var env := _env(q, state.duplicate(true))
	var attempts: Array = []
	var memory := {"completions": 0, "precommits": 0}
	var move := {"kind": "move", "actor": "a", "path": [{"x": 2, "y": 2}]}
	var end := {"kind": "end", "actor": "a"}
	var eject := {"kind": "eject", "actor": "a"}
	var proposals := [{"cmd": eject}, {"cmd": move}, {"cmd": end}]
	Ai.register_policy({"id": "test-retry", "band": 1,
		"propose": func(_ctx: Dictionary, _agent: Dictionary) -> Array: return proposals,
		"score": func(_ctx: Dictionary, _agent: Dictionary, c: Dictionary) -> float: return 2.0 if c.cmd.kind == "eject" else 1.0,
		"precommit": func(_ctx: Dictionary, _agent: Dictionary) -> void: memory["precommits"] += 1,
		"onExecuted": func(_agent: Dictionary, _c: Dictionary) -> void: memory["completions"] += 1})
	env["exec"] = func(s: Dictionary, cmd: Dictionary) -> Dictionary:
		attempts.append(cmd)
		return q.exec(s, cmd)
	Oracle.equal(t, Agent.take_turn(env, Agent.create_agent("a", "test-retry"), {"maxActions": 1}), [move, end], "拒絕候選移除後再選")
	Oracle.equal(t, attempts, [eject, move, end], "剔除拒絕候選的嘗試順序")
	t.eq(memory.precommits, 0, "不呼叫 precommit")
	t.eq(memory.completions, 1, "完成鉤子只認成功候選")
	Policy._registry.erase("test-retry")
	env = _env(q, state.duplicate(true))
	var next := {"kind": "move", "actor": "a", "path": [{"x": 3, "y": 1}]}
	var agent := Agent.create_agent("a", "scripted", {"script": [move, next, move]})
	var commands: Variant = Agent.take_turn(env, agent, {"maxActions": 2})
	Oracle.equal(t, commands, [move, next, end], "maxActions 只計成功候選")
	t.eq(agent.memory.step, 2, "腳本只推進成功候選")
	env = _env(q, state.duplicate(true))
	env.s.units.a["controlMode"] = "pilot"
	env.s.rt.commander["a"] = "pa"
	env.s.persons["pa"] = {"morale": "fleeing", "pools": {}}
	env.s["round"] = 3
	t.eq(Agent.policy_for(q, env.s, "a", "sentinel"), "flee", "fleeing 接管")
	env.s.rt["noRetreat"] = true
	t.eq(Agent.policy_for(q, env.s, "a", "sentinel"), "sentinel", "禁撤不接管")
	env.s.units.a["controlMode"] = "berserk"
	t.eq(Agent.policy_for(q, env.s, "a", "sentinel"), "berserk", "真正失控最高優先")


static func _search_state(state: Dictionary) -> Dictionary:
	var s := state.duplicate(true)
	for id: String in ["b", "mate"]:
		s.units.erase(id)
		s.rt.unitStatus.erase(id)
		s.order.erase(id)
	s.rt["deployZones"] = {"red": [{"x": 11, "y": 2}]}
	s.stub.units.a["abilities"] = []
	return s


static func _search_submission(t: RefCounted, q: Variant, state: Dictionary) -> void:
	var tactical := Ai.get_policy("tactical")
	var proposed := {"move": {"x": 4, "y": 2}, "cmd": {"kind": "eject", "actor": "a"}}
	var checks: Array = []
	var propose := func(ctx: Dictionary, agent: Dictionary) -> Array:
		checks.append(ctx.searchEnabled and ctx.params.intent == 3 and Search.read_search_memory(agent) != null)
		return [proposed]
	var score := func(ctx: Dictionary, _agent: Dictionary, _c: Dictionary) -> float:
		checks.append(ctx.searchEnabled and ctx.params.intent == 3)
		return 1.0
	Ai.register_policy({"id": "tactical", "band": 1, "propose": propose, "score": score})
	q.frame_profile = {"policy": "tactical", "params": {"intent": 3, "search": 1}}
	for actual: Variant in [null, 2, 6]:
		var agent := Agent.create_agent("a", "tactical", {"keep": 7})
		var env := _env(q, _search_state(state))
		var attempts: Array = []
		env["exec"] = func(s: Dictionary, cmd: Dictionary) -> Dictionary:
			attempts.append(cmd.kind)
			if actual == null or cmd.kind == "eject":
				return {"ok": false, "rejection": {"code": "test-reject"}}
			if cmd.kind == "move":
				s.units.a["pos"] = {"x": actual, "y": 2}
			return {"ok": true, "events": []}
		var commands: Variant = Agent.take_turn(env, agent, {"maxActions": 1, "maxRetries": 1})
		t.ok(commands is Array, "搜索執行完成")
		Oracle.equal(t, attempts, ["move", "end"] if actual == null else ["move", "eject", "end"], "移動拒絕與前置移動部分成功")
		var memory: Variant = Search.read_search_memory(agent)
		if memory != null:
			t.eq(not memory.visited.is_empty(), actual == 6, "按真終點提交航點")
		else:
			t.ok(false, "首次評分前有搜索路線")
		t.eq(agent.memory.keep, 7, "保留代理其他記憶")
	t.ok(checks.size() == 6 and checks.all(func(value: bool) -> bool: return value), "frame 覆寫與陣營搜索閘門分離")
	q.frame_profile = null
	Ai.register_policy(tactical)


static func _search_gate(t: RefCounted, q: Variant, state: Dictionary) -> void:
	for id: String in ["search0", "guard", "sentinel"]:
		var env := _env(q, _search_state(state))
		var agent := Agent.create_agent("a", "sentinel" if id == "sentinel" else "tactical")
		q.frame_profile = {"policy": "tactical", "params": {"search": 0}} if id == "search0" else null
		if id == "guard":
			env.params["intent"] = 3
		var commands: Variant = Agent.take_turn(env, agent, {"maxActions": 1})
		t.ok(commands is Array, id + " turn 完成")
		t.eq(agent.memory.get("search"), null, id + " 禁搜不建立記憶")
	q.frame_profile = null


static func _search_readonly(t: RefCounted, q: Variant, seed_context: Dictionary) -> void:
	var ctx := seed_context.duplicate(true)
	ctx["q"] = q
	var agent := Agent.create_agent("a0", "tactical")
	var memory := {"version": 1, "route": [
		{"id": "enemy", "cell": {"x": 1, "y": 0}}, {"id": "center", "cell": {"x": 2, "y": 0}},
		{"id": "home", "cell": {"x": 28, "y": 11}}], "visited": ["enemy", "enemy"]}
	Oracle.equal(t, Search.reduce_search_progress(ctx, agent, memory).visited, ["center", "enemy"], "同次通過多個航點、去重")
	t.eq(memory.visited.size(), 2, "提交不修改原路線")
	var route := Search.build_search_route(ctx, agent)
	agent.memory["search"] = route
	var saved: Dictionary = agent.memory.duplicate(true)
	var altered: Dictionary = Search.read_search_memory(agent)
	altered.route[0].cell["x"] = 91
	var first: Dictionary = route.route[0].cell
	ctx.view.rt.unitStatus["a1"] = "dead"
	ctx.view.units.a2["pos"] = {"x": 20, "y": 10}
	Oracle.equal(t, Knowledge.search_cells(ctx, agent), [first], "友軍改變不重建搜索路線")
	Oracle.equal(t, agent.memory, saved, "路線讀取副本不污染代理")
	var initial := Search.build_search_route(ctx, agent)
	ctx.s.units["hidden"] = ctx.s.units.a0.merged({"id": "hidden", "owner": "red", "pos": {"x": 16, "y": 0}}, true)
	ctx.s.rt.unitStatus["hidden"] = "dead"
	Oracle.equal(t, Search.build_search_route(ctx, agent), initial, "隱藏敵人不影響路線")
	ctx.view.rt["deployZones"] = {"red": [{"x": 27, "y": 0}]}
	t.eq(Search.build_search_route(ctx, agent).route.size(), 2, "目標少仍有路線")
	ctx.view.rt.erase("deployZones")
	t.eq(Search.build_search_route(ctx, agent).route, [], "無部署資料不捏造路線")
	Oracle.equal(t, ctx.rng, seed_context.rng, "搜尋不消耗 RNG")
	ctx.assignment = {"unit": "a0", "stance": "hold", "allowRetreat": false}
	t.eq(Search.search_allowed(ctx, agent, "tactical", {}), true, "hold stance 仍可搜索")
	for mode: String in ["gather", "regroup", "retreat"]:
		ctx.assignment["intentMode"] = mode
		t.eq(Search.search_allowed(ctx, agent, "tactical", {}), false, mode + " 禁搜索")
	ctx.view.stub.units.a0["abilities"] = ["stub:ability/mortar"]
	t.eq(Search.pursuit_hostile_only(ctx, agent, "berserk"), false, "失控合法友傷納入已知追擊")


static func _visibility(t: RefCounted, q: Variant, state: Dictionary) -> void:
	var s := state.duplicate(true)
	s.units.b.parts.torso.layers[1]["hp"] = 5
	var k := Knowledge.update_knowledge(q, s, "blue", Knowledge.empty_knowledge())
	var before := {"s": s.duplicate(true), "k": k.duplicate(true)}
	var next := Knowledge.update_knowledge(q, s, "blue", k)
	next.lastSeen.b.cell["x"] = 99
	var revealed := Knowledge.reveal(q, s, k, "b")
	var layers: Array = Knowledge.known_layers(q, s, revealed, "b", "torso")
	layers[1]["hp"] = 99
	t.eq(revealed.revealed.b.torso[1].hp, 5, "情報層資料副本")
	var view := Knowledge.masked_state(q, s, "blue", k)
	view.units.a.pos["x"] = 99
	Oracle.equal(t, {"s": s, "k": k}, before, "查詢與遮蔽沒有別名污染")
	var event := {"type": "AbilityUsed", "payload": {"unit": "a", "ability": "stub:ability/scan", "target": "b"}}
	t.eq(Knowledge.observe(q, s, Knowledge.empty_knowledge(), "red", [event]).revealed, {}, "敵方偵察不揭露")
	s.rt.unitStatus["b"] = "dead"
	revealed.revealed["absent"] = {}
	next = Knowledge.update_knowledge(q, s, "blue", revealed)
	t.eq(next.revealed, {}, "死亡與不存在的揭露移除")
	t.eq(next.lastSeen.has("b"), false, "親眼見到退場不留殘影")
	s.rt.unitStatus["a"] = "dead"
	s.rt.unitStatus["mate"] = "dead"
	Oracle.equal(t, Knowledge.own_units(q, s, "blue"), [], "inactive 己方不感測")
