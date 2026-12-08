extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Policy = preload("res://game/ai/policy.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Search = preload("res://game/ai/search.gd")
const Danger = preload("res://game/ai/danger.gd")
const Score = preload("res://game/ai/score.gd")
const Strategy = preload("res://game/ai/strategy.gd")
const Intent = preload("res://game/ai/intent.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")

static func policies(t: RefCounted, q: Variant, cases: Array) -> bool:
	for index: int in cases.size():
		var item: Dictionary = cases[index]
		var label := "%s %s" % [item.id, index]
		var ctx := Oracle.copy(t, item.initial)
		var agent := Oracle.copy(t, item.agent)
		if ctx.is_empty() or agent.is_empty():
			return false
		ctx["q"] = q
		var policy := Ai.get_policy(item.id)
		var candidates: Variant = policy.propose.call(ctx, agent)
		if not Oracle.equal(t, candidates, item.scored.map(func(entry: Dictionary) -> Dictionary: return entry.c), label + " 候選順序"):
			continue
		var scored: Array = []
		for c: Dictionary in candidates:
			scored.append({"c": c, "score": policy.score.call(ctx, agent, c), "key": Policy.candidate_key(c)})
		if not Oracle.equal(t, scored, item.scored, label + " 全部分數與排序鍵"):
			continue
		Oracle.equal(t, agent.memory, item.memory, label + " 策略記憶")
		ctx.erase("q")
		Oracle.equal(t, ctx, item.initial, label + " 查詢不改狀態或 RNG")
		var result: Variant = Policy.select_candidate(ctx.rng, scored, policy.get("band", ctx.params.get("band", 0.8)))
		Oracle.equal(t, {"choice": result, "scored": scored}, {"choice": item.choice, "scored": item.scored}, label + " 決定與候選引用")
		Oracle.equal(t, ctx.rng, item.rng, label + " RNG")
	return true


static func search(t: RefCounted, q: Variant, data: Dictionary) -> bool:
	var ctx := Oracle.copy(t, data.initial)
	if ctx.is_empty():
		return false
	ctx["q"] = q
	for i: int in data.routes.size():
		Oracle.equal(t, Search.build_search_route(ctx, Agent.create_agent("a%d" % i, "tactical")), data.routes[i], "搜索路線 %d" % i)
	var agent := Agent.create_agent("a0", "tactical", {"search": data.routes[0], "keep": 7})
	for progress: Dictionary in data.progress:
		ctx.view.units.a0["pos"] = progress.cell.duplicate()
		var next := Search.reduce_search_progress(ctx, agent, Search.read_search_memory(agent))
		Oracle.equal(t, next, progress.memory, "搜索提交 %s" % progress.cell)
		agent.memory["search"] = next
		Oracle.equal(t, Search.reduce_search_progress(ctx, agent, Search.read_search_memory(agent)), next, "搜索冪等")
		Oracle.equal(t, Knowledge.search_cells(ctx, agent), progress.goal, "下一搜索航點")
	t.eq(agent.memory.keep, 7, "搜索保留未相關記憶")
	for item: Dictionary in data.cases:
		t.eq(Search.search_allowed(ctx, agent, item.policy, {"intent": item.intent}), item.allowed, "搜索適用性 %s %s" % [item.policy, item.intent])
	Oracle.equal(t, ctx.rng, data.initial.rng, "搜索不耗 RNG")
	var ascii: Array = data.collation.input.duplicate()
	Query.stable_sort(ascii, Query.locale_less)
	Oracle.equal(t, ascii, data.collation.sorted, "Node localeCompare 的 ASCII 標點／大小寫／數字順序")
	var tied: Array = data.collation.stable.duplicate()
	Query.stable_sort(tied, func(a: Dictionary, b: Dictionary) -> bool:
		return Query.locale_less(a.id, b.id))
	Oracle.equal(t, tied, data.collation.stableSorted, "Node localeCompare 相同 ID 穩定順序")
	var wire: Dictionary = data.transport
	var undefined := Undefined.value()
	var shared := {"preserved": undefined}
	var negative_zero := "0000000000000080".hex_decode().decode_double(0)
	var expected := {"undef": undefined, "nil": null, "array": [undefined, null, negative_zero, INF, -INF, NAN],
		"literal": {"$sim": "number", "value": "Infinity"},
		"alias": [shared, {"item": shared}]}
	Oracle.equal(t, wire, expected, "TS 快照保留 own undefined、null、非有限數與標記字面")
	t.ok(is_same(wire.alias[0], wire.alias[1].item), "TS 快照保留重複容器引用")
	return true


static func knowledge_score(t: RefCounted, q: Variant, data: Dictionary) -> bool:
	var ctx := Oracle.copy(t, data.initial)
	if ctx.is_empty():
		return false
	ctx["q"] = q
	var s: Dictionary = ctx.s
	var know := Knowledge.update_knowledge(q, s, ctx.slot, Knowledge.empty_knowledge())
	Oracle.equal(t, know, ctx.know, "共享感測、藏敵")
	var view := Knowledge.masked_state(q, s, ctx.slot, know)
	Oracle.equal(t, view, ctx.view, "完整情報狀態")
	Oracle.equal(t, Danger.danger_map(q, view, ctx.slot, know), ctx.danger, "危險圖")
	var expected: Dictionary = data.known
	Oracle.equal(t, Knowledge.public_layers(q, s, "b"), expected.publicLayers, "公開層")
	var event := {"seq": 0, "round": 1, "type": "AbilityUsed", "payload": {"unit": "a", "ability": "stub:ability/scan", "target": "b"}}
	Oracle.equal(t, Knowledge.observe(q, s, know, ctx.slot, [event]), expected.scan, "掃描揭露")
	Oracle.equal(t, Knowledge.known_pursuit_cells(ctx, "a"), expected.pursues, "已知追擊")
	Oracle.equal(t, Score.preview_outcome(q, view, data.shot), expected.preview, "條件預覽命中損傷")
	Oracle.equal(t, Score.preview_outcome(q, view, data.shot, {"x": 11, "y": 4}), expected.previewMove, "不可達先移動")
	Oracle.equal(t, Score.want(ctx, "a", "b"), expected.want, "需求估值")
	Oracle.equal(t, Score.tactic_weights(q, s, "a", data.shot.ability), expected.weights, "戰術估值")
	Oracle.equal(t, Score.target_value(q, view, "b", "b"), expected.targetValue, "集火估值")
	Oracle.equal(t, Score.score_candidate(ctx, Agent.create_agent("a", "tactical"), {"cmd": data.shot}), expected.score, "完整單次評分")
	ctx.erase("q")
	Oracle.equal(t, ctx, data.initial, "評分與 preview 不改輸入及 RNG")
	for item: Dictionary in data.aged:
		s["round"] = item.round
		s.units.b["pos"] = item.pos.duplicate()
		know = Knowledge.update_knowledge(q, s, "blue", data.initial.know)
		view = Knowledge.masked_state(q, s, "blue", know)
		Oracle.equal(t, know, item.know, "TTL 情報")
		Oracle.equal(t, view, item.view, "TTL 狀態")
		var pursuit: Variant = Knowledge.pursuit_cells(ctx.merged({"q": q, "view": view, "know": know}, true), "a")
		Oracle.equal(t, {"know": know, "pursuit": pursuit}, {"know": item.know, "pursuit": item.pursuit}, "TTL 追擊座標及情報引用")
	return true


static func intent(t: RefCounted, q: Variant, cases: Array) -> bool:
	for index: int in cases.size():
		var item: Dictionary = cases[index]
		var ctx := Oracle.copy(t, item.initial)
		ctx["q"] = q
		var memory := Oracle.copy(t, item.snapshotMemory)
		var assignments := [{"unit": "a", "stance": "hold", "allowRetreat": false}]
		var label := "%s %s" % [item.inferred.kind, index]
		Oracle.equal(t, Intent.infer_intent(ctx), item.inferred, label + " objective 優先")
		t.eq(Intent.plan_intent(ctx, memory, assignments), null, label + " 規劃")
		Oracle.equal(t, memory, item.memory, label + " 撤退 AND 記憶")
		Oracle.equal(t, assignments, item.plans, label + " 意圖分配")
		var strategy := Strategy.create_default_strategy()
		Oracle.equal(t, strategy.round_plan(ctx), item.strategy, label + " 策略")
		Oracle.equal(t, Intent.individual_retreat(ctx, "a"), item.retreat, label + " 個體撤離")
		Oracle.equal(t, Objectives.objective_info(q, ctx.view, "blue"), item.info, label + " 目標情報")
		Oracle.equal(t, Objectives.objective_move_value(ctx, "a", ctx.s.units.a.pos, {"x": 2, "y": 2}), item.move, label + " 目標移動")
	return true


static func turns(t: RefCounted, q: Variant, cases: Array) -> bool:
	for item: Dictionary in cases:
		var s := Oracle.copy(t, item.before)
		if s.is_empty():
			return false
		var ai := Ai.create_faction_ai(item.opts)
		var label: String = item.opts.policy
		t.eq(Ai.start_round(ai, q, s), null, label + " 陣營輪規劃")
		var attempted: Array = []
		var exec := func(state: Dictionary, cmd: Dictionary) -> Dictionary:
			var result: Dictionary = q.exec(state, cmd)
			var actual := {"cmd": cmd, "result": result, "state": state}
			var index := attempted.size()
			var expected: Variant = item.steps[index] if index < item.steps.size() else null
			attempted.append(index)
			Oracle.equal(t, actual, expected, "%s 指令步 %s" % [label, index])
			return result
		var commands: Variant = Ai.run_unit_turn(ai, q, s, "a", exec, {"maxActions": 2})
		t.eq(attempted.size(), item.steps.size(), label + " 指令嘗試數")
		Oracle.equal(t, commands, item.commands, label + " 成功指令")
		Oracle.equal(t, s, item.after, label + " 完整終態與戰鬥 RNG")
		Oracle.equal(t, ai.agents, item.agents, label + " 代理記憶")
		Oracle.equal(t, ai.know, item.know, label + " 陣營知識")
		Oracle.equal(t, ai.assignments, item.assignments, label + " 陣營分配")
		Oracle.equal(t, ai.rng, item.rng, label + " AI RNG")
	return true
