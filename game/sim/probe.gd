extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const NumberText = preload("res://game/core/number_text.gd")
const Bands = preload("res://game/sim/probe_bands.gd")
const Plan = preload("res://game/sim/probe_plan.gd")
const Worker = preload("res://game/sim/probe_worker.gd")
const Cli = preload("res://game/sim/cli.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Codec = preload("res://game/sim/save_codec.gd")
const Run = preload("res://game/sim/run.gd")
const Rules = preload("res://game/rules/index.gd")
const Ai = preload("res://game/ai/index.gd")


static func snapshot_db(db: Variant) -> Array:
	return Worker.snapshot_db(db)


static func plan_probe(db: Variant, id: String, opts: Dictionary = {}, numeric_bands: Variant = null) -> Dictionary:
	return Plan.plan_probe(db, id, opts, numeric_bands)


static func run_probe_trial(db: Variant, pairing: Dictionary, seed: int) -> Dictionary:
	return Worker.run_probe_trial(db, pairing, seed)


static func probe(db: Variant, ids: Array, opts: Dictionary = {}) -> Dictionary:
	var n: Variant = opts.get("n", 20)
	var seed: Variant = opts.get("seed", 1)
	var jobs: Variant = opts.get("jobs", mini(8, OS.get_processor_count()))
	for spec in [[n, "n", 1], [seed, "seed", 0], [jobs, "jobs", 1],
			[opts.get("rounds", 1), "rounds", 1], [float(seed) + float(n) - 1.0 if _numeric(seed) and _numeric(n) else -1, "seed 範圍", 0]]:
		var checked := _integer(spec[0], spec[1], spec[2])
		if not Result.is_ok(checked):
			return checked
	if ids.is_empty():
		return Result.failure("至少指定一個 id")
	var bands := Bands.read_bands(opts.get("bands", Bands.DEFAULT_SOURCE))
	if not Result.is_ok(bands):
		return bands
	var plans: Array = []
	var tasks: Array = []
	var group := 0
	for id in ids:
		var planned := plan_probe(db, id, opts, bands.value)
		if not Result.is_ok(planned):
			return planned
		plans.append(planned.value)
		for pairing in planned.value.pairings:
			if opts.get("noRetreat", false):
				pairing["noRetreat"] = true
			for offset in range(int(n)):
				tasks.append({"group": group, "pairing": pairing, "seed": int(seed) + offset})
			group += 1
	var work := _work(db, tasks, int(jobs), int(seed))
	if not Result.is_ok(work):
		return work
	var rows: Array = work.value
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.group < b.group or (a.group == b.group and a.trial.seed < b.trial.seed))
	group = 0
	for plan in plans:
		var summarized: Array = []
		for pairing in plan.pairings:
			var summary := _summarize(db, pairing, plan.focusAbility, rows.slice(group * int(n), (group + 1) * int(n)))
			if not Result.is_ok(summary):
				return summary
			summarized.append(summary.value)
			group += 1
		plan["pairings"] = summarized
	return Result.success({"version": 1, "n": n, "seed": seed, "noRetreat": bool(opts.get("noRetreat", false)),
		"bandsSource": bands.value.source, "uncheckedBands": bands.value.unchecked, "results": plans})


static func _work(db: Variant, tasks: Array, jobs: int, seed: int) -> Dictionary:
	if jobs == 1:
		return Result.success(Worker.run_batch(db, tasks))
	# 先在主執行緒完成共用規則與策略登記。各 worker 持有獨立內容快取。
	Rules._hooks()
	var ai: Variant = Ai.create_faction_ai({"slot": "player", "seed": seed})
	if Run.failed(ai):
		return ai
	var count := mini(tasks.size(), mini(jobs, maxi(1, int(ProjectSettings.get_setting("threading/worker_pool/max_threads", 2)))))
	var snapshot := snapshot_db(db)
	var threads: Array[Thread] = []
	for index in range(count):
		var from := floori(float(index) * tasks.size() / count)
		var to := floori(float(index + 1) * tasks.size() / count)
		var worker := Thread.new()
		var error := worker.start(Worker.run_snapshot.bind(snapshot, tasks.slice(from, to)), Thread.PRIORITY_LOW)
		if error != OK:
			for started in threads:
				started.wait_to_finish()
			return Result.failure("probe worker: " + error_string(error))
		threads.append(worker)
	var rows: Array = []
	var first_failure: Variant = null
	for worker in threads:
		var finished: Variant = worker.wait_to_finish()
		if finished is Array:
			rows.append_array(finished)
		elif first_failure == null:
			first_failure = finished if Run.failed(finished) else Result.failure("probe worker 未回傳結果")
	return Result.success(rows) if first_failure == null else first_failure


static func _summarize(db: Variant, pairing: Dictionary, focus: Variant, rows: Array) -> Dictionary:
	var trials: Array = []
	var rounds: int = 0
	var wins: int = 0
	var draws: int = 0
	var losses: int = 0
	var reasons: Dictionary = {}
	var uses: Dictionary = {}
	var protagonist_uses: Dictionary = {}
	for row in rows:
		var trial: Dictionary = row.trial
		trials.append(trial)
		_merge(uses, trial.abilityUses)
		_merge(protagonist_uses, trial.protagonistAbilityUses)
		if trial.error != null:
			continue
		rounds += trial.rounds
		if trial.winner == pairing.protagonist:
			wins += 1
		elif trial.winner == null:
			draws += 1
		else:
			losses += 1
		if trial.reason != null:
			reasons[trial.reason] = reasons.get(trial.reason, 0) + 1
	var abilities: Array = []
	for spawn in pairing.scenario.slots[pairing.protagonist].units:
		var found := Plan.unit_abilities(db, spawn)
		if not Result.is_ok(found):
			return found
		for id in found.value:
			if id not in abilities:
				abilities.append(id)
	abilities.sort()
	var n := rows.size()
	var successful := wins + draws + losses
	return Result.success({"name": pairing.name, "protagonist": pairing.protagonist, "roundsLimit": pairing.scenario.rounds,
		"n": n, "wins": wins, "losses": losses, "draws": draws, "reasons": _ordered(reasons),
		"winRate": float(wins) / n, "lossRate": float(losses) / n, "drawRate": float(draws) / n,
		"averageRounds": float(rounds) / successful if successful else null, "abilityUses": _ordered(uses),
		"protagonistAbilityUses": _ordered(protagonist_uses),
		"neverUsedAbilities": abilities.filter(func(id: String) -> bool: return not protagonist_uses.has(id)),
		"focusAbilityUses": protagonist_uses.get(focus, 0) if focus != null else null, "exceptions": n - successful, "trials": trials})


static func _merge(counts: Dictionary, source: Dictionary) -> void:
	for id in source:
		counts[id] = counts.get(id, 0) + source[id]


static func _ordered(counts: Dictionary) -> Dictionary:
	var keys: Array = counts.keys()
	keys.sort_custom(_compare_report_keys)
	var sorted: Dictionary = {}
	for id in keys:
		sorted[id] = counts[id]
	return sorted


# 原探針用 localeCompare 排 ID 與結算原因。這些鍵的 ASCII 標點依 ICU 順序。
static func _compare_report_keys(left: String, right: String) -> bool:
	var order := r""" _-,;:!?.'"()[]{}@*/\&#%`^+<=>|~$0123456789abcdefghijklmnopqrstuvwxyz"""
	var left_lower := left.to_lower()
	var right_lower := right.to_lower()
	var shared := mini(left.length(), right.length())
	for offset in range(shared):
		var a := left_lower[offset]
		var b := right_lower[offset]
		if a == b:
			continue
		var a_rank := order.find(a)
		var b_rank := order.find(b)
		if a_rank < 0:
			a_rank = order.length() + a.unicode_at(0)
		if b_rank < 0:
			b_rank = order.length() + b.unicode_at(0)
		return a_rank < b_rank
	if left.length() != right.length():
		return left.length() < right.length()
	for offset in range(shared):
		if left[offset] != right[offset]:
			return left[offset] == left_lower[offset]
	return false


static func format_probe(result: Dictionary) -> Variant:
	var lines := PackedStringArray(["數值帶來源：" + result.bandsSource,
		"未檢查的帶：" + ("；".join(result.uncheckedBands) if not result.uncheckedBands.is_empty() else "無")])
	for entry in result.results:
		lines.append("%s（載體 %s）" % [entry.id, entry.carrier])
		for warning in entry.warnings:
			lines.append("警示：" + warning)
		var findings: Array = entry.bands.map(func(band: Dictionary) -> String: return band.id + " " + band.message)
		lines.append("超出數值帶的欄位：" + ("；".join(findings) if not findings.is_empty() else "無"))
		for pairing in entry.pairings:
			var average: String = Codec.to_fixed(pairing.averageRounds, 2) if pairing.averageRounds != null else "無"
			lines.append("對 %s：%d 場；勝率 %s%%；敗率 %s%%；平手率 %s%%；平均輪數 %s（上限 %d）；例外數 %d" % [
				pairing.name, pairing.n, Codec.to_fixed(pairing.winRate * 100, 1),
				Codec.to_fixed(pairing.lossRate * 100, 1), Codec.to_fixed(pairing.drawRate * 100, 1),
				average, pairing.roundsLimit, pairing.exceptions])
			var reasons := JsJson.stringify(pairing.reasons)
			if not Result.is_ok(reasons):
				return reasons
			var abilities := JsJson.stringify(pairing.abilityUses)
			if not Result.is_ok(abilities):
				return abilities
			lines.append("結算原因：" + reasons.value)
			lines.append("能力使用次數：" + abilities.value)
			lines.append("主角從未使用的能力：" + ("、".join(pairing.neverUsedAbilities) if not pairing.neverUsedAbilities.is_empty() else "無"))
			if entry.focusAbility != null:
				lines.append("指定能力 %s 主角使用次數：%d" % [entry.focusAbility, pairing.focusAbilityUses])
			for trial in pairing.trials:
				if trial.error != null:
					lines.append("例外 seed=%d：%s" % [trial.seed, trial.error])
	return "\n".join(lines)


static func run_cli(args: Array, out: Callable, err: Callable) -> Dictionary:
	var options: Dictionary = {}
	var ids: Array = []
	var dirs: Array = []
	var target := ""
	var index := 0
	while index < args.size():
		var arg: String = args[index]
		index += 1
		if arg in ["--n", "--seed", "--jobs", "--rounds"]:
			var key := arg.substr(2)
			var raw: String = args[index] if index < args.size() else "NaN"
			index += 1
			var checked := _integer(Cli.number_argument(raw), key, 0 if key == "seed" else 1)
			if not Result.is_ok(checked):
				return checked
			options[key] = checked.value
		elif arg in ["--json", "--content", "--bands"]:
			var value: String = args[index] if index < args.size() else ""
			index += 1
			if value.is_empty() or value.begins_with("--"):
				return Result.failure(arg + " 缺少值")
			match arg:
				"--json": target = value
				"--content": dirs.append(value)
				"--bands": options["bands"] = value
		elif arg == "--no-retreat":
			options["noRetreat"] = true
		elif arg.begins_with("--"):
			return Result.failure("未知參數：" + arg)
		else:
			ids.append(arg)
	var loaded := Files.load_content_dirs(dirs if not dirs.is_empty() else ["content/base"])
	if not loaded.errors.is_empty():
		var errors := JsJson.stringify(loaded.errors)
		return Result.failure(errors.value) if Result.is_ok(errors) else errors
	var result := probe(loaded.db, ids, options)
	if not Result.is_ok(result):
		return result
	var summary: Variant = format_probe(result.value)
	if Run.failed(summary):
		return summary
	var encoded := JsJson.stringify(result.value, 2)
	if not Result.is_ok(encoded):
		return encoded
	var json: String = encoded.value
	if target == "-":
		err.call(summary)
		out.call(json)
	else:
		out.call(summary)
		if not target.is_empty():
			var written := Cli.write_file(target, json + "\n")
			if not Result.is_ok(written):
				return written
	return result


static func _numeric(value: Variant) -> bool:
	return value is int or value is float


static func _integer(value: Variant, label: String, minimum: int) -> Dictionary:
	if not NumberText.is_safe_integer(value) or value < minimum:
		return Result.failure("%s 必須是 >= %d 的安全整數" % [label, minimum])
	return Result.success(int(value))
