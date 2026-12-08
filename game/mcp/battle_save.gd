extends RefCounted
const Results = preload("res://game/mcp/result.gd")
const Save = preload("res://game/sim/save.gd")
const Run = preload("res://game/sim/run.gd")
const Files = preload("res://game/platform/content_files.gd")
const Json = preload("res://game/core/js_json.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Schema = preload("res://game/mcp/schema.gd")

static func call_tool(env: Variant, hub: Variant, name: String, args: Dictionary) -> Dictionary:
	if name == "battle_save": return save_battle(env, hub, args)
	if args.has("save") == args.has("path"): return Results.failure("save 與 path 必須擇一。")
	var source: String
	if args.has("path"):
		var path: Dictionary = env.local_path(args.path)
		if not path.ok: return Results.failure(path.error)
		var file := FileAccess.open(path.value, FileAccess.READ)
		if file == null: return Results.failure(error_string(FileAccess.get_open_error()))
		source = file.get_as_text()
		file.close()
	else: source = args.save
	var parsed := Files.parse_json(source)
	if not parsed.ok: return Results.failure("存檔不是合法 JSON；請傳入 battle_save 產生的完整 save 字串。")
	var wrapper: Variant = parsed.value
	if not wrapper is Dictionary or wrapper.get("format") != "mecha-srpg-mcp-battle/1" or not wrapper.get("playerSlot") is String or not wrapper.get("spectate") is bool or not wrapper.get("autoAdvance") is bool or not wrapper.get("hash") is String or not wrapper.has("rounds"):
		return Results.failure("存檔包裝格式不合。")
	if wrapper.rounds != null and not Schema.validate({"type": "integer", "minimum": 1}, wrapper.rounds).is_empty(): return Results.failure("存檔包裝格式不合。")
	var encoded := Json.stringify(wrapper.get("save"))
	if not encoded.ok: return Results.failure(encoded.error)
	var save := Save.parse_save(encoded.value)
	if not save.ok: return Results.failure(save.error)
	if not save.value.has("scenario") or not save.value.has("setup"): return Results.failure("存檔缺少 scenario／setup。")
	var loaded: Dictionary = env.battle_db()
	if not loaded.ok: return Results.failure(loaded.error)
	var current := Save.create_save(loaded.value, {"scenario": save.value.scenario, "seed": save.value.seed, "commands": []})
	if not current.ok: return Results.failure(current.error)
	var expected := Canonical.canonical_json(current.value.contentPacks)
	var actual := Canonical.canonical_json(save.value.contentPacks)
	if not expected.ok or not actual.ok or expected.value != actual.value: return Results.failure("內容包版本／hash 不符。")
	var setup := Run.scenario_to_setup(loaded.value, save.value.scenario, save.value.seed, {"rounds": wrapper.rounds} if wrapper.rounds != null else {})
	if not setup.ok: return Results.failure(setup.error)
	setup.value["setup"] = save.value.setup
	if not setup.value.setup.get("factions", {}).has(wrapper.playerSlot): return Results.failure("存檔 playerSlot 不存在。")
	var created: Dictionary = hub.build(setup.value, save.value.seed, wrapper.playerSlot, wrapper.spectate, wrapper.autoAdvance)
	if not created.ok: return Results.failure(created.error)
	var b: Dictionary = created.value
	var definitions := Files.read_json("res://game/mcp/definitions.json")
	if not definitions.ok: b.view.close(); return Results.failure(definitions.error)
	var action_schema: Dictionary = {}
	for definition: Dictionary in definitions.value:
		if definition.name == "battle_act": action_schema = definition.inputSchema.properties.action; break
	if action_schema.is_empty(): b.view.close(); return Results.failure("缺少battle_act action schema")
	for index: int in save.value.commands.size():
		var cmd: Dictionary = save.value.commands[index]
		var errors := Schema.validate(action_schema, cmd)
		if not errors.is_empty():
			b.view.close()
			return Results.failure("存檔指令 %s：%s" % [index, "；".join(errors)])
		var reply: Variant
		if b.session.is_human_turn():
			reply = b.view.track(func() -> Dictionary: return b.session.submit(cmd))
			if not reply.ok:
				b.view.close()
				return Results.failure("存檔指令 %s：拒絕 %s" % [index, reply])
		else:
			reply = b.view.track(b.session.step_ai)
			if reply == null: reply = b.view.track(b.session.step_ai)
			if reply == null or reply.has("error"):
				b.view.close()
				return Results.failure("存檔 AI 指令 %s 不一致。" % index)
			var left := Canonical.canonical_json(reply.cmd)
			var right := Canonical.canonical_json(cmd)
			if not left.ok or not right.ok or left.value != right.value:
				b.view.close()
				return Results.failure("存檔 AI 指令 %s 不一致。" % index)
	var hash: Dictionary = b.session.hash()
	if not hash.ok or hash.value != wrapper.hash:
		b.view.close()
		return Results.failure("存檔 hash 與重播結果不一致。")
	return hub.register(b)

static func save_battle(env: Variant, hub: Variant, args: Dictionary) -> Dictionary:
	var found: Dictionary = hub.get_battle(args.id)
	if not found.ok: return Results.failure(found.error)
	var b: Dictionary = found.value
	if b.get("campaign", false): return Results.failure("戰役出戰的戰鬥請用 campaign_save 存整個戰役")
	var loaded: Dictionary = env.battle_db()
	if not loaded.ok: return Results.failure(loaded.error)
	var save := Save.create_save(loaded.value, {"scenario": b.sim.scenario, "seed": b.seed, "commands": b.session.commands.duplicate(true), "setup": b.sim.setup})
	if not save.ok: return Results.failure(save.error)
	var text := Save.serialize_save(save.value)
	if not text.ok: return Results.failure(text.error)
	var raw := Files.parse_json(text.value)
	if not raw.ok: return Results.failure(raw.error)
	var hashed: Dictionary = b.session.hash()
	if not hashed.ok: return Results.failure(hashed.error)
	var wrapper := Json.stringify({"format": "mecha-srpg-mcp-battle/1", "playerSlot": b.playerSlot, "spectate": b.spectate, "autoAdvance": b.autoAdvance, "rounds": b.sim.setup.get("maxRounds"), "hash": hashed.value, "save": raw.value})
	if not wrapper.ok: return Results.failure(wrapper.error)
	var data := {"id": args.id, "hash": hashed.value}
	if args.has("path"):
		var path: Dictionary = env.local_path(args.path)
		if not path.ok: return Results.failure(path.error)
		var file := FileAccess.open(path.value, FileAccess.WRITE)
		if file == null: return Results.failure(error_string(FileAccess.get_open_error()))
		file.store_string(wrapper.value)
		file.close()
		data["path"] = path.value
	else: data["save"] = wrapper.value
	return Results.success("已保存 %s" % args.id, data)
