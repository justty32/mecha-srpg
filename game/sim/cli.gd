extends RefCounted

const ContentFiles = preload("res://game/platform/content_files.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Result = preload("res://game/core/result.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Save = preload("res://game/sim/save.gd")
const NumberText = preload("res://game/core/number_text.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Canonical = preload("res://game/core/canonical_json.gd")

const OPTIONS := ["--scenario", "--seed", "--rounds", "--out", "--save", "--load", "--packs"]


static func main(argv: Array, out: Callable = Callable()) -> int:
	var write_line := out if out.is_valid() else func(line: String) -> void: print(line)
	var reply := execute(argv, write_line)
	if Result.is_ok(reply):
		return 0
	write_line.call("錯誤: " + reply.error)
	return 1


static func execute(argv: Array, out: Callable) -> Dictionary:
	var parsed := _options(argv)
	if not Result.is_ok(parsed):
		return parsed
	var options: Dictionary = parsed.value
	var loaded := ContentFiles.load_content_dirs(Array(options.get("--packs", "content/base").split(",")))
	if not loaded.errors.is_empty():
		var errors := JsJson.stringify(loaded.errors)
		return Result.failure("內容載入失敗：" + errors.value) if Result.is_ok(errors) else errors
	var db: Variant = loaded.db
	var game := _load_or_run(db, options, out)
	if not Result.is_ok(game):
		return game
	var state: Dictionary = game.value.state
	var ctx: Dictionary = {"db": db, "s": state}
	var result: Variant = Rules.battle_result(ctx)
	if Run.failed(result):
		return result
	var winner: String = "未決" if result == null else ("平手" if result.winner == null else result.winner)
	out.call("勝負: %s (%s)" % [winner, game.value.stopped if result == null else result.reason])
	out.call("輪數: %d" % state.round)
	var slots: Array = state.factions.keys()
	slots.sort()
	for slot in slots:
		var active_count := 0
		for unit in state.units.values():
			if unit.owner != slot:
				continue
			var active: Variant = Rules.is_active(ctx, unit.id)
			if Run.failed(active):
				return active
			if active:
				active_count += 1
		out.call("存活 %s: %d" % [slot, active_count])
	var counts := event_counts(state.log.events)
	var keys: Array = counts.keys()
	keys.sort_custom(Canonical._utf16_less)
	var ordered: Dictionary = {}
	for key in keys:
		ordered[key] = counts[key]
	var events := JsJson.stringify(ordered)
	if not Result.is_ok(events):
		return events
	out.call("事件: " + events.value)
	var hashed := EventLog.hash_log(state.log)
	if not Result.is_ok(hashed):
		return hashed
	out.call("hash: " + hashed.value)
	if options.has("--out"):
		var encoded := JsJson.stringify(state.log, 2)
		if not Result.is_ok(encoded):
			return encoded
		var written := write_file(options["--out"], encoded.value)
		if not Result.is_ok(written):
			return written
	if options.has("--save"):
		var serialized := Save.serialize_save(game.value.save)
		if not Result.is_ok(serialized):
			return serialized
		return write_file(options["--save"], serialized.value)
	return Result.success(null)


static func _load_or_run(db: Variant, options: Dictionary, out: Callable) -> Dictionary:
	if options.has("--load"):
		if options.has("--scenario") or options.has("--seed") or options.has("--rounds"):
			return Result.failure("--load 不接受 scenario／seed／rounds 覆蓋")
		var file := FileAccess.open(options["--load"], FileAccess.READ)
		if file == null:
			return Result.failure(error_string(FileAccess.get_open_error()))
		var source := file.get_as_text()
		file.close()
		var save := Save.parse_save(source)
		if not Result.is_ok(save):
			return save
		var loaded := Save.load_save(db, save.value, {"verifySnapshot": true})
		if not Result.is_ok(loaded):
			return loaded
		for warning in loaded.value.warnings:
			out.call("warning: " + warning)
		return Result.success({"state": loaded.value.state, "save": save.value, "stopped": "replay"})
	var scenario: Variant = options.get("--scenario")
	if scenario == null:
		return Result.failure("需要 --scenario 或 --load")
	var definition: Dictionary = db.require_def("scenario", scenario)
	if not Result.is_ok(definition):
		return definition
	var seed: Variant = options.get("--seed", definition.value.get("seed", 1))
	var sim := Run.scenario_to_setup(db, definition.value, seed, {"rounds": options.get("--rounds")})
	if not Result.is_ok(sim):
		return sim
	var run := Run.run_battle({"db": db, "sim": sim.value, "seed": seed})
	if not Result.is_ok(run):
		return run
	var save := Save.create_save(db, {"scenario": sim.value.scenario, "seed": seed,
		"commands": run.value.commands, "setup": sim.value.setup})
	if not Result.is_ok(save):
		return save
	return Result.success({"state": run.value.state, "save": save.value, "stopped": run.value.stopped})


static func _options(argv: Array) -> Dictionary:
	var parsed: Dictionary = {}
	var index := 0
	while index < argv.size():
		var key: String = argv[index]
		index += 1
		if key == "--ai-vs-ai":
			continue
		if key not in OPTIONS:
			return Result.failure("未知選項：" + key)
		var value: String = argv[index] if index < argv.size() else ""
		index += 1
		if value.is_empty() or value.begins_with("--") or parsed.has(key):
			return Result.failure("選項缺值或重複：" + key)
		if key in ["--seed", "--rounds"]:
			if RegEx.create_from_string(r"\A[0-9]+\z").search(value) == null:
				return Result.failure("非法數字：" + key)
			var number := NumberText.decimal(value)
			if not NumberText.is_safe_integer(number) or (key == "--rounds" and number < 1):
				return Result.failure("非法數字：" + key)
			parsed[key] = int(number)
		else:
			parsed[key] = value
	return Result.success(parsed)


static func write_file(path: String, contents: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return Result.failure(error_string(FileAccess.get_open_error()))
	var written := file.store_string(contents)
	file.close()
	return Result.success(null) if written else Result.failure("寫入失敗：" + path)


static func event_counts(events: Array) -> Dictionary:
	var counts: Dictionary = {}
	for event in events:
		counts[event.type] = counts.get(event.type, 0) + 1
	return counts


# Number(text) 用在量測與探針。戰鬥 CLI 只接受明列的十進位整數字面。
static func number_argument(source: String) -> float:
	return NumberText.number(source)
