extends SceneTree
const Files = preload("res://game/platform/content_files.gd")
const Json = preload("res://game/core/js_json.gd")
const Measure = preload("res://game/tools/content_measure.gd")
const NumberText = preload("res://game/core/number_text.gd")

func _initialize() -> void:
	var args := Array(OS.get_cmdline_user_args())
	if args.is_empty(): printerr("expected sweep or scenario-measure"); quit(1); return
	var mode: String = args.pop_front()
	if mode == "sim":
		quit(preload("res://game/sim/cli.gd").main(args, func(line: String) -> void: print(line)))
		return
	if mode in ["campaign", "health"]:
		var result: Dictionary = preload("res://game/ops/sim/cli.gd").main(args) if mode == "campaign" else preload("res://game/ops/sim/health.gd").main(args)
		if not result.ok: printerr(result.error)
		quit(int(result.value) if result.ok else 1)
		return
	if mode == "check-content":
		quit(preload("res://game/tools/content_check.gd").main(args))
		return
	if mode == "check-world":
		quit(preload("res://game/ops/content/check.gd").main(args))
		return
	if mode == "check-lore":
		quit(preload("res://game/tools/lore/check.gd").main(args))
		return
	if mode == "worldgen":
		quit(preload("res://game/ops/content/worldgen.gd").main(args))
		return
	if mode == "fuzz":
		var result: Dictionary = preload("res://game/tools/fuzz_cli.gd").run(args, func(line: String) -> void: print(line))
		if not result.ok: printerr(result.error)
		quit(1 if not result.ok or result.value.hardRuns > 0 else 0)
		return
	var content := "content/base"
	var seeds: Array = [1, 2, 3, 4, 5]
	var rounds: Variant = null
	var output: String = ""
	var rest: Array = []
	var i := 0
	while i < args.size():
		var option: String = args[i]
		if option in ["--content", "--seeds", "--rounds", "--json"]:
			if i + 1 >= args.size(): printerr(option + " requires value"); quit(1); return
			var value: String = args[i + 1]
			match option:
				"--content": content = value
				"--seeds": seeds = Array(value.split(",")).map(NumberText.number)
				"--rounds": rounds = NumberText.number(value)
				"--json": output = value
			i += 2
		else: rest.append(option); i += 1
	if mode == "stats":
		var result: Dictionary = preload("res://game/tools/content_stats.gd").generate(content)
		var encoded := Json.stringify(result, 1)
		if not encoded.ok: printerr(encoded.error); quit(1); return
		if not output.is_empty() and output != "-":
			var checked: Dictionary = preload("res://game/tools/paths.gd").local_path(output)
			if not checked.ok: printerr(checked.error); quit(1); return
			DirAccess.make_dir_recursive_absolute(checked.value.get_base_dir())
			var file := FileAccess.open(checked.value, FileAccess.WRITE)
			if file == null: printerr(error_string(FileAccess.get_open_error())); quit(1); return
			file.store_string(encoded.value)
			file.close()
		if output == "-": print(encoded.value)
		else:
			for line: String in preload("res://game/tools/format_reports.gd").stats(result): print(line)
			if not output.is_empty(): print("wrote ", output)
		quit(0)
		return
	if mode not in ["sweep", "scenario-measure"]: printerr("unknown tool " + mode); quit(1); return
	var loaded := Files.load_content_dirs([content])
	if not loaded.errors.is_empty(): printerr(JSON.stringify(loaded.errors)); quit(1); return
	var reply: Dictionary
	if mode == "sweep":
		var ids: Array = rest if not rest.is_empty() else loaded.db.all("scenario").map(func(s: Dictionary) -> String: return s.id)
		if rest.is_empty(): ids.sort()
		reply = Measure.sweep(loaded.db, ids, seeds)
	else:
		var id: String = rest[0] if not rest.is_empty() else "scenario/skirmish-whitegloves"
		if rest.size() > 1: seeds = rest.slice(1).map(NumberText.number)
		reply = Measure.scenario_measure(loaded.db, id, seeds, rounds)
	if not reply.ok: printerr(reply.error); quit(1); return
	for row: Dictionary in reply.value:
		var encoded := Json.stringify(row)
		if not encoded.ok: printerr(encoded.error); quit(1); return
		print(encoded.value)
	quit(0)
