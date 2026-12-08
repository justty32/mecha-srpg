extends RefCounted
const Drive = preload("res://game/tools/fuzz_drive.gd")
const Checks = preload("res://game/tools/fuzz_invariants.gd")
const Files = preload("res://game/platform/content_files.gd")
const Json = preload("res://game/core/js_json.gd")
const NumberText = preload("res://game/core/number_text.gd")

static func parse(args: Array) -> Dictionary:
	var options := {"runs": 200, "seed": 1, "mode": "mix", "verbose": false, "jobs": 2, "maxMs": null, "json": ""}
	var i := 0
	while i < args.size():
		var name: String = args[i]
		if name == "--verbose": options["verbose"] = true; i += 1; continue
		if name not in ["--runs", "--seed", "--mode", "--jobs", "--max-ms", "--json", "--seeds"] or i + 1 >= args.size(): return {"ok": false, "error": "未知參數或缺少值：" + name}
		var raw: String = args[i + 1]
		if name in ["--seeds", "--json"] and raw.is_empty(): return {"ok": false, "error": name + " 缺少值"}
		if name == "--mode":
			if raw not in ["mix", "ai", "random", "scenario"]: return {"ok": false, "error": "未知模式 " + raw}
			options["mode"] = raw
		elif name == "--json": options["json"] = raw
		elif name == "--seeds":
			var seeds: Array = []
			for value: String in raw.split(","):
				var number: float = NumberText.number(value)
				if not NumberText.is_safe_integer(number) or number < 0 or number in seeds: return {"ok": false, "error": "--seeds 必須是非重複非負安全整數"}
				seeds.append(number)
			options["seeds"] = seeds
		else:
			var number: float = NumberText.number(raw)
			if not NumberText.is_safe_integer(number) or number < 0: return {"ok": false, "error": "必須為非負安全整數：" + raw}
			var key: String = {"--runs":"runs","--seed":"seed","--jobs":"jobs","--max-ms":"maxMs"}[name]
			options[key] = number
		i += 2
	if options.jobs < 1: return {"ok": false, "error": "--jobs 必須至少為 1"}
	if not NumberText.is_safe_integer(options.seed + maxi(0, int(options.runs) - 1)): return {"ok": false, "error": "seed 範圍溢出"}
	if options.has("seeds") and options.seeds.size() != options.runs: return {"ok": false, "error": "--seeds 件數必須等於 --runs"}
	return {"ok": true, "value": options}

static func run(args: Array, output: Callable) -> Dictionary:
	var parsed := parse(args)
	if not parsed.ok: return parsed
	var options: Dictionary = parsed.value
	var started := Time.get_ticks_msec()
	var counts := {"ai":0,"random":0,"scenario":0}
	var config := {"runs": options.runs, "seed": options.seed, "seeds": options.get("seeds"), "mode": options.mode, "jobs": options.jobs, "maxMs": options.maxMs, "parentPid": OS.get_process_id(), "engine": OS.get_executable_path(), "project": ProjectSettings.globalize_path("res://")}
	var directory: String = ProjectSettings.globalize_path("res://.godot-tools/fuzz")
	var made: int = DirAccess.make_dir_recursive_absolute(directory)
	if made != OK: return {"ok": false, "error": "fuzz IPC directory: " + error_string(made)}
	var request_path: String = directory.path_join("request-%s-%s.json" % [OS.get_process_id(), Time.get_ticks_usec()])
	var request := FileAccess.open(request_path, FileAccess.WRITE)
	if request == null: return {"ok": false, "error": "fuzz IPC request: " + error_string(FileAccess.get_open_error())}
	request.store_string(JSON.stringify(config))
	request.close()
	var captured: Array = []
	var actual: int = OS.execute("python", ["-IB", ProjectSettings.globalize_path("res://scripts/godot/fuzz_runtime.py"), request_path], captured, true)
	var work: Dictionary = {}
	for chunk: String in captured:
		for line: String in chunk.split("\n"):
			if line.begins_with("FUZZ_RESULT "):
				var decoded: Variant = JSON.parse_string(line.substr(12))
				if decoded is Dictionary: work = decoded
	if work.is_empty(): return {"ok": false, "error": "fuzz supervisor missing result; exit=%s output=%s" % [actual, captured]}
	if actual != 0 and work.get("ok") == true: return {"ok": false, "error": "fuzz supervisor exit=%s" % actual}
	if not work.ok: return work
	var trials: Array = work.value.trials
	var mode_ms: Dictionary = work.value.modeMs
	trials.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.seed < b.seed)
	var scenarios: Dictionary = {}
	var runs: Dictionary = {}
	for name: String in Checks.NAMES + ["gen-error", "setup-rejected", "legal-rejected", "no-termination", "ai-rejected"]: runs[name] = 0
	var findings: Array = []
	var groups: Dictionary = {}
	var coverage: Dictionary = {}
	var hard := 0
	for trial: Dictionary in trials:
		counts[trial.mode] += 1
		if trial.issues.any(func(issue: Dictionary) -> bool: return not issue.warning): hard += 1
		for type: String in trial.get("events", {}):
			if trial.events[type] > 0: coverage[type] = coverage.get(type, 0) + 1
		if trial.scenario != null: scenarios[trial.scenario] = scenarios.get(trial.scenario, 0) + 1
		var hit: Array = []
		for issue: Dictionary in trial.issues:
			if issue.invariant not in hit: runs[issue.invariant] = runs.get(issue.invariant, 0) + 1; hit.append(issue.invariant)
			findings.append(issue)
			var key := Drive.group_key(issue.invariant, issue.message)
			if groups.has(key): groups[key]["runs"] += 1
			else: groups[key] = {"invariant": issue.invariant, "message": key.substr(issue.invariant.length() + 1), "runs": 1, "example": issue}
	var summary := {"requested": options.runs, "completed": trials.size(), "counts": counts, "elapsedMs": Time.get_ticks_msec() - started, "maxMs": options.maxMs, "jobs": work.value.jobs, "modeMs": mode_ms, "hardRuns": hard, "invariantRuns": runs, "coverage": coverage, "scenarios": scenarios, "contentCounts": work.value.contentCounts, "groups": groups.values(), "findings": findings, "trials": trials.map(func(t: Dictionary) -> Dictionary: return {"seed":t.seed,"mode":t.mode,"steps":t.steps,"midSaveStep":t.midSaveStep})}
	summary["runtime"] = {"timedOut": work.value.timedOut, "processes": work.value.processes, "supervisorPid": work.value.supervisorPid}
	var encoded := Json.stringify(summary, 2)
	if not encoded.ok: return encoded
	for line: String in preload("res://game/tools/format_reports.gd").fuzz(summary, options.verbose): output.call(line)
	if not options.json.is_empty():
		var path: Dictionary = preload("res://game/tools/paths.gd").local_path(options.json)
		if not path.ok: return path
		var file := FileAccess.open(path.value, FileAccess.WRITE)
		if file == null: return {"ok": false, "error": error_string(FileAccess.get_open_error())}
		file.store_string(encoded.value + "\n")
		file.close()
	return {"ok": true, "value": summary}
