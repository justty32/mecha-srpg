extends RefCounted
const Session = preload("res://game/sim/session.gd")
const View = preload("res://game/mcp/battle_view.gd")
const Results = preload("res://game/mcp/result.gd")
var env: Variant
var battles: Dictionary = {}
var serial: int = 0

func _init(environment: Variant) -> void: env = environment

func build(sim: Dictionary, seed: Variant, player: String, spectate: bool, auto: bool) -> Dictionary:
	var loaded: Dictionary = env.battle_db()
	if not loaded.ok: return loaded
	var created := Session.create_session({"db": loaded.value, "sim": sim, "seed": seed, "human": [] if spectate else [player], "maxSteps": 9007199254740991})
	if not created.ok: return created
	var view := View.new(created.value, player, spectate)
	if not view.error.is_empty():
		var message: String = view.error
		view.close()
		return {"ok": false, "error": message}
	return {"ok": true, "value": {"session": created.value, "view": view, "sim": sim, "seed": seed, "playerSlot": player, "spectate": spectate, "autoAdvance": auto}}

func register(battle: Dictionary) -> Dictionary:
	serial += 1
	var id := "b%d" % serial
	battles[id] = battle
	return observation(id, battle)

func get_battle(id: Variant) -> Dictionary:
	if not battles.has(str(id)): return {"ok": false, "error": "找不到戰鬥 %s；請先呼叫 battle_new。" % id}
	return {"ok": true, "value": battles[str(id)]}

func close(id: String) -> bool:
	if not battles.has(id): return false
	battles[id].view.close()
	battles.erase(id)
	return true

func close_all() -> void:
	for id: String in battles.keys(): close(id)

static func turn_key(session: Variant) -> String:
	var seq: Variant = null
	for event: Dictionary in session.state.log.events:
		if event.type == "TurnStart": seq = event.seq
	return "%s:%s" % [session.current_actor(), seq]

func advance(battle: Dictionary, until: String = "human", maximum: int = 2000) -> Dictionary:
	var s: Variant = battle.session
	var before: int = s.commands.size()
	var key := turn_key(s)
	var retried := false
	while s.commands.size() - before < maximum:
		var outcome: Variant = s.outcome()
		if failed(outcome): return outcome
		var human: Variant = s.is_human_turn()
		if failed(human): return human
		var actor: Variant = s.current_actor()
		if failed(actor): return actor
		if outcome != null or human or actor == null: break
		var step: Variant = battle.view.track(s.step_ai)
		if step is Dictionary and step.get("ok") == false and step.has("error"): return step
		if step == null:
			if retried: break
			retried = true
			continue
		retried = false
		if until == "command" or until == "unit" and turn_key(s) != key: break
	return {"ok": true, "value": s.commands.size() - before}

static func failed(value: Variant) -> bool:
	return value is Dictionary and value.get("ok") == false and value.has("error")

func turn_line(b: Dictionary) -> String:
	var status: Dictionary = b.view.status()
	if status.outcome != null: return "戰鬥結束：%s（%s）" % [b.view.slot_name(status.outcome.winner) if status.outcome.winner != null else "平局", status.outcome.reason]
	var actor: Variant = b.session.current_actor()
	var pools: Array = []
	if status.current != null and status.current.playerTurn and b.session.state.units.has(actor):
		for pid: Variant in b.session.state.units[actor].seats.values():
			var pool: Variant = b.session.state.persons.get(pid, {}).get("pools", {}).get("ap")
			if pool != null: pools.append("%s/%s" % [View.display(pool.cur),View.display(pool.max)])
	return "輪到 %s %s（%s%s）" % [actor if actor != null else "無", status.current.name if status.current != null else "", "玩家" if b.session.is_human_turn() else "AI", "，ap " + "、".join(pools) if not pools.is_empty() else ""]

func observation(id: String, b: Dictionary, detail: String = "brief", map: bool = false, window: Dictionary = {}) -> Dictionary:
	var data: Dictionary = {"id": id, "playerSlot": b.playerSlot, "spectate": b.spectate, "autoAdvance": b.autoAdvance}
	data.merge(b.view.status())
	if not b.view.error.is_empty(): return Results.failure(b.view.error)
	for field: String in ["objectives", "globals", "units", "departed"]:
		data[field] = b.view.units(detail) if field == "units" else b.view.call(field)
		if not b.view.error.is_empty(): return Results.failure(b.view.error)
	var sc: Variant = b.session.content_db.get_def("scenario", b.sim.get("scenario", ""))
	var lines: Array = []
	if sc != null:
		for key: String in ["name", "brief"]:
			if sc.has(key): data[key] = sc[key]; lines.append(sc[key])
	lines.append("%s 第 %s/%s 輪；%s" % [id, data.round, data.rounds if data.rounds != null else "∞", turn_line(b)])
	for o: Dictionary in data.objectives: lines.append(o.text)
	var globals: Array = []
	for key: String in data.globals: globals.append(("潮汐" if key == "tide" else "光照") + " " + str(data.globals[key]))
	lines.append("全域效果：" + ("；".join(globals) if not globals.is_empty() else "無"))
	for unit: Dictionary in data.units:
		lines.append(unit.summary)
		unit.erase("summary")
	if not data.departed.is_empty(): lines.append("已退場敵方：" + "、".join(data.departed.map(func(d: Dictionary) -> String: return "%s %s（第 %s 輪%s）" % [d.id,d.name,d.round,d.status])))
	if map:
		data["map"] = b.view.map_view(window)
		if not b.view.error.is_empty(): return Results.failure(b.view.error)
		lines.append("\n".join(data.map.rows))
		lines.append(data.map.key)
		lines.append("；".join(data.map.legend.map(func(u: Dictionary) -> String: return "%s=%s %s" % [u.glyph,u.id,u.name])))
	return Results.success("\n".join(lines), data)

func activity(id: String, b: Dictionary, from: int, extra: Dictionary = {}) -> Dictionary:
	if not b.view.error.is_empty(): return Results.failure(b.view.error)
	var lines := merge_moves(b.view.events.filter(func(event: Dictionary) -> bool: return event.seq >= from))
	var shown: Array = lines.slice(0, 40)
	var summary: Array = shown.map(func(event: Dictionary) -> String: return "[%s] 第%s輪 %s" % [event.seq, event.round, event.text])
	if lines.size() > shown.size(): summary.append("另有 %s 行，請用 battle_events 讀取。" % (lines.size() - shown.size()))
	summary.append(turn_line(b))
	var data: Dictionary = {"id": id}
	data.merge(b.view.status())
	if not b.view.error.is_empty(): return Results.failure(b.view.error)
	data.merge({"eventLines": lines.size(), "omitted": lines.size() - shown.size(), "since": from, "next": b.session.state.log.events.size()})
	data.merge(extra)
	return Results.success("\n".join(summary), data)

static func merge_moves(lines: Array) -> Array:
	var result: Array = []
	var regex := RegEx.create_from_string("^(.+)移動至（\\d+，\\d+）(〔[^〕]*〕)?$")
	for line: Dictionary in lines:
		var found: RegExMatch = regex.search(line.text)
		var who: String = found.get_string(1) + found.get_string(2) if found != null else ""
		if found != null and not result.is_empty() and result[-1].get("who") == who and result[-1].round == line.round:
			result[-1]["text"] = line.text
			result[-1]["steps"] += 1
		else:
			var entry: Dictionary = line.duplicate()
			if found != null: entry.merge({"who": who, "steps": 1})
			result.append(entry)
	for entry: Dictionary in result:
		if entry.get("steps", 0) > 1: entry["text"] += "（%s 步）" % entry.steps
		entry.erase("steps")
		entry.erase("who")
	return result
