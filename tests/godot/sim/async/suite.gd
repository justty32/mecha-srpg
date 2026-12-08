extends RefCounted

const Result = preload("res://game/core/result.gd")
const Files = preload("res://game/platform/content_files.gd")
const Session = preload("res://game/sim/session.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Job = preload("res://game/sim/session_job.gd")
const PlanAsync = preload("res://game/sim/session_plan_async.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")
const Snapshots = preload("res://game/sim/session_plan_snapshot.gd")
const Boundaries = preload("res://tests/godot/sim/async/boundaries.gd")
const Policy = preload("res://game/ai/policy.gd")
const Objectives = preload("res://game/ai/objective_cache.gd")
const HookSnapshots = preload("res://game/rules/hooks_snapshot.gd")
const FixtureContent = preload("res://tests/godot/sim/async/fixture_content.gd")


class InputCounter extends Node:
	var received: Array[int] = []

	func _input(event: InputEvent) -> void:
		if event is InputEventAction and event.action == &"ui_accept":
			received.append(Time.get_ticks_usec())


var _tree: SceneTree
var _t: Variant
var _db: Variant
var _input: InputCounter
var _jobs: Array = []
var _heartbeats := 0
var _planning_inputs := 0


func run(tree: SceneTree, t: Variant) -> bool:
	_tree = tree
	_t = t
	if OS.has_feature("nothreads"):
		var refused := Result.failure("ai-plan-threads-unavailable")
		t.eq(PlanAsync.new().start(null), refused, "threadless planner refuses before accessing session")
		t.eq(Job.launch({}, 0), refused, "threadless launcher refuses before creating a Thread")
		t.eq(Job._live.size(), 0, "threadless runner retained no jobs")
		return true
	var selected := Array(OS.get_cmdline_user_args())
	var boundary_groups := selected.filter(func(arg: String) -> bool: return arg in Boundaries.GROUPS)
	var only_boundaries := "boundaries" in selected or not boundary_groups.is_empty()
	var full_base := not only_boundaries or "--full-base" in selected
	var load_began := Time.get_ticks_usec()
	print("SIM_ASYNC content load begin full_base=", full_base, " ticks_us=", load_began)
	var loaded := Files.load_content_dirs(["content/base"]) if full_base else FixtureContent.load_boundary_content()
	print("SIM_ASYNC content load end errors=", loaded.errors.size(), " elapsed_us=", Time.get_ticks_usec() - load_began)
	t.eq(loaded.errors, [], "official content loader succeeded")
	if not loaded.errors.is_empty():
		return false
	_db = loaded.db
	_input = InputCounter.new()
	tree.root.add_child(_input)
	if only_boundaries:
		await Boundaries.run(self, t, [] if "boundaries" in selected else boundary_groups)
	elif "parity" in selected:
		await _compare([], "all AI")
		await _compare(["player"], "mixed human and AI")
		t.ok(_heartbeats > 0, "SceneTree advanced during actual planning")
		t.ok(_planning_inputs > 0, "unrelated input handled during actual planning")
	else:
		await Boundaries.run(self, t)
		await _compare([], "all AI")
		await _compare(["player"], "mixed human and AI")
		t.ok(_heartbeats > 0 and _planning_inputs > 0, "SceneTree and input advanced during actual planning")
	await drain_jobs()
	t.eq(Job._live.size(), 0, "all async workers joined")
	t.eq(Policy.thread_registry_count(), 0, "worker policy snapshots cleared")
	t.eq(HookSnapshots.thread_count(), 0, "worker rules snapshots cleared")
	var caller := OS.get_thread_caller_id()
	t.ok(Objectives._threads.keys().all(func(id: int) -> bool: return id == caller), "worker objective caches cleared")
	_input.free()
	return true


func make_session(human: Array = [], policy: String = "tactical", seed: int = 1) -> Variant:
	var units: Array = [{"id": "p", "owner": "player", "frame": "frame/hound-mk2", "crew": "remote", "pos": {"x": 0, "y": 0}},
		{"id": "e", "owner": "enemy", "frame": "frame/hound-mk2", "crew": "remote", "pos": {"x": 2, "y": 1}}]
	var setup := {"id": "async-session-fixture", "map": {"width": 3, "height": 2, "fill": "terrain/plain", "exits": []},
		"units": units, "objectives": [], "maxRounds": 2}
	var sim := {"setup": setup, "slotProfiles": {"player": {"policy": policy}, "enemy": {"policy": policy}}, "unitPolicies": {}}
	var began := Time.get_ticks_usec()
	print("SIM_ASYNC session factory begin seed=", seed, " policy=", policy, " human=", human, " ticks_us=", began)
	var created := Session.create_session({"db": _db, "sim": sim, "seed": seed, "human": human})
	print("SIM_ASYNC session factory end ok=", Result.is_ok(created), " elapsed_us=", Time.get_ticks_usec() - began)
	_t.ok(Result.is_ok(created), "create native session %s" % str(created.get("error", "")))
	return created.value if Result.is_ok(created) else null


func start(session: Variant) -> Dictionary:
	var began := Time.get_ticks_usec()
	var reply: Dictionary = session.start_ai_plan()
	if Result.is_ok(reply):
		_jobs.append(reply.value)
		print("SIM_ASYNC job START id=", reply.value.get_instance_id(), " actor=", session.current_actor(),
			" ticks_us=", Time.get_ticks_usec(), " launch_us=", Time.get_ticks_usec() - began)
	return reply


func drain_jobs() -> void:
	for job in _jobs:
		while not job.discard():
			await _tree.process_frame
	_jobs.clear()


func await_done(job: Variant, probe_input: bool = false) -> Array[int]:
	var frames: Array[int] = []
	var last := 0
	var began := Time.get_ticks_usec()
	print("SIM_ASYNC job await id=", job.get_instance_id(), " ticks_us=", began)
	while not job.is_done():
		await _tree.process_frame
		var now := Time.get_ticks_usec()
		if now - last < 8000:
			continue
		last = now
		frames.append(now)
		if probe_input:
			var event := InputEventAction.new()
			event.action = &"ui_accept"
			event.pressed = true
			Input.parse_input_event(event)
	print("SIM_ASYNC job DONE id=", job.get_instance_id(), " frames=", frames.size(),
		" wait_us=", Time.get_ticks_usec() - began)
	return frames


func compare_ai(left: Variant, right: Variant, label: String) -> bool:
	var a := Snapshots.capture(left._ais)
	var b := Snapshots.capture(right._ais)
	if not Result.is_ok(a) or not Result.is_ok(b):
		_t.ok(false, label + " capture default strategy")
		return false
	return Oracle.match_full(_t, a.value, b.value, label + " AI memory/strategy/RNG")


func _compare(human: Array, label: String) -> void:
	var sync: Variant = make_session(human)
	var background: Variant = make_session(human)
	if sync == null or background == null:
		return
	if not human.is_empty():
		sync.track_knowledge("player")
		background.track_knowledge("player")
	var observed_sync: Array = []
	var observed_async: Array = []
	var stop_sync: Callable = sync.observe(func(step: Dictionary) -> void: observed_sync.append(step))
	var stop_async: Callable = background.observe(func(step: Dictionary) -> void: observed_async.append(step))
	for index in range(150):
		if sync.outcome() != null:
			break
		var step_label := "%s #%d" % [label, index + 1]
		var expected: Variant
		var actual: Variant
		var before: Dictionary = sync.state.rng.duplicate()
		if sync.is_human_turn():
			var command := {"kind": "end", "actor": sync.current_actor()}
			expected = sync.submit(command)
			actual = background.submit(command)
		else:
			if not background.has_pending_ai() and not await _prepare(background, observed_async, step_label):
				break
			expected = sync.step_ai()
			actual = background.step_ai()
		var detail := " RNG %s → sync %s / async %s" % [before, sync.state.rng, background.state.rng]
		if not Oracle.match_full(_t, actual, expected, step_label + " command/events", detail) \
				or not Oracle.match_state(_t, background.state, sync.state, step_label, detail) \
				or not compare_ai(background, sync, step_label):
			break
		if actual == null and expected == null and not background.has_pending_ai():
			break
	stop_sync.call()
	stop_async.call()
	_t.ok(sync.outcome() != null and background.outcome() != null, label + " reached outcome")
	Oracle.match_full(_t, background.commands, sync.commands, label + " entire command stream")
	Oracle.match_full(_t, observed_async, observed_sync, label + " entire observer stream")
	Oracle.match_full(_t, background.result(), sync.result(), label + " result")
	_t.eq(background.hash(), sync.hash(), label + " final hash")
	background.close()


func _prepare(session: Variant, notifications: Array, label: String) -> bool:
	var snapshot := Clone.clone_value(session.state)
	if not Result.is_ok(snapshot):
		_t.ok(false, label + " initial snapshot")
		return false
	var count := notifications.size()
	var began := Time.get_ticks_usec()
	var launched := start(session)
	var main_us := Time.get_ticks_usec() - began
	if not Result.is_ok(launched):
		_t.eq(launched.get("error"), "", label + " start")
		return false
	var job: Variant = launched.value
	var seen_frames := await await_done(job, true)
	var unchanged := Oracle.match_full(_t, session.state, snapshot.value, label + " unchanged during worker")
	var accepting := Time.get_ticks_usec()
	var accepted: Dictionary = session.accept_ai_plan(job)
	var accept_us := Time.get_ticks_usec() - accepting
	var timing: Dictionary = job.timings()
	if not Result.is_ok(accepted):
		_t.eq(accepted.get("error"), "", label + " accept")
		return false
	_heartbeats += _within_planning(seen_frames, timing)
	_planning_inputs += _within_planning(_input.received, timing)
	_input.received.clear()
	_t.eq(notifications.size(), count, label + " worker/accept emitted no observer events")
	_t.ok(session.has_pending_ai(), label + " accept installed pending")
	print("SIM_ASYNC ", label, " main_start_us=", main_us, " prepare_us=", timing.preparationUs,
		" accept_us=", accept_us, " collect_us=", timing.collectUs,
		" plan_us=", timing.planningEndedUs - timing.planningStartedUs)
	return unchanged


func _within_planning(samples: Array[int], timing: Dictionary) -> int:
	var count := 0
	for tick: int in samples:
		if tick >= timing.get("planningStartedUs", 0) and tick < timing.get("planningEndedUs", 0):
			count += 1
	return count
