extends RefCounted
const Results = preload("res://game/mcp/result.gd")
const Run = preload("res://game/sim/run.gd")
const Queries = preload("res://game/mcp/battle_queries.gd")
const Saves = preload("res://game/mcp/battle_save.gd")
const Text = preload("res://game/ui/battle/text.gd")
var env: Variant
var hub: Variant

func _init(environment: Variant, shared_hub: Variant) -> void:
	env = environment
	hub = shared_hub

func call_tool(name: String, args: Dictionary) -> Dictionary:
	if name == "battle_list_scenarios": return list_scenarios()
	if name in ["battle_save", "battle_load"]: return Saves.call_tool(env, hub, name, args)
	if name in ["battle_new", "battle_auto"]: return create(args, name == "battle_auto")
	var found: Dictionary = hub.get_battle(args.id)
	if not found.ok: return Results.failure(found.error)
	var b: Dictionary = found.value
	var s: Variant = b.session
	match name:
		"battle_observe": return hub.observation(args.id, b, args.get("detail", "brief"), args.get("map", false), args.get("window", {}))
		"battle_legal_actions":
			if args.get("unit") != "all": return Queries.legal(b, args.get("unit", s.current_actor()), args.get("maxMoves", 2147483647), args.get("maxTargets", 2147483647))
			var ids: Array = []
			if not b.spectate and s.outcome() == null:
				for id: String in s.state.order + s.state.rt.get("waited", []):
					if id in ids: continue
					var u: Dictionary = s.state.units.get(id, {})
					if u.get("owner") == b.playerSlot and s.rules_query.is_active(s.state, id) and u.controlMode not in ["none", "disabled"] and (id not in s.state.rt.acted or id == s.current_actor() or id in s.state.rt.waited): ids.append(id)
			var units: Array = []
			var lines: Array = []
			for id: String in ids:
				var reply := Queries.legal(b, id, args.get("maxMoves", 64), args.get("maxTargets", 32))
				if reply.get("isError", false): return reply
				units.append(reply.structuredContent)
				lines.append(reply.content[0].text)
			var data := {"id": args.id, "maxMoves": args.get("maxMoves", 64), "maxTargets": args.get("maxTargets", 32), "units": units}
			data.merge(b.view.status())
			return Results.success("\n".join(lines) if not lines.is_empty() else "本輪沒有待行動的玩家單位。", data)
		"battle_act":
			var from: int = s.state.log.events.size()
			var submitted := submit(b, args.action)
			if not submitted.ok: return Results.failure(submitted.error)
			var ai: Dictionary = hub.advance(b, "human", 9007199254740991) if b.autoAdvance else {"ok": true, "value": 0}
			if not ai.ok: return Results.failure(ai.error)
			return hub.activity(args.id, b, from, {"command": submitted.value, "aiCommands": ai.value})
		"battle_act_many": return batch(args, b)
		"battle_step_ai":
			var from: int = s.state.log.events.size()
			var advanced: Dictionary = hub.advance(b, args.get("until", "human"), args.get("max", 2000))
			return hub.activity(args.id, b, from, {"commands": advanced.value}) if advanced.ok else Results.failure(advanced.error)
		"battle_events":
			var since: int = args.get("since", 0)
			var available: Array = b.view.events.filter(func(event: Dictionary) -> bool: return event.seq >= since)
			var events: Array = available.slice(0, args.get("limit", 100))
			var next: int = maxi(since, events[-1].seq + 1 if available.size() > events.size() else s.state.log.events.size())
			return Results.success("\n".join(events.map(func(event: Dictionary) -> String: return "[%s] 第%s輪 %s" % [event.seq, event.round, event.text])) if not events.is_empty() else "沒有新事件。", {"events": events, "next": next})
		"battle_close":
			hub.close(args.id)
			return Results.success("已關閉 %s" % args.id, {"id": args.id, "closed": true})
	return Results.failure("未知工具：" + name)

func list_scenarios() -> Dictionary:
	var loaded: Dictionary = env.battle_db()
	if not loaded.ok: return Results.failure(loaded.error)
	var db: Variant = loaded.value
	var scenarios: Array = []
	for sc: Dictionary in db.all("scenario"):
		var map: Variant = db.get_def("map", sc.map)
		var slots: Array = []
		for slot: String in sc.slots: slots.append({"slot": slot, "faction": sc.slots[slot].faction, "units": sc.slots[slot].units.size()})
		var row := {"id": sc.id, "map": {"width": map.width, "height": map.height}, "slots": slots, "rounds": sc.get("rounds"), "objectives": sc.objectives.map(func(o: Dictionary) -> Variant: return o.kind)}
		for key: String in ["name", "brief"]:
			if sc.has(key): row[key] = sc[key]
		scenarios.append(row)
	return Results.success("\n".join(scenarios.map(func(sc: Dictionary) -> String: return sc.id + (" " + sc.name if sc.has("name") else "") + ("：" + sc.brief if sc.has("brief") else "") + " %s×%s " % [sc.map.width,sc.map.height] + " ".join(sc.slots.map(func(slot: Dictionary) -> String: return "%s:%s台" % [slot.slot,slot.units])))), {"scenarios": scenarios})

func create(args: Dictionary, automatic: bool) -> Dictionary:
	var loaded: Dictionary = env.battle_db()
	if not loaded.ok: return Results.failure(loaded.error)
	var db: Variant = loaded.value
	var definition: Variant = db.get_def("scenario", args.scenario)
	if definition == null: return Results.failure("找不到情境 %s；請呼叫 battle_list_scenarios。" % args.scenario)
	var seed: Variant = args.get("seed", definition.get("seed", 1))
	var opts: Dictionary = {"rounds": args.rounds} if args.has("rounds") else {}
	var setup := Run.scenario_to_setup(db, definition, seed, opts)
	if not setup.ok: return Results.failure(setup.error)
	if automatic:
		var run := Run.run_battle({"db": db, "sim": setup.value, "seed": seed})
		if not run.ok: return Results.failure(run.error)
		var state: Dictionary = run.value.state
		var alive: Dictionary = {}
		var slots: Array = state.factions.keys()
		slots.sort()
		for slot: String in slots: alive[slot] = state.units.values().filter(func(u: Dictionary) -> bool: return u.owner == slot and state.rt.unitStatus[u.id] == "active").size()
		var counts: Dictionary = {}
		for event: Dictionary in state.log.events: counts[event.type] = counts.get(event.type, 0) + 1
		var outcome: Variant = state.rt.get("outcome")
		return Results.success("勝負：%s；hash %s" % [outcome, run.value.hash], {"outcome": outcome, "winner": outcome.winner if outcome != null else null, "reason": outcome.reason if outcome != null else null, "rounds": state.round, "stopped": run.value.stopped, "alive": alive, "eventCounts": counts, "commands": run.value.commands.size(), "hash": run.value.hash})
	var slots: Array = setup.value.setup.get("factions", {}).keys()
	slots.sort()
	var player: String = args.get("playerSlot", "player" if "player" in slots else slots[0])
	if player not in slots: return Results.failure("不存在的 playerSlot：%s；可選 slot：%s" % [player, "、".join(slots)])
	var created: Dictionary = hub.build(setup.value, seed, player, args.get("spectate", false), args.get("autoAdvance", true))
	if not created.ok: return Results.failure(created.error)
	if created.value.autoAdvance:
		var advanced: Dictionary = hub.advance(created.value, "human", 9007199254740991)
		if not advanced.ok:
			created.value.view.close()
			return Results.failure(advanced.error)
	return hub.register(created.value)

func submit(b: Dictionary, raw: Dictionary) -> Dictionary:
	var s: Variant = b.session
	var outcome: Variant = s.outcome()
	if Queries.failed(outcome): return outcome
	if outcome != null: return {"ok": false, "error": "戰鬥已結束；可 battle_save 或 battle_close。"}
	var actor: Variant = raw.get("actor", s.current_actor())
	if Queries.failed(actor): return actor
	if actor == null or not s.state.units.has(actor): return {"ok": false, "error": "找不到行動單位；請呼叫 battle_legal_actions。"}
	var cmd: Dictionary = raw.duplicate(true)
	cmd["actor"] = actor
	if raw.kind == "move" and raw.has("to"):
		var path: Variant = s.rules_query.path_to(s.state, actor, raw.to)
		if path == null:
			var reason := "不可達：路徑、地形或移動狀態不允許"
			if not s.rules_query.in_bounds(s.state, raw.to): reason = "不可達：目標格超出地圖"
			elif s.rules_query.unit_at(s.state, raw.to) != null: reason = "目標格被佔"
			else:
				var copied: Dictionary = preload("res://game/core/clone_state.gd").clone_value(s.state)
				if not copied.ok: return copied
				var commander: Variant = s.rules_query.commander_of(copied.value, actor)
				if Queries.failed(commander): return commander
				var pool: Variant = copied.value.persons[commander].pools.get("ap") if commander != null else copied.value.units[actor].pools.get("ap")
				if pool == null: reason = "不可達：沒有移動資源"
				else:
					pool["cur"] = float(9007199254740991) / 4
					pool["max"] = float(9007199254740991) / 2
					var relaxed: Variant = s.rules_query.path_to(copied.value, actor, raw.to)
					if Queries.failed(relaxed): return relaxed
					if relaxed != null: reason = "ap 不足：目標格超過本回合可移動範圍"
			return {"ok": false, "error": reason + "；請呼叫 battle_legal_actions。"}
		if path is Dictionary: return path
		cmd.erase("to")
		cmd["path"] = path
	var reply: Dictionary = b.view.track(func() -> Dictionary: return s.submit(cmd))
	if not reply.ok: return {"ok": false, "error": Text.rejection(reply) + "；請呼叫 battle_legal_actions。"}
	return {"ok": true, "value": cmd}

func batch(args: Dictionary, b: Dictionary) -> Dictionary:
	var s: Variant = b.session
	var from: int = s.state.log.events.size()
	var results: Array = []
	var stopped := "complete"
	for index: int in args.actions.size():
		if s.outcome() != null: stopped = "battle-over"; break
		if not s.is_human_turn(): stopped = "not-player"; break
		var since: int = s.state.log.events.size()
		var reply := submit(b, args.actions[index])
		var result := {"index": index, "ok": reply.ok, "since": since, "next": s.state.log.events.size()}
		result["command" if reply.ok else "reason"] = reply.value if reply.ok else reply.error
		results.append(result)
		if not reply.ok and args.get("stopOnReject", true): stopped = "rejected"; break
	if stopped == "complete":
		if s.outcome() != null: stopped = "battle-over"
		elif not s.is_human_turn(): stopped = "not-player"
	var ai_since: int = s.state.log.events.size()
	var ai: Dictionary = hub.advance(b, "human", 9007199254740991) if b.autoAdvance else {"ok": true, "value": 0}
	if not ai.ok: return Results.failure(ai.error)
	var ai_lines: Array = hub.merge_moves(b.view.events.filter(func(event: Dictionary) -> bool: return event.seq >= ai_since))
	var extra := {"results": results, "stopped": stopped, "remaining": args.actions.size() - results.size(), "aiCommands": ai.value, "aiEvents": ai_lines.slice(0, 40), "aiEventsOmitted": maxi(0, ai_lines.size() - 40)}
	var observed: Variant = null
	if args.get("observe", false):
		observed = hub.observation(args.id, b)
		if observed.get("isError", false): return observed
		extra["observation"] = observed.structuredContent
	var output: Dictionary = hub.activity(args.id, b, from, extra)
	if not output.get("isError", false):
		output.content[0]["text"] = "\n".join(results.map(func(r: Dictionary) -> String: return "第 %s 步：%s" % [r.index + 1,"成功" if r.ok else r.reason])) + "\n" + output.content[0].text + ("\n" + observed.content[0].text if observed != null else "")
	return output
