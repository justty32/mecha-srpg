extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Danger = preload("res://game/ai/danger.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Score = preload("res://game/ai/score.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Files = preload("res://game/platform/content_files.gd")
const Stub = preload("res://tests/godot/ai/stub_rules.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Definitions = preload("res://game/core/definitions.gd")

const RIFLE := "stub:ability/rifle"
const MORTAR := "stub:ability/mortar"

static func run(t: RefCounted) -> bool:
	var data := Oracle.read("turns")
	var defs := Files.read_json("res://tests/godot/fixtures/ai/abilities.json")
	if not Result.is_ok(data) or not Result.is_ok(defs):
		return false
	var q := Stub.new(defs.value)
	var state: Dictionary = data.value[0].before
	_queries(t, _context(q, state))
	_values(t, _context(q, state))
	_preview(t, _context(q, state))
	_move_limits(t, q, state)
	_pursuit_and_role(t, q, state)
	return true


static func _context(q: Variant, state: Dictionary) -> Dictionary:
	var rng := Rng.create_rng(1, 101)
	if not Result.is_ok(rng):
		return rng
	var s := state.duplicate(true)
	s.units.a["pos"] = {"x": 1, "y": 1}
	s.units.b["pos"] = {"x": 4, "y": 1}
	s.units.mate["pos"] = {"x": 4, "y": 2}
	s.units.a["controlMode"] = "pilot"
	s.units.b["controlMode"] = "pilot"
	s.stub.units.a["abilities"] = [RIFLE, MORTAR, "stub:ability/scan", "stub:ability/repair"]
	s.stub.units.b["abilities"] = [RIFLE]
	s.stub.units.mate["abilities"] = [RIFLE]
	s.rt["exits"] = [{"x": 0, "y": 1}]
	var know := Knowledge.update_knowledge(q, s, "blue", Knowledge.empty_knowledge())
	return {"q": q, "s": s, "slot": "blue", "params": {"band": 1}, "danger": {}, "assignment": null, "rng": rng.value,
		"exec": q.exec, "know": know, "view": Knowledge.masked_state(q, s, "blue", know)}


static func _attack(id: String, ability: String = RIFLE) -> Dictionary:
	return {"kind": "useAbility", "actor": "a", "ability": ability, "target": {"unit": id}}


static func _move(x: int, y: int = 1) -> Dictionary:
	return {"kind": "move", "actor": "a", "path": [{"x": x, "y": y}]}


static func _queries(t: RefCounted, ctx: Dictionary) -> void:
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	s.stub["walls"] = [{"x": 2, "y": 1}]
	t.eq(q.check_ability(s, "a", RIFLE, {"unit": "b"}).code, "no-los", "LOS 檢查")
	s.units.b["pos"] = {"x": 2, "y": 0}
	t.eq(q.check_ability(s, "a", "stub:ability/repair", {"unit": "b"}).code, "bad-target", "支援陣營限制")
	t.eq(q.check_ability(s, "a", "stub:ability/repair", {"unit": "a"}), null, "合法自我支援")
	s.units.b["pos"] = {"x": 4, "y": 1}
	var before := s.duplicate(true)
	var preview: Dictionary = q.preview_command(s, _move(2, 2))
	t.ok(preview.result.ok, "移動預覽成功")
	t.eq(preview.state.units.a.pools.ap.cur, 3, "移動預覽副本耗 AP")
	Oracle.equal(t, s, before, "preview 移動不改原狀態")
	s.units.a.pools.ap["cur"] = 0
	t.eq(q.check_ability(s, "a", RIFLE, {"unit": "b"}).code, "cannot-pay", "AP 不足")
	s.units.a.pools.ap["cur"] = 4
	s.units.b["pos"] = {"x": 10, "y": 1}
	t.eq(q.check_ability(s, "a", RIFLE, {"unit": "b"}).code, "out-of-range", "射程不足")
	t.eq(Ai.get_policy("unknown").id, "tactical", "未知策略用 tactical")
	s.stub["walls"] = []
	s.units.b["pos"] = {"x": 1, "y": 1}
	s.units.b.pools.ap["cur"] = 2
	s.map["height"] = 10
	s.units.erase("mate")
	s.units.erase("a")
	var danger := Danger.danger_map(q, s, "blue", Knowledge.empty_knowledge())
	t.eq(Danger.threat_of(q, s, "b"), 2, "攻擊權重危險")
	t.eq(Danger.danger_at(danger, {"x": 7, "y": 7}), 2, "可走 2 格再射 4 格")
	t.eq(Danger.danger_at(danger, {"x": 8, "y": 7}), 0, "超出威脅射程")
	t.eq(Danger.danger_at(danger, {"x": -1, "y": 0}), 0, "界外")
	s.stub.units.b["abilities"] = ["stub:ability/scan", "stub:ability/repair"]
	t.eq(Danger.danger_map(q, s, "blue", Knowledge.empty_knowledge()), {}, "沒有攻擊能力")
	s.stub.units.b["abilities"] = [RIFLE]
	s.rt.unitStatus["b"] = "dead"
	t.eq(Danger.danger_map(q, s, "blue", Knowledge.empty_knowledge()), {}, "死亡不貢獻威脅")


static func _values(t: RefCounted, ctx: Dictionary) -> void:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var base: Dictionary = view.units.b.parts.duplicate(true)
	var threats := [{"abilities": [], "threat": 0}, {"abilities": ["stub:ability/claw"], "threat": 1.5},
		{"abilities": [RIFLE, MORTAR], "threat": 4}]
	for grade: String in Definitions.GRADES:
		view.stub.units.b["grade"] = grade
		for row: Dictionary in threats:
			view.stub.units.b["abilities"] = row.abilities
			for fraction: float in [1.0, 0.5, 0.1]:
				view.units.b["parts"] = base.duplicate(true)
				for part: Dictionary in view.units.b.parts.values():
					for layer: Dictionary in part.layers:
						layer["hp"] *= fraction
				for focus: String in ["b", "absent"]:
					var expected: float = (1 + Definitions.GRADES.find(grade)) * (1 + row.threat) * (1.5 - fraction) * (1.5 if focus == "b" else 1.0)
					t.ok(is_equal_approx(Score.target_value(q, view, "b", focus), expected), "價值表 %s %s %s %s" % [grade, row.threat, fraction, focus])
	var original: Dictionary = q.abilities[RIFLE]
	var patched := original.duplicate(true)
	patched.ai["tactics"] = {"attack": {"sum": [1, 2]}, "disable": {"ref": "self.attrs.accuracy", "add": 4}}
	q.abilities[RIFLE] = patched
	Oracle.equal(t, Score.tactic_weights(q, view, "a", RIFLE), {"attack": 3, "disable": 4}, "AI NumExpr")
	q.abilities[RIFLE] = original
	var s: Dictionary = ctx.s
	s.units.erase("mate")
	ctx["know"] = Knowledge.update_knowledge(q, s, "blue", Knowledge.empty_knowledge())
	ctx["view"] = Knowledge.masked_state(q, s, "blue", ctx.know)
	s["round"] = 4
	ctx.params = {"retreatForceRatio": 10, "retreatMinRound": 4, "retreatDamage": 0.9}
	t.eq(Score.want(ctx, "a").retreat, 0, "未交戰")
	s.log.events.append({"seq": 1, "round": 3, "type": "Miss", "payload": {"unit": "a", "target": "b"}})
	t.eq(Score.want(ctx, "a").retreat, 0, "單向無交戰")
	s.log.events.append({"seq": 2, "round": 3, "type": "Miss", "payload": {"unit": "b", "target": "a"}})
	s["round"] = 3
	t.eq(Score.want(ctx, "a").retreat, 0, "未到撤退門檻輪")
	s["round"] = 4
	t.eq(Score.want(ctx, "a").retreat, 1, "雙向 miss 算交戰")
	ctx.params["retreatForceRatio"] = 0.1
	t.eq(Score.want(ctx, "a").retreat, 0, "力量不夠失衡")
	for part: Dictionary in s.units.a.parts.values():
		for layer: Dictionary in part.layers:
			layer["hp"] *= 0.5
	ctx.params["retreatDamage"] = 0.4
	t.eq(Score.want(ctx, "a").retreat, 1, "傷害達門檻仍可撤")


static func _preview(t: RefCounted, ctx: Dictionary) -> void:
	var q: Variant = ctx.q
	var state: Dictionary = ctx.view
	var cmd := _attack("b")
	var first := Score.preview_outcome(q, state, cmd, {"x": 2, "y": 1}, 20)
	t.ok(first.hitRuns > 0 and first.hitRuns < first.runs, "命中與閃避皆發生")
	t.eq(first.damage.b, 30, "命中平均不被 Miss 稀釋")
	var rng := Rng.create_rng(9183)
	if not Result.is_ok(rng):
		t.ok(false, "第二種戰局種子")
		return
	state["rng"] = rng.value
	var prior := state.duplicate(true)
	Oracle.equal(t, Score.preview_outcome(q, state, cmd, {"x": 2, "y": 1}, 20), first, "固定樣本不依戰鬥種子")
	Oracle.equal(t, state, prior, "固定樣本不消耗戰鬥 RNG")
	state.units.b.parts.torso.layers[0]["hp"] = 4
	state.units.b.parts.torso.layers[1]["hp"] = 4
	var kill := Score.preview_outcome(q, state, cmd)
	t.eq(kill.killed, ["b"], "擊殺 union")
	t.eq(kill.damage.b, 8, "只計實際損傷")
	var area := {"cmd": {"kind": "useAbility", "actor": "a", "ability": MORTAR, "target": {"cell": {"x": 4, "y": 1}}}}
	var agent := Agent.create_agent("a", "tactical")
	ctx.params["friendlyFirePenalty"] = 0
	var no_penalty: float = Score.score_candidate(ctx, agent, area)
	ctx.params.friendlyFirePenalty = 1
	var penalty: float = Score.score_candidate(ctx, agent, area)
	ctx.params.friendlyFirePenalty = 2
	t.ok(no_penalty > penalty, "範圍攻擊扣友傷")
	t.ok(is_equal_approx(Score.score_candidate(ctx, agent, area), 2 * penalty - no_penalty), "友傷係數線性")


static func _move_limits(t: RefCounted, q: Variant, state: Dictionary) -> void:
	var tactical := Ai.get_policy("tactical")
	Ai.register_policy({"id": "tactical", "band": 1,
		"propose": func(ctx: Dictionary, _a: Dictionary) -> Array: return [{"cmd": _move(2 if ctx.view.units.a.pos.x == 1 else 1)}],
		"score": func(_ctx: Dictionary, _agent: Dictionary, _c: Dictionary) -> float: return 1.0})
	for limit: Variant in [null, 0, 2]:
		var ctx := _context(q, state)
		if limit != null:
			ctx.params["maxPureMoves"] = limit
		var commands: Variant = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"))
		if commands is Array:
			t.eq(commands.filter(func(cmd: Dictionary) -> bool: return cmd.kind == "move").size(), 1 if limit == null else limit, "純移動額度")
			t.eq(commands.back().kind, "end", "純移動後結束")
		else:
			t.ok(false, "純移動回傳合法指令")
	Ai.register_policy({"id": "tactical", "band": 1,
		"propose": func(_ctx: Dictionary, _a: Dictionary) -> Array: return [{"move": {"x": 2, "y": 1}, "cmd": _attack("b")}],
		"score": func(_ctx: Dictionary, _agent: Dictionary, _c: Dictionary) -> float: return 1.0})
	var ctx := _context(q, state)
	ctx.params["maxPureMoves"] = 0
	var commands: Variant = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"), {"maxActions": 1})
	if commands is Array:
		t.eq(commands.map(func(cmd: Dictionary) -> String: return cmd.kind), ["move", "useAbility", "end"], "前置移動不占純移動額度")
	else:
		t.ok(false, "前置移動回傳合法指令")
	Ai.register_policy(tactical)


static func _pursuit_and_role(t: RefCounted, q: Variant, state: Dictionary) -> void:
	var ctx := _context(q, state)
	ctx.view.units.erase("b")
	ctx.know["visible"] = []
	ctx.know.lastSeen["b"] = {"cell": {"x": 7, "y": 1}, "round": 1}
	ctx.s.units.b.erase("pos")
	var agent := Agent.create_agent("a", "tactical")
	var right := {"cmd": _move(2)}
	var left := {"cmd": _move(0)}
	t.ok(Score.score_candidate(ctx, agent, right) > Score.score_candidate(ctx, agent, left), "只追上次看見位置")
	ctx.know = Knowledge.empty_knowledge()
	t.eq(Score.score_candidate(ctx, agent, right), Score.score_candidate(ctx, agent, left), "無情報無部署原地")
	ctx.params["rangeWeight"] = 1
	t.eq(Score.range_gap(ctx, "a", ctx.view.units.a.pos), null, "射程角色不讀未知敵距")
	ctx = _context(q, state)
	ctx.view.units.b["pos"] = {"x": 6, "y": 1}
	ctx.params = {"rangeWeight": 1, "rangeMin": 2, "rangeMax": 3}
	t.eq(Score.range_gap(ctx, "a", ctx.view.units.a.pos), 2, "角色優選距離進展")
	var flat := _context(q, state)
	var baseline: Variant = Agent.take_turn(flat, Agent.create_agent("a", "tactical"), {"maxActions": 1})
	q.frame_profile = {"policy": "tactical", "params": {"rangeWeight": 0}}
	Oracle.equal(t, Agent.take_turn(_context(q, state), Agent.create_agent("a", "tactical"), {"maxActions": 1}), baseline, "rangeWeight 零等價於無角色")
	q.frame_profile = null
	q.frame_profile = Result.failure("inactive 不該讀取 frame")
	var ctx_else := _context(q, state)
	ctx_else.s.rt.unitStatus["a"] = "dead"
	t.eq(Agent.take_turn(ctx_else, Agent.create_agent("a", "tactical")), [], "inactive 單位不執行")
	t.eq(Agent.take_turn(ctx_else, Agent.create_agent("missing", "tactical")), [], "不存在單位不執行")
	q.frame_profile = null
