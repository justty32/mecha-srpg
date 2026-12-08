extends RefCounted

const Smoke = preload("res://tests/godot/ai/compile_smoke.gd")
const Cases = preload("res://tests/godot/ai/oracle_cases.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Stub = preload("res://tests/godot/ai/stub_rules.gd")
const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Objectives = preload("res://game/ai/objectives.gd")
const ObjectiveCache = preload("res://game/ai/objective_cache.gd")
const RulesAdapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Rng = preload("res://game/core/rng.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")

static func run(t: RefCounted) -> bool:
	if not Smoke.run(t) or not _clone_memories(t):
		return false
	t.ok(not Oracle.first_diff(9007199254740993, 9007199254740992.0).is_empty(), "oracle 找出跨 2^53 的 int/float 首差")
	t.ok(not Oracle.first_diff(9007199254740993, 9007199254740992).is_empty(), "oracle 精確比較大整數")
	t.eq(Oracle.first_diff(0, 0.0), "", "oracle 接受同值的 int/float")
	t.eq(Oracle.first_diff(NAN, NAN), "", "oracle 保留 NaN 比對語義")
	var undefined := Undefined.value()
	t.ok(not Oracle.first_diff({"defined": undefined}, {}).is_empty(), "額外 own undefined 與缺欄不同")
	t.ok(not Oracle.first_diff({}, {"defined": undefined}).is_empty(), "缺欄與期望 own undefined 不同")
	t.ok(not Oracle.first_diff([null], [undefined]).is_empty(), "陣列 null 與 undefined 不同")
	var negative_zero_bytes := "0000000000000080".hex_decode()
	var negative_zero := negative_zero_bytes.decode_double(0)
	t.ok(not Oracle.first_diff(0.0, negative_zero).is_empty(), "原生 oracle 保留負零符號")
	t.eq(Oracle.first_diff({"defined": undefined}, {"defined": Undefined.value()}), "", "own undefined 同值")
	var shared := {"item": 4}
	var shared_copy := {"item": 4}
	var linked := [{"child": shared}, shared]
	var linked_copy := [{"child": shared_copy}, shared_copy]
	var isolated := [{"child": {"item": 4}}, {"item": 4}]
	t.eq(Oracle.first_diff(linked, linked_copy), "", "獨立複本保留相同別名拓撲")
	t.eq(Oracle.first_diff(isolated, [{"child": {"item": 4}}, {"item": 4}]), "", "兩邊同值容器都獨立")
	t.ok(Oracle.first_diff(linked, isolated).begins_with("$[1] 實際"), "比對找出實際多出的別名")
	t.ok(Oracle.first_diff(isolated, linked).begins_with("$[1] 期望"), "比對找出實際丟失的別名")
	var another := {"item": 4}
	var another_copy := {"item": 4}
	t.ok(Oracle.first_diff([shared, another, shared], [shared_copy, another_copy, another_copy]).begins_with("$[2]"), "同值容器指向不同的先前路徑仍是首差")
	var defs := Files.read_json("res://tests/godot/fixtures/ai/abilities.json")
	if not Result.is_ok(defs):
		t.ok(false, "讀取替身能力")
		return false
	var query := Stub.new(defs.value)
	for item: Array in [["policies", Cases.policies], ["search", Cases.search], ["knowledge-score", Cases.knowledge_score],
		["intent", Cases.intent], ["turns", Cases.turns]]:
		var fixture := Oracle.read(item[0])
		if not Result.is_ok(fixture):
			t.eq(fixture.get("error"), "", "讀取 " + item[0])
			return false
		if item[1].call(t, query, fixture.value) != true:
			return false
	var fixture := Oracle.read("turns")
	return _stop_and_error(t, query, fixture.value[0].before) and _objective_cache(t, defs.value, fixture.value[0].before)


static func _objective_cache(t: RefCounted, defs: Dictionary, state: Dictionary) -> bool:
	var good := Stub.new(defs)
	var bad := Stub.new(defs)
	bad.failure = "abilities_of"
	var view := Oracle.copy(t, state)
	if view.is_empty():
		return false
	var first := Objectives.objective_info(good, view, "blue")
	t.ok(not Query.failed(first), "公開目標原始快照成功建 memo")
	var other_slot := Objectives.objective_info(good, view, "red")
	t.ok(not is_same(first, other_slot), "同快照不同slot使用獨立memo")
	var retained: Array[Dictionary] = []
	for i in 45:
		var other := {"units": {}, "marker": i}
		retained.append(other)
		Objectives.objective_info(good, other, "blue")
	t.ok(is_same(first, Objectives.objective_info(bad, view, "blue")), "跨查詢與 A→多個 view→A 保留raw memo")
	for other in retained:
		Ai.release_objective_snapshot(other)
	Ai.release_objective_snapshot(view)
	var before := ObjectiveCache.entries().size()
	t.ok(Query.failed(Objectives.objective_info(bad, view, "blue")), "顯式釋放後重新查詢並取得首錯")
	t.eq(ObjectiveCache.entries().size(), before, "失敗新查詢未留下cache條目")
	var rebuilt := Objectives.objective_info(good, view, "blue")
	t.ok(not Query.failed(rebuilt) and not is_same(first, rebuilt), "錯誤未快取，成功可重建")
	Ai.release_objective_snapshot(view)

	var turn := Agent.new()
	turn._env = {"q": RulesAdapter.create_rules_query(null)}
	t.ok(Query.uses_native_adapter(turn._env.q), "正式 adapter 可釋放私有快照")
	for i in 45:
		var private_view := {"units": {}, "marker": i}
		turn._cached = {"view": private_view}
		Objectives.objective_info(good, private_view, "blue")
		turn._clear_snapshot()
	t.eq(ObjectiveCache.entries().size(), before, "45個私有決策快照均可顯式釋放")
	turn._cached = {"view": view}
	turn._external_snapshot = true
	rebuilt = Objectives.objective_info(good, view, "blue")
	turn._clear_snapshot()
	t.ok(is_same(rebuilt, Objectives.objective_info(bad, view, "blue")), "交給自訂回呼的快照保留raw memo")
	Ai.release_objective_snapshot(view)
	return true


static func _stop_and_error(t: RefCounted, query: RefCounted, state: Dictionary) -> bool:
	var ai := Ai.create_faction_ai({"slot": "blue", "seed": 31, "params": {"band": 1}})
	var s := state.duplicate(true)
	var stop := {"ok": false, "error": "maxSteps", "stop": true}
	var attempted: Array = []
	var exec := func(_s: Dictionary, cmd: Dictionary) -> Dictionary:
		attempted.append(cmd)
		return stop
	var before: Dictionary = ai.rng.duplicate()
	Oracle.equal(t, Ai.run_unit_turn(ai, query, s, "a", exec), stop, "上游 stop 結束本次決策")
	t.eq(attempted.size(), 1, "stop 後不重試、不補 End")
	Oracle.equal(t, ai.rng, before, "stop 後沒有後續抽樣")
	Oracle.equal(t, s, state, "未成功指令不改狀態")
	query.failure = "perception"
	var failed: Variant = Ai.run_unit_turn(ai, query, s, "a", exec)
	t.ok(Query.failed(failed), "規則查詢錯誤明確上傳")
	t.eq(query.calls, ["perception"], "首錯立即停止後續查詢")
	t.eq(attempted.size(), 1, "查詢錯誤不下指令")
	Oracle.equal(t, ai.rng, before, "查詢錯誤不耗 RNG")
	query.failure = ""
	query.calls.clear()
	query.failure = "abilities_of"
	var deep: Variant = Ai.run_unit_turn(ai, query, s, "a", exec)
	t.ok(Query.failed(deep), "評分前的深層查詢錯誤")
	t.eq(query.calls, ["abilities_of"], "危險圖首錯終止掃描")
	t.eq(attempted.size(), 1, "深層錯誤不下指令")
	Oracle.equal(t, ai.rng, before, "深層錯誤不耗 RNG")
	query.failure = ""
	query.calls.clear()
	ai.params["band"] = 0.8
	var one_draw: Dictionary = ai.rng.duplicate()
	Rng.next_float(one_draw)
	Oracle.equal(t, Ai.run_unit_turn(ai, query, s, "a", exec), stop, "抽樣之後 stop 仍短路")
	t.eq(attempted.size(), 2, "抽樣後也只嘗試一次")
	Oracle.equal(t, ai.rng, one_draw, "抽樣後 stop 精確只取一次")
	return true


static func _clone_memories(t: RefCounted) -> bool:
	var shared := {"count": 2}
	var original := {"first": shared, "second": shared}
	original["cycle"] = original
	var agent := Agent.create_agent("u", "scripted", original)
	if Query.failed(agent):
		original.erase("cycle")
		t.eq(agent.get("error"), "", "代理記憶 clone 成功")
		return false
	var copy: Dictionary = agent.memory
	t.ok(is_same(copy, copy.cycle), "代理記憶 clone 保留環")
	t.ok(is_same(copy.first, copy.second), "代理記憶 clone 保留別名")
	t.ok(not is_same(copy.first, shared), "代理記憶 clone 不污染原共享物件")
	copy.erase("cycle")
	original.erase("cycle")
	var failure := Ai.create_faction_ai({"slot": "blue", "seed": 31, "memory": {"u": {"callback": Callable()}}})
	t.ok(Query.failed(failure), "不可 clone 的內部資料回 Result")
	return true
