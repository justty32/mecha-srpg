extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Rules = preload("res://game/rules/index.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Result = preload("res://game/core/result.gd")
const Query = preload("res://game/ai/rules_query.gd")

static func run(t: RefCounted) -> bool:
	var loaded := Oracle.load_base()
	t.eq(loaded.errors, [], "AI 整合原始內容")
	if not loaded.errors.is_empty():
		return false
	var fixture := Oracle.read("integration")
	if not Result.is_ok(fixture):
		t.eq(fixture.get("error"), "", "AI 整合 oracle")
		return false
	var data: Dictionary = fixture.value
	var transport := Oracle.copy(t, data.transport.before)
	_apply_edits(transport, data.transport.changes)
	if not Oracle.equal(t, transport, data.transport.after, "原狀態差量區分刪欄、增加 undefined、null 及非有限數"):
		return false
	var db: Variant = loaded.db
	var created: Variant = Rules.create_battle(db, data.setup, data.seed)
	if not Result.is_ok(created):
		t.eq(created.get("error"), "", "AI 建立真規則戰局")
		return false
	var ctx := {"db": db, "s": created.value}
	var started: Variant = Rules.start_battle(ctx)
	if not Result.is_ok(started):
		t.eq(started.get("error"), "", "AI 啟動真規則戰局")
		return false
	var state: Dictionary = ctx.s
	var q := Adapter.create_rules_query(db)
	var executor := Adapter.create_rules_exec(db)
	var expected := Oracle.copy(t, data.initial)
	if not Oracle.equal(t, state, expected, "AI 整合初始狀態"):
		return false
	var ais: Array = []
	for slot: String in ["player", "enemy"]:
		var ai := Ai.create_faction_ai({"slot": slot, "seed": data.seed})
		if Query.failed(ai):
			t.eq(ai.get("error"), "", "AI 初始化")
			return false
		ais.append(ai)
	var actor: Variant = Rules.current_actor(state)
	var prior := Oracle.copy(t, state)
	var preview: Variant = q.preview_command(state, {"kind": "end", "actor": actor})
	if Query.failed(preview):
		t.eq(preview.get("error"), "", "真規則預覽")
		return false
	Oracle.equal(t, state, prior, "真規則 AI 預覽端不改完整狀態及 RNG")
	for index: int in data.turns.size():
		var started_us := Time.get_ticks_usec()
		print("AI_INTEGRATION BEGIN turn=", index, " actor=", data.turns[index].actor)
		if not _turn(t, state, expected, ais, q, executor, data.turns[index], index):
			return false
		print("AI_INTEGRATION END turn=", index, " elapsed_us=", Time.get_ticks_usec() - started_us)
	print("AI_INTEGRATION repeat_seed begin")
	var repeated := _repeat_seed(t, db, data.setup)
	print("AI_INTEGRATION repeat_seed end matched=", repeated)
	return repeated


static func _turn(t: RefCounted, state: Dictionary, expected: Dictionary, ais: Array, q: Variant, executor: Callable, turn: Dictionary, index: int) -> bool:
	var prefix := "AI 整合 turn %d %s " % [index, turn.actor]
	var actor: Variant = Rules.current_actor(state)
	if not Oracle.equal(t, actor, turn.actor, prefix + "行動單位"):
		return false
	if turn.roundStart:
		for ai: Dictionary in ais:
			if not Oracle.equal(t, Ai.start_round(ai, q, state), null, prefix + "輪策略"):
				return false
	var current: Dictionary = ais[0] if ais[0].slot == state.units[actor].owner else ais[1]
	var from: int = state.log.events.size()
	var attempted := {"count": 0, "mismatch": false}
	var exec := func(s: Dictionary, cmd: Dictionary) -> Dictionary:
		var attempt: int = attempted.count
		attempted["count"] += 1
		var label := prefix + "command %d " % attempt
		if attempt >= turn.attempts.size():
			t.ok(false, label + "多出指令")
			attempted["mismatch"] = true
			return Result.failure(label + "多出指令")
		var step: Dictionary = turn.attempts[attempt]
		var before: Dictionary = s.rng.duplicate()
		var position := " [戰鬥 RNG 前 %s / %s，AI RNG %s / %s]" % [before, step.beforeRng, current.rng, step.aiRng]
		if not Oracle.equal(t, cmd, step.cmd, label + "命令" + position) \
			or not Oracle.equal(t, before, step.beforeRng, label + "戰鬥 RNG 前" + position) \
			or not Oracle.equal(t, current.rng, step.aiRng, label + "AI RNG" + position):
			attempted["mismatch"] = true
			return Result.failure(label + "命令或 RNG 不匹配")
		var reply: Dictionary = executor.call(s, cmd)
		_apply_edits(expected, step.edits)
		position += " [戰鬥 RNG 後 %s / %s]" % [s.rng, step.afterRng]
		var linked_reply: Dictionary = step.reply.duplicate()
		if linked_reply.ok:
			linked_reply.events = step.replyEventIndices.map(func(event_index: Variant) -> Dictionary:
				return expected.log.events[int(event_index)])
		if not Oracle.equal(t, reply, step.reply, label + "結果" + position) \
			or not Oracle.equal(t, {"state": s, "reply": reply}, {"state": expected, "reply": linked_reply}, label + "全狀態及回覆引用" + position):
			attempted["mismatch"] = true
			return Result.failure(label + "結果或狀態不匹配")
		return reply
	var commands: Variant = Ai.run_unit_turn(current, q, state, actor, exec)
	if attempted.mismatch:
		return false
	if not Oracle.equal(t, commands, turn.commands, prefix + "命令列表 [戰鬥 RNG %s / %s，AI RNG %s / %s]" % [state.rng, expected.rng, current.rng, turn.ais[0 if ais[0].slot == current.slot else 1].rng]):
		return false
	t.eq(attempted.count, turn.attempts.size(), prefix + "指令數")
	for i: int in ais.size():
		var ai: Dictionary = ais[i]
		if not is_same(ai, current):
			if not Oracle.equal(t, Ai.observe_events(ai, q, state, state.log.events.slice(from)), null, prefix + "觀察指令"):
				return false
		var actual := {"slot": ai.slot, "know": ai.know, "rng": ai.rng, "agents": ai.agents, "assignments": ai.assignments}
		if not Oracle.equal(t, actual, turn.ais[i], prefix + "AI 狀態 %s [戰鬥 RNG %s / %s，AI RNG %s / %s]" % [ai.slot, state.rng, expected.rng, ai.rng, turn.ais[i].rng]):
			return false
	return true


static func _apply_edits(state: Dictionary, edits: Array) -> void:
	for edit: Dictionary in edits:
		var path: Array = edit.path
		var owner: Variant = state
		for i: int in range(path.size() - 1):
			owner = owner[int(path[i])] if owner is Array else owner[path[i]]
		var key: Variant = int(path.back()) if owner is Array else path.back()
		if edit.has("append"):
			owner[key].append_array(edit.append.duplicate(true))
		elif edit.has("value"):
			var value: Variant = edit.value
			owner[key] = value.duplicate(true) if value is Array or value is Dictionary else value
		else:
			owner.erase(key)


static func _repeat_seed(t: RefCounted, db: Variant, setup: Dictionary) -> bool:
	var first := _battle(db, setup, 9)
	if not Result.is_ok(first):
		t.eq(first.get("error"), "", "seed9 首次執行")
		return false
	var second := _battle(db, setup, 9)
	if not Result.is_ok(second):
		t.eq(second.get("error"), "", "seed9 第二次執行")
		return false
	return Oracle.equal(t, first.value, second.value, "seed9 指令、事件、全狀態及雙 RNG 決定性")


static func _battle(db: Variant, setup: Dictionary, seed: int) -> Dictionary:
	var built: Variant = Rules.create_battle(db, setup, seed)
	if not Result.is_ok(built):
		return built
	var state: Dictionary = built.value
	var started: Variant = Rules.start_battle({"db": db, "s": state})
	if not Result.is_ok(started):
		return started
	var q := Adapter.create_rules_query(db)
	var exec := Adapter.create_rules_exec(db)
	var ais: Array = [Ai.create_faction_ai({"slot": "player", "seed": seed}), Ai.create_faction_ai({"slot": "enemy", "seed": seed})]
	var round := -1
	var commands: Array = []
	for i: int in 200:
		var actor: Variant = Rules.current_actor(state)
		if Query.failed(actor):
			return actor
		if actor == null or Query.runtime(state).get("outcome") != null:
			break
		if state.round != round:
			round = state.round
			for ai: Dictionary in ais:
				var result: Variant = Ai.start_round(ai, q, state)
				if Query.failed(result):
					return result
		var active := 0 if state.units[actor].owner == ais[0].slot else 1
		var before: int = state.log.events.size()
		var turn: Variant = Ai.run_unit_turn(ais[active], q, state, actor, exec)
		if Query.failed(turn):
			return turn
		commands.append_array(turn)
		var observed: Variant = Ai.observe_events(ais[1 - active], q, state, state.log.events.slice(before))
		if Query.failed(observed):
			return observed
		if turn.is_empty() and Rules.current_actor(state) == actor:
			return Result.failure("seed9 沒有推進行動順序")
	if commands.is_empty():
		return Result.failure("seed9 沒有指令")
	return Result.success({"commands": commands, "state": state, "aiRng": [ais[0].rng, ais[1].rng]})
