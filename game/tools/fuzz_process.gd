extends SceneTree
## stdin gate 前不載內容；supervisor 配妥 owned job 後才釋放。
const Worker = preload("res://game/tools/fuzz_worker.gd")
const Ai = preload("res://game/ai/index.gd")

func _initialize() -> void:
	var config: Variant = JSON.parse_string(OS.read_string_from_stdin())
	if not config is Dictionary or config.get("go") != true:
		quit(2)
		return
	var loaded: Dictionary = preload("res://game/platform/content_files.gd").load_content_dirs(["content/base"])
	if not loaded.errors.is_empty():
		_send({"error": JSON.stringify(loaded.errors)})
		Ai.clear_objective_snapshot_thread_cache()
		quit(1)
		return
	# 正式快照建構契約也適用於單 worker；不借 caller 的 DB/cache。
	var snapshot: Array = preload("res://game/sim/probe_worker.gd").snapshot_db(loaded.db)
	var created: Dictionary = preload("res://game/content/content_db.gd").create_content_db(snapshot[0], snapshot[1], snapshot[2], snapshot[3])
	if not created.ok:
		_send({"error": created.error})
		Ai.clear_objective_snapshot_thread_cache()
		quit(1)
		return
	_send({"counts": created.value.counts()})
	for index: int in range(int(config.begin), int(config.end)):
		var task := {"seed": config.seeds[index] if config.seeds != null else config.seed + index, "mode": ["ai", "random", "scenario"][index % 3] if config.mode == "mix" else config.mode}
		var started: int = Time.get_ticks_msec()
		_send({"begin": task})
		var trial: Dictionary = preload("res://game/tools/fuzz_drive.gd").trial(created.value, task.seed, task.mode)
		if trial.is_empty():
			_send({"error": "fuzz trial did not return a complete record"})
			Ai.clear_objective_snapshot_thread_cache()
			quit(1)
			return
		_send({"trial": trial, "elapsedMs": Time.get_ticks_msec() - started})
	Ai.clear_objective_snapshot_thread_cache()
	_send({"done": true})
	quit(0)

func _send(value: Dictionary) -> void:
	print("FUZZ_IPC " + JSON.stringify(value))
