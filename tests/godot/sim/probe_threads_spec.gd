extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/content/loader.gd")
const ContentDb = preload("res://game/content/content_db.gd")
const Result = preload("res://game/core/result.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Probe = preload("res://game/sim/probe.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")


class BadDatabase extends RefCounted:
	var packs: Array = []
	var registries := {"bad": RefCounted.new()}
	var rules: Dictionary = {}

	func all(_kind: String) -> Array:
		return []


static func run(t: Variant) -> bool:
	var schema := Files.read_schema_defs()
	var base := Files.read_pack_dir("content/base")
	var golden := Files.read_pack_dir("tests/godot/fixtures/scenarios/pack")
	var errors: Array = schema.errors + base.errors + golden.errors
	t.eq(errors, [], "probe worker input content")
	if not errors.is_empty():
		return false
	var loaded := Loader.load_packs([base, golden], schema.defs)
	t.eq(loaded.errors, [], "probe worker compiled content")
	if not loaded.errors.is_empty():
		return false
	var depth: int = ProjectSettings.get_setting("threading/worker_pool/max_threads", 2)
	t.ok(depth >= 2, "probe concurrency permits two workers")
	if depth < 2:
		return false
	var db: Variant = loaded.db
	var snapshot := Probe.snapshot_db(db)
	var jobs: Array = []
	for id in ["combat-tenth", "combat-conduct"]:
		var fixture := Files.read_json("res://tests/godot/fixtures/scenarios/%s.json" % id)
		if not Result.is_ok(fixture):
			t.eq(fixture.get("error"), "", "read concurrent battle input %s" % id)
			return false
		var setup: Dictionary = fixture.value.setup.duplicate()
		setup["maxRounds"] = 2
		jobs.append({"sim": {"setup": setup, "slotProfiles": {}, "unitPolicies": {}}, "seed": fixture.value.seed,
			"players": {"player": {"kind": "script", "commands": fixture.value.commands},
				"enemy": {"kind": "script", "commands": []}}})
	Rules._hooks()
	var threads: Array[Thread] = []
	for job: Dictionary in jobs:
		var worker := Thread.new()
		var spawned := worker.start(_worker.bind(snapshot, job), Thread.PRIORITY_LOW)
		t.eq(spawned, OK, "launch actual probe-style worker")
		if spawned != OK:
			for started in threads:
				started.wait_to_finish()
			return false
		threads.append(worker)
	var parallel: Array = []
	for worker in threads:
		parallel.append(worker.wait_to_finish())
	for index in range(jobs.size()):
		var options: Dictionary = jobs[index].duplicate()
		options["db"] = db
		var serial := Run.run_battle(options)
		var completed: Variant = parallel[index]
		t.ok(Result.is_ok(serial) and Result.is_ok(completed), "both scripted battles completed %d" % index)
		if not Result.is_ok(serial) or not Result.is_ok(completed):
			return false
		t.eq(serial.value.stopped, "outcome", "scripted battle reached real outcome")
		t.ok(serial.value.result.events.any(func(event: Dictionary) -> bool: return event.type == "AbilityUsed"),
			"scripted battle exercised attack")
		if not Oracle.match_full(t, completed.value, serial.value, "parallel RunResult values, topology, events and hash"):
			return false
	var rejected := Probe._work(BadDatabase.new(), [{}, {}], 2, 1)
	t.ok(not Result.is_ok(rejected) and str(rejected.get("error", "")).contains("registries.bad"),
		"production Probe joins both workers and propagates invalid snapshot Result")
	return true


static func _worker(snapshot: Array, config: Dictionary) -> Dictionary:
	var made := ContentDb.create_content_db(snapshot[0], snapshot[1], snapshot[2], snapshot[3])
	if not Result.is_ok(made):
		return made
	var opts := config.duplicate()
	opts["db"] = made.value
	return Run.run_battle(opts)
