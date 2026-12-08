extends RefCounted
const Results = preload("res://game/mcp/result.gd")
const Start = preload("res://game/ops/content/start.gd")
const Commands = preload("res://game/ops/time/commands.gd")
const Text = preload("res://game/ops/text/index.gd")
const Save = preload("res://game/ops/sim/save.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const View = preload("res://game/mcp/campaign_view.gd")
const Support = preload("res://game/mcp/campaign_support.gd")
const Sortie = preload("res://game/mcp/campaign_sortie.gd")
const Json = preload("res://game/core/js_json.gd")
const Details = preload("res://game/mcp/campaign_details.gd")
var env: Variant
var hub: Variant
var sessions: Dictionary = {}
var serial: int = 0

func _init(environment: Variant, shared: Variant) -> void:
	env = environment
	hub = shared

func add(state: Dictionary, start: String, seed: Variant, commands: Array = []) -> Dictionary:
	serial += 1
	var session := {"id": "c%d" % serial, "state": state, "start": start, "seed": seed, "commands": commands, "viewed": 0}
	sessions[session.id] = session
	return view(session)

func close_session(id: String) -> void:
	if not sessions.has(id): return
	var s: Dictionary = sessions[id]
	# 共用battle id已交給外部；campaign_close沿來源保留它，server.close再統一回收。
	var loaded: Dictionary = env.world()
	if loaded.ok: Actors.forget_state_cache(s.state, loaded.value.world)
	sessions.erase(id)

func close_all() -> void:
	for id: String in sessions.keys(): close_session(id)

func view(s: Dictionary, limit: int = 20, map: bool = false) -> Dictionary:
	var loaded: Dictionary = env.world()
	if not loaded.ok: return Results.failure(loaded.error)
	var output := View.build(loaded.value, s.id, s.state, s.state.log.slice(s.viewed), limit, map)
	if not output.ok: return Results.failure(output.error)
	s["viewed"] = s.state.log.size()
	if s.has("pending"): output.value.data["sortieBattle"] = s.pending.battle
	return Results.success(output.value.summary, output.value.data)

func execute(s: Dictionary, cmd: Dictionary, advance: bool = false, runner: Variant = null) -> Dictionary:
	var loaded: Dictionary = env.world()
	if not loaded.ok: return Results.failure(loaded.error)
	var world: Variant = loaded.value.world
	var before: Dictionary = s.state
	var info: Variant = Details.command_info(loaded.value, before, cmd)
	if info is Dictionary and info.get("ok") == false: return Results.failure(info.error)
	var record: Dictionary = cmd.duplicate(true)
	var battle: Callable = Support.recording_battle(record, runner)
	var output := Commands.apply_command(before, loaded.value.db, world, cmd, {"battle": battle, "releaseTransientCache": true})
	s["state"] = output.state
	s.commands.append(record)
	if not is_same(before, output.state): Actors.forget_state_cache(before, world)
	if not output.result.ok:
		var screen := Text.render(s.state, [], world, loaded.value.db)
		var prompt: Variant = View.prompt(screen.value) if screen.ok else null
		var data := {"error": output.result.error}
		if prompt != null: data["prompt"] = prompt
		return Results.failure(str(output.result.error) + ("\n" + prompt.summary if prompt != null else ""), data)
	var rendered := View.build(loaded.value, s.id, s.state, output.events, 20, cmd.v == "map")
	if not rendered.ok: return Results.failure(rendered.error)
	var data := {"id": s.id, "eventLog": rendered.value.data.log, "logOmitted": rendered.value.data.logOmitted, "view": rendered.value.data}
	if advance: data.merge({"requestedDays": cmd.days, "advancedDays": s.state.clock.day - before.clock.day, "stoppedForChoice": not s.state.pendingChoices.is_empty() or s.state.get("pendingEncounter") != null})
	if cmd.v in ["look", "board", "help", "talk"]:
		var screen := Text.render(s.state, output.events, world, loaded.value.db)
		if not screen.ok: return Results.failure(screen.error)
		data.merge({"screen": screen.value, "events": output.events, "commandInfo": info})
	if record.has("battle") and record.battle.has("result"):
		data["battle"] = Support.battle_summary(record)
		data["report"] = Details.report(loaded.value, before, s.state, record.battle.sortie, record.battle.result)
	return Results.success(rendered.value.summary + ("\n" + data.commandInfo if data.has("commandInfo") else "") + ("\n" + "\n".join(data.report.lines) if data.has("report") else ""), data)

func call_tool(name: String, args: Dictionary) -> Dictionary:
	var loaded: Dictionary = env.world()
	if not loaded.ok: return Results.failure(loaded.error)
	var db: Variant = loaded.value.db
	var world: Variant = loaded.value.world
	if name == "campaign_new":
		var start: String = args.get("start", "default")
		if start.strip_edges().is_empty(): return Results.failure("start 必須是開局名稱。")
		if not start.contains("/"): start = "start/" + start
		var created := Start.begin_campaign(db, world, start, args.seed)
		return add(created.value, start, args.seed) if created.ok else Results.failure(created.error)
	if name == "campaign_load": return load_campaign(args, loaded.value)
	if name == "campaign_auto":
		var start: String = args.get("start", "default")
		if not start.contains("/"): start = "start/" + start
		var options := {"db": db, "world": world, "seed": args.seed, "months": args.months, "start": start, "policy": args.policy, "stateCacheOwnership": "runner"}
		if args.get("battles", true): options["battle"] = preload("res://game/ops/sim/battle.gd").default_battle_runner
		var ran: Dictionary = preload("res://game/ops/sim/campaign.gd").run_campaign(options)
		if not ran.ok: return Results.failure(ran.error)
		var final: Dictionary = preload("res://game/ops/time/tick.gd").daily_summary(ran.value.state, {})
		var hashed := Save.campaign_hash(ran.value.state)
		Actors.forget_state_cache(ran.value.state, world)
		if not hashed.ok: return Results.failure(hashed.error)
		var header := "自動完成 %s 蝕月（%s）：現金 %.2f、債務 %.2f、人數 %s；%s 條指令；hash=%s。" % [args.months, args.policy, final.cash, final.debt, final.persons, ran.value.commands.size(), hashed.value]
		return Results.success(header, {"summary": ran.value.summary, "final": final, "commandCount": ran.value.commands.size(), "hash": hashed.value})
	if not sessions.has(args.id): return Results.failure("找不到戰役 %s；請先 campaign_new 或 campaign_load。" % args.id)
	var s: Dictionary = sessions[args.id]
	if name.begins_with("campaign_sortie_"): return Sortie.call_tool(self, loaded.value, name, args, s)
	match name:
		"campaign_view": return view(s, args.get("log", 20), args.get("map", false))
		"campaign_actions": return Support.actions(self, loaded.value, s, args)
		"campaign_close":
			close_session(s.id)
			return Results.success("戰役 %s 已關閉。" % s.id, {"id": s.id, "closed": true})
		"campaign_save": return save_campaign(s, args)
		"campaign_act", "campaign_advance":
			if s.has("pending"): return Results.failure("出戰進行中：先 campaign_sortie_finish 或 campaign_sortie_cancel")
			if name == "campaign_advance": return execute(s, {"v": "wait", "days": args.days}, true)
			if args.has("command") == args.has("text"): return Results.failure("command 與 text 必須二擇一。")
			var cmd: Dictionary = args.get("command", {})
			if args.has("text"):
				cmd = Text.parse(args.text, s.state, world)
				if cmd.has("error"):
					var candidates: Array = []
					for id: String in cmd.get("candidates", []) + Support.available_ids(loaded.value, s.state, args.text):
						if id not in candidates: candidates.append(id)
					candidates = candidates.slice(0, 10)
					return Results.failure(cmd.error + "\n可用的 id：" + ("、".join(candidates) if not candidates.is_empty() else "目前沒有符合此類指令的項目"), {"error": cmd.error, "candidates": candidates})
			if cmd.has("battle") or not Text.VERBS.any(func(v: Dictionary) -> bool: return v.v == cmd.get("v")): return Results.failure("command 需要合法的 v 與指令參數；battle 紀錄由工具產生。")
			return execute(s, cmd)
	return Results.failure("未知工具：" + name)

func save_campaign(s: Dictionary, args: Dictionary) -> Dictionary:
	var blob := Save.create_campaign_blob(s.start, s.seed, s.commands, s.state)
	if not blob.ok: return Results.failure(blob.error)
	var encoded := Save.serialize_campaign(blob.value)
	if not encoded.ok: return Results.failure(encoded.error)
	var data := {"id": s.id, "blob": blob.value, "bytes": encoded.value.to_utf8_buffer().size()}
	if args.has("path"):
		var path: Dictionary = env.local_path(args.path)
		if not path.ok: return Results.failure(path.error)
		var file := FileAccess.open(path.value, FileAccess.WRITE)
		if file == null: return Results.failure(error_string(FileAccess.get_open_error()))
		file.store_string(encoded.value)
		file.close()
		data["path"] = path.value
	elif data.bytes > 200 * 1024: data["warning"] = "警告：blob 超過 200 KB，建議使用 path。"
	return Results.success("戰役 %s 已存檔；共 %s 條指令。" % [s.id, s.commands.size()], data)

func load_campaign(args: Dictionary, context: Dictionary) -> Dictionary:
	if args.has("blob") == args.has("path"): return Results.failure("blob 與 path 必須二擇一。")
	var source: String
	if args.has("path"):
		var path: Dictionary = env.local_path(args.path)
		if not path.ok: return Results.failure(path.error)
		var file := FileAccess.open(path.value, FileAccess.READ)
		if file == null: return Results.failure(error_string(FileAccess.get_open_error()))
		source = file.get_as_text()
		file.close()
	elif args.blob is String: source = args.blob
	else:
		var encoded := Json.stringify(args.blob)
		if not encoded.ok: return Results.failure(encoded.error)
		source = encoded.value
	var blob := Save.parse_campaign(source)
	if not blob.ok: return Results.failure(blob.error)
	var restored := Save.load_campaign(context.db, context.world, blob.value, null, {"stateCacheOwnership": "runner"})
	return add(restored.value, blob.value.start, blob.value.seed, blob.value.commands) if restored.ok else Results.failure(restored.error)
