extends RefCounted
const Drive = preload("res://game/tools/fuzz_drive.gd")
const Db = preload("res://game/content/content_db.gd")
const Ai = preload("res://game/ai/index.gd")

static func run_snapshot(snapshot: Array, tasks: Array, deadline: Variant) -> Dictionary:
	var created := Db.create_content_db(snapshot[0], snapshot[1], snapshot[2], snapshot[3])
	var result: Dictionary = run_batch(created.value, tasks, deadline) if created.ok else created
	# 此worker只交回統計/錯誤，不轉移query或state；退出前只清自己的thread cache。
	Ai.clear_objective_snapshot_thread_cache()
	return result

static func run_batch(db: Variant, tasks: Array, deadline: Variant) -> Dictionary:
	var trials: Array = []
	var elapsed := {"ai": 0, "random": 0, "scenario": 0}
	for task: Dictionary in tasks:
		if deadline != null and Time.get_ticks_msec() >= deadline: break
		var started := Time.get_ticks_msec()
		var trial := Drive.trial(db, task.seed, task.mode)
		trials.append(trial)
		elapsed[task.mode] += Time.get_ticks_msec() - started
	return {"ok": true, "value": {"trials": trials, "modeMs": elapsed}}

static func dispatch(db: Variant, tasks: Array, jobs: int, deadline: Variant, seed: Variant) -> Dictionary:
	var count: int = mini(tasks.size(), mini(jobs, 2))
	if count == 0: return {"ok": true, "value": {"trials": [], "modeMs": {"ai": 0, "random": 0, "scenario": 0}, "jobs": 0}}
	if count == 1:
		var result := run_batch(db, tasks, deadline)
		result.value["jobs"] = 1
		return result
	preload("res://game/rules/index.gd")._hooks()
	var ai: Variant = Ai.create_faction_ai({"slot": "player", "seed": seed})
	if ai is Dictionary and ai.get("ok") == false: return ai
	var snapshot: Array = preload("res://game/sim/probe_worker.gd").snapshot_db(db)
	var workers: Array[Thread] = []
	for index: int in count:
		var from: int = floori(float(index) * tasks.size() / count)
		var to: int = floori(float(index + 1) * tasks.size() / count)
		var worker := Thread.new()
		var error := worker.start(run_snapshot.bind(snapshot, tasks.slice(from, to), deadline), Thread.PRIORITY_LOW)
		if error != OK:
			for started: Thread in workers: started.wait_to_finish()
			return {"ok": false, "error": "fuzz worker: " + error_string(error)}
		workers.append(worker)
	var result := {"trials": [], "modeMs": {"ai": 0, "random": 0, "scenario": 0}, "jobs": count}
	var failure: Variant = null
	for worker: Thread in workers:
		var finished: Variant = worker.wait_to_finish()
		if not finished is Dictionary or finished.get("ok") != true:
			if failure == null: failure = finished if finished is Dictionary else {"ok": false, "error": "fuzz worker 未回傳結果"}
			continue
		result.trials.append_array(finished.value.trials)
		for mode: String in result.modeMs: result.modeMs[mode] += finished.value.modeMs[mode]
	return {"ok": true, "value": result} if failure == null else failure
