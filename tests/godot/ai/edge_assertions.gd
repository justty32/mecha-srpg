extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Score = preload("res://game/ai/score.gd")
const Intent = preload("res://game/ai/intent.gd")
const Search = preload("res://game/ai/search.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Files = preload("res://game/platform/content_files.gd")
const Stub = preload("res://tests/godot/ai/stub_rules.gd")
const Result = preload("res://game/core/result.gd")
const Query = preload("res://game/ai/rules_query.gd")

const RIFLE := "stub:ability/rifle"

static func run(t: RefCounted) -> bool:
	var data := Oracle.read("turns")
	var defs := Files.read_json("res://tests/godot/fixtures/ai/abilities.json")
	if not Result.is_ok(data) or not Result.is_ok(defs):
		return false
	var q := Stub.new(defs.value)
	var state: Dictionary = data.value[0].before
	_needs_table(t, q, state)
	_scores(t, _context(q, state))
	_search_purity(t, q, state)
	_withdraw(t, q, state)
	_rotation(t, q, state)
	return true


static func _context(q: Variant, initial: Dictionary) -> Dictionary:
	var s := initial.duplicate(true)
	s.units.erase("mate")
	s.units.a["pos"] = {"x": 0, "y": 0}
	s.units.b["pos"] = {"x": 2, "y": 0}
	s.units.a["controlMode"] = "pilot"
	s.units.b["controlMode"] = "pilot"
	s.stub.units.a["abilities"] = [RIFLE, "stub:ability/scan", "stub:ability/repair"]
	s.stub.units.b["abilities"] = [RIFLE]
	s.rt["exits"] = [{"x": 0, "y": 0}]
	s.rt["commander"] = {"a": "pilot"}
	s.persons["pilot"] = {"morale": "steady", "attrsBase": {"resolve": 30}, "level": 1, "pools": {}, "contribs": []}
	var ctx := {"q": q, "s": s, "slot": "blue", "params": {"band": 1}, "danger": {}, "assignment": null,
		"rng": s.rng.duplicate(), "exec": q.exec}
	_refresh(ctx)
	return ctx


static func _refresh(ctx: Dictionary) -> void:
	ctx["know"] = Knowledge.update_knowledge(ctx.q, ctx.s, ctx.slot, Knowledge.empty_knowledge())
	ctx["view"] = Knowledge.masked_state(ctx.q, ctx.s, ctx.slot, ctx.know)


static func _scale(s: Dictionary, id: String, ratio: float) -> void:
	for part: Dictionary in s.units[id].parts.values():
		for layer: Dictionary in part.layers:
			layer["hp"] *= ratio


static func _needs_table(t: RefCounted, q: Variant, initial: Dictionary) -> void:
	var rows := [[1.0, 1, "steady", 0, 0], [0.25, 1, "steady", 1.5, 3], [1.0, 3, "steady", 0, 0],
		[1.0, 1, "breaking", 0, 3], [1.0, 1, "fleeing", 0, 3]]
	for row: Array in rows:
		var ctx := _context(q, initial)
		var s: Dictionary = ctx.s
		s["round"] = 3
		s.persons.pilot["morale"] = row[2]
		_scale(s, "a", row[0])
		for index: int in range(1, row[1]):
			var key := "b%d" % index
			s.units[key] = s.units.b.duplicate(true).merged({"id": key, "pos": {"x": 2 + index, "y": 0}}, true)
			s.stub.units[key] = s.stub.units.b.duplicate(true)
			s.rt.unitStatus[key] = "active"
		_refresh(ctx)
		ctx.params = {"survive": 2, "retreat": 3, "scout": 5, "protect": 7}
		ctx.assignment = {"unit": "a", "stance": "defend", "protect": "ally", "allowRetreat": true}
		var want := Score.want(ctx, "a")
		if Query.failed(want):
			t.eq(want.get("error"), "", "需求表資料")
			continue
		Oracle.equal(t, [want.survive, want.escape, want.retreat, want.scout, want.protect], [row[3], row[3], row[4], 1, 7], "需求估值表 " + str(row))
		t.eq(Score.force_ratio(q, s, ctx.view, "blue"), row[0] / float(row[1]), "需求的兵力比")
		ctx.know["visible"] = []
		t.eq(Score.want(ctx, "a").scout, 5, "無視野的 scout 全權重")


static func _scores(t: RefCounted, ctx: Dictionary) -> void:
	var agent := Agent.create_agent("a", "tactical")
	var s: Dictionary = ctx.s
	var q: Variant = ctx.q
	var shot := {"cmd": {"kind": "useAbility", "actor": "a", "ability": RIFLE, "target": {"unit": "b"}}}
	var low: Variant = Score.score_candidate(ctx, agent, shot)
	t.ok(not Query.failed(low) and low > 0, "合法正分攻擊")
	s.units["high"] = s.units.b.duplicate(true).merged({"id": "high", "pos": {"x": 2, "y": 2}}, true)
	s.stub.units["high"] = s.stub.units.b.duplicate(true).merged({"grade": "S"}, true)
	s.rt.unitStatus["high"] = "active"
	_refresh(ctx)
	var priority := {"cmd": {"kind": "useAbility", "actor": "a", "ability": RIFLE, "target": {"unit": "high"}}}
	var high: Variant = Score.score_candidate(ctx, agent, priority)
	t.ok(not Query.failed(high) and high > low, "等距高階值目標評分較高")
	s.units.erase("high")
	s.rt.unitStatus.erase("high")
	_refresh(ctx)
	ctx["danger"] = {"0,0": 100}
	t.eq(Score.score_candidate(ctx, agent, shot), low, "原地危險不壓低原地攻擊")
	ctx.assignment = {"unit": "a", "stance": "attack", "target": "b", "allowRetreat": false}
	ctx.params["focusBonus"] = 4
	t.eq(Score.score_candidate(ctx, agent, shot), low * 4, "原地攻擊的 focusBonus 乘數")
	ctx.assignment = null
	ctx.params["waitScore"] = 3
	t.eq(Score.score_candidate(ctx, agent, {"cmd": {"kind": "wait", "actor": "a"}}), 3, "profile 覆寫固定候選")
	ctx.params.erase("waitScore")
	ctx["danger"] = {"1,0": 2}
	var move := {"cmd": {"kind": "move", "actor": "a", "path": [{"x": 1, "y": 0}]}}
	t.eq(Score.score_candidate(ctx, agent, move), 0.3 - 0.02, "移動進展與危險增量")
	t.eq(Score.score_candidate(ctx, agent, {"cmd": {"kind": "wait", "actor": "a"}}), 0, "Wait 預設")
	t.eq(Score.score_candidate(ctx, agent, {"cmd": {"kind": "end", "actor": "a"}}), 0.01, "End 預設")
	t.eq(Score.score_candidate(ctx, agent, {"cmd": {"kind": "retreat", "actor": "a"}}), 0, "出口上無撤意")
	var repair := {"cmd": {"kind": "useAbility", "actor": "a", "ability": "stub:ability/repair", "target": {"unit": "a"}}}
	t.eq(Score.score_candidate(ctx, agent, repair), -INF, "滿血無治療收益")
	var scan := {"cmd": {"kind": "useAbility", "actor": "a", "ability": "stub:ability/scan", "target": {"unit": "b"}}}
	var initial_scan: Variant = Score.score_candidate(ctx, agent, scan)
	ctx.know.lastSeen["hidden"] = {"cell": {"x": 8, "y": 4}, "round": 0}
	t.eq(Score.score_candidate(ctx, agent, scan), initial_scan * 2, "有失聯情報的偵察增益")
	_scale(s, "a", 0.1)
	s["round"] = 3
	ctx.assignment = {"unit": "a", "stance": "hold", "allowRetreat": true}
	t.eq(Score.score_candidate(ctx, agent, {"cmd": {"kind": "eject", "actor": "a"}}), 4.5, "棄機生存估值")
	t.eq(Score.score_candidate(ctx, agent, {"cmd": {"kind": "retreat", "actor": "a"}}), 10, "撤離估值")
	var previous: Dictionary = ctx.view.units.b.parts.duplicate(true)
	for fraction: float in [0.0, 0.25, 2.0]:
		ctx.view.units.b["parts"] = previous.duplicate(true)
		_scale(ctx.view, "b", fraction)
		t.eq(Score.hp_fraction(q, ctx.view, "b"), minf(1, fraction), "總HP比例限制 0..1")


static func _search_purity(t: RefCounted, q: Variant, state: Dictionary) -> void:
	for id: String in ["tactical", "berserk"]:
		var ctx := _context(q, state)
		ctx.s.units.b["pos"] = {"x": 11, "y": 2}
		ctx.s.stub.units.a["perception"] = 2
		ctx.s.rt["deployZones"] = {"red": [{"x": 11, "y": 2}]}
		_refresh(ctx)
		ctx["searchEnabled"] = true
		var agent := Agent.create_agent("a", id)
		var memory := Search.build_search_route(ctx, agent)
		if Query.failed(memory):
			t.eq(memory.get("error"), "", "搜索路線資料")
			continue
		agent.memory["search"] = memory
		var known := ctx.duplicate(true)
		known.erase("q")
		known.erase("exec")
		var old: Dictionary = agent.memory.duplicate(true)
		var policy := Ai.get_policy(id)
		var candidates: Variant = policy.propose.call(ctx, agent)
		if not candidates is Array:
			t.ok(false, id + " 搜索候選")
			continue
		var positive := false
		for candidate: Dictionary in candidates:
			var score: Variant = policy.score.call(ctx, agent, candidate)
			if Query.failed(score):
				t.eq(score.get("error"), "", id + " 搜索評分")
				break
			positive = positive or (candidate.cmd.kind == "move" and score > 0)
		t.ok(positive, id + " 有搜索終點便前進")
		ctx.erase("q")
		ctx.erase("exec")
		Oracle.equal(t, ctx, known, id + " 搜索提案與評分不改完整輸入及 RNG")
		Oracle.equal(t, agent.memory, old, id + " 搜索記憶只由協調層提交")


static func _withdraw(t: RefCounted, q: Variant, state: Dictionary) -> void:
	var ctx := _context(q, state)
	ctx.s["round"] = 3
	ctx.s.persons.pilot["morale"] = "fleeing"
	ctx.s.rt["noRetreat"] = true
	var commands: Variant = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"), {"maxActions": 1})
	t.ok(commands is Array and commands.any(func(c: Dictionary) -> bool: return c.kind == "useAbility"), "禁撤的 fleeing 仍正常攻擊")
	for berserk: bool in [false, true]:
		ctx = _context(q, state)
		ctx.assignment = {"unit": "a", "stance": "hold", "allowRetreat": true, "intentMode": "retreat"}
		if berserk:
			ctx.s.units.a["controlMode"] = "berserk"
		commands = Agent.take_turn(ctx, Agent.create_agent("a", "berserk"), {"maxActions": 1})
		t.ok(commands is Array, "berserk 撤退交叉回合正常")
		if commands is Array:
			t.eq(commands.any(func(c: Dictionary) -> bool: return c.kind == "retreat"), not berserk, "僅真正失控拒撤退")
	ctx = _context(q, state)
	_scale(ctx.s, "a", 0.1)
	ctx.s.stub.units.a["tags"] = ["kaiju"]
	ctx.s["round"] = 4
	ctx.s.units.a["pos"] = {"x": 2, "y": 2}
	ctx.s.units.b["pos"] = {"x": 7, "y": 2}
	commands = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"))
	t.ok(commands is Array and commands.any(func(c: Dictionary) -> bool: return c.kind == "move"), "重傷怪獸實際前往出口")
	t.ok(commands is Array and commands.any(func(c: Dictionary) -> bool: return c.kind == "retreat"), "重傷怪獸實際撤離")


static func _rotation(t: RefCounted, q: Variant, state: Dictionary) -> void:
	for kind: String in ["lowPool", "negative", "noRelief"]:
		var ctx := _context(q, state)
		var s: Dictionary = ctx.s
		s["round"] = 4
		s.rt["maxRounds"] = 40
		s.units["mate"] = state.units.mate.duplicate(true)
		s.units.mate["controlMode"] = "pilot"
		s.stub.units.mate["abilities"] = []
		s.rt.unitStatus["mate"] = "active" if kind != "noRelief" else "dead"
		s.units.a.pools["energy"] = {"cur": 1, "max": 20, "band": 0, "regen": 0}
		var original: Dictionary = q.abilities[RIFLE]
		if kind == "lowPool":
			q.abilities[RIFLE] = original.merged({"costs": [{"owner": "mech", "pool": "energy", "amount": 1}]}, true)
		elif kind == "negative":
			s.units.a.contribs.append({"path": "self.attrs.evasion", "op": "mul", "value": 0.5})
		else:
			_scale(s, "a", 0.1)
		_refresh(ctx)
		var plans := [{"unit": "a", "stance": "attack", "allowRetreat": false}]
		if kind != "noRelief":
			plans.append({"unit": "mate", "stance": "attack", "allowRetreat": false})
		var memory: Dictionary = {}
		t.eq(Intent.plan_intent(ctx, memory, plans), null, kind + " 輪替規畫")
		t.eq(plans[0].get("intentMode"), null if kind == "noRelief" else "regroup", "缺補給或負面狀態輪替需友軍頂上")
		q.abilities[RIFLE] = original

	for enabled: bool in [false, true]:
		var ctx := _context(q, state)
		_scale(ctx.s, "a", 0.1)
		ctx.s.persons.pilot["morale"] = "fleeing"
		ctx.s["round"] = 1
		if enabled:
			ctx.s.rt["objectives"] = [{"kind": "escort", "for": "blue", "params": {"unit": "a"}, "onComplete": "win"}]
		var commands: Variant = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"))
		if commands is Array:
			t.eq(commands.any(func(cmd: Dictionary) -> bool: return cmd.kind == "retreat"), enabled, "首輪舊傷不撤，護送任務仍可撤")
		else:
			t.ok(false, "首輪撤離交叉回合正常")
