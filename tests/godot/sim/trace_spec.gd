extends RefCounted

const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Golden = preload("res://tests/godot/sim/golden_spec.gd")
const Joint = preload("res://tests/godot/sim/joint_graph.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Session = preload("res://game/sim/session.gd")
const Replay = preload("res://game/sim/replay.gd")
const Save = preload("res://game/sim/save.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")
const ProfileQuery = preload("res://tests/godot/sim/profile_query.gd")

const GOLDENS := ["combat-conduct", "combat-layers", "combat-tenth", "people-berserk", "people-capture", "people-eject"]


static func golden(t: Variant, db: Variant, id: String) -> bool:
	return Golden.run(t, db, id)


static func session_trace(t: Variant, db: Variant, mode: String, profile_steps: int = 0) -> bool:
	var began := Time.get_ticks_usec()
	var loaded := Oracle.trace(mode)
	if not _expect_result(t, loaded, mode + " oracle"):
		return false
	var expected: Dictionary = loaded.value
	var total_steps: int = expected.steps.size()
	if not Joint.audit(t, expected, "sessionGraphAudit", total_steps):
		return false
	if profile_steps < 0 or profile_steps > total_steps:
		t.ok(false, "profile steps must be between 1 and %d" % total_steps)
		return false
	var profile := profile_steps > 0
	var steps := profile_steps if profile else total_steps
	var fixture_us := Time.get_ticks_usec() - began
	began = Time.get_ticks_usec()
	var opts: Dictionary = {"rounds": 3} if mode != "formal" else {}
	var original := Run.scenario_to_setup(db, expected.id, expected.seed, opts)
	if not _expect_result(t, original, mode + " scenario") or not Oracle.match_full(t, original.value, expected.sim, mode + " SimSetup"):
		return false
	var config: Dictionary = {"db": db, "seed": expected.seed, "sim": original.value}
	if mode == "mixed":
		config["human"] = ["player"]
	var setup_us := Time.get_ticks_usec() - began
	began = Time.get_ticks_usec()
	var created := Session.create_session(config)
	var create_us := Time.get_ticks_usec() - began
	print("SIM_TRACE create ", mode, " fixture_us=", fixture_us, " setup_us=", setup_us, " create_us=", create_us,
		" expected_steps=", expected.steps.size(), " source_aliases=", expected.aliasAudit.totalAliases)
	if not _expect_result(t, created, mode + " create_session"):
		return false
	var session: Variant = created.value
	var query_metrics: Dictionary = ProfileQuery.counters() if profile else {}
	if profile:
		session._query = ProfileQuery.new(db, null, query_metrics)
	var unsubscribe: Variant
	if mode == "mixed":
		unsubscribe = session.track_knowledge("player")
		if Run.failed(unsubscribe):
			t.eq(unsubscribe.error, "", mode + " track")
			return false
	var state: Dictionary = expected.initial
	if not Oracle.match_full(t, session.state, state, mode + " initial state"):
		return false
	var notifications: Array = []
	var stop: Callable = session.observe(func(step: Dictionary) -> void: notifications.append(step))
	var metrics: Dictionary = {"commandUs": 0, "deltaUs": 0, "diffUs": 0}
	var previous_round: int = state.round
	for index in range(steps):
		var record: Dictionary = expected.steps[index]
		var actual: Variant
		var before: Dictionary = session.state.rng.duplicate()
		var expected_before: Dictionary = state.rng.duplicate()
		var actor: Variant = session.current_actor() if profile else null
		var plans: bool = profile and session._pending.is_empty()
		if plans:
			print("SIM_AI_PROFILE BEGIN actor=", actor, " step=", index + 1)
		for name in query_metrics:
			query_metrics[name] = 0
		var stage := Time.get_ticks_usec()
		if session.is_human_turn():
			var cmd: Dictionary = record.step.cmd
			var reply: Dictionary = session.submit(cmd)
			actual = {"actor": cmd.actor, "cmd": cmd, "events": reply.events} if reply.ok else reply
		else:
			actual = session.step_ai()
		var command_us := Time.get_ticks_usec() - stage
		metrics["commandUs"] += command_us
		if plans:
			var others_us: int = command_us - query_metrics.previewCloneUs - query_metrics.previewExecutionUs \
				- query_metrics.predictionCloneUs - query_metrics.abilityCheckUs
			print("SIM_AI_PROFILE actor=", actor, " step=", index + 1, " elapsed_us=", command_us,
				" unclassified_us=", others_us, " metrics=", query_metrics)
		stage = Time.get_ticks_usec()
		var label := "%s #%d" % [mode, index]
		state.log.events.append_array(record.step.events)
		t.eq(state.log.events.size(), record.eventCount, label + " oracle event count")
		var applied := Oracle.apply(state, record.edits)
		metrics["deltaUs"] += Time.get_ticks_usec() - stage
		stage = Time.get_ticks_usec()
		var actual_cmd: Variant = actual.get("cmd", "<no command>") if actual is Dictionary else "<no command>"
		var detail := _step_context(actual_cmd, record.step.cmd, before, session.state.rng, expected_before, state.rng)
		var matched: bool = _expect_result(t, applied, label + " oracle delta") \
			and Oracle.match_full(t, actual, record.step, label + " step", detail) \
			and Oracle.match_state(t, session.state, state, label, detail) \
			and Joint.session(t, session.state, actual, notifications.pop_front(), state, record, label, detail)
		metrics["diffUs"] += Time.get_ticks_usec() - stage
		if not matched or (index + 1) % 10 == 0 or previous_round != session.state.round or index + 1 == steps:
			print("SIM_TRACE step ", mode, " index=", index + 1, "/", expected.steps.size(),
				" round=", session.state.round, " cmd=", actual_cmd, " rng=", session.state.rng, " totals=", metrics)
		previous_round = session.state.round
		if not matched:
			stop.call()
			if unsubscribe is Callable:
				unsubscribe.call()
			return false
	stop.call()
	if unsubscribe is Callable:
		unsubscribe.call()
	if steps < total_steps:
		print("SIM_TRACE DIAGNOSTIC PARTIAL ", mode, " matched=", steps, "/", total_steps, " totals=", metrics)
		return true
	t.eq(session.step_ai(), null, mode + " terminal step")
	t.eq(session.submit({"kind": "end", "actor": "unused"}), {"ok": false, "rejection": {"code": "battle-over"}}, mode + " terminal submit")
	if not Oracle.match_full(t, session.result(), expected.result, mode + " BattleResult"):
		return false
	t.eq(session.hash(), Result.success(expected.hash), mode + " session hash")
	t.eq(session.run_ai_until_human(), 0, mode + " advance after outcome")
	return true


static func run_trace(t: Variant, db: Variant, mode: String) -> bool:
	var prepared := _run_inputs(mode, db)
	if not _expect_result(t, prepared, mode + " run trace inputs"):
		return false
	var expected: Dictionary = prepared.value.oracle
	var state: Dictionary = expected.initial
	var audit: Variant = expected.get("runAliasAudit")
	if not audit is Dictionary or audit.get("snapshots") != 1:
		t.ok(false, mode + " missing independent run graph audit")
		return false
	var result: Variant = expected.runResult
	if result != null:
		var events := Clone.clone_value(state.log.events)
		if not _expect_result(t, events, mode + " restore detached result events"):
			return false
		result["events"] = events.value
	var expected_run := {"commands": prepared.value.commands, "state": state, "result": result,
		"stopped": expected.stopped, "rejected": expected.rejected, "hash": expected.hash}
	print("SIM_TRACE begin independent run ", mode)
	var began := Time.get_ticks_usec()
	var ran := Run.run_battle(prepared.value.config)
	print("SIM_TRACE end independent run ", mode, " elapsed_us=", Time.get_ticks_usec() - began)
	if not _expect_result(t, ran, mode + " run_battle"):
		return false
	var run: Dictionary = ran.value
	t.eq(run.stopped, expected.stopped, mode + " stopped")
	t.eq(run.rejected, expected.rejected, mode + " rejected")
	t.eq(run.hash, expected.hash, mode + " run hash")
	if not Oracle.match_full(t, run, expected_run, mode + " complete RunResult"):
		return false
	if mode == "formal":
		t.eq(run.result.reason, "eliminate", "formal eliminate")
	return true


static func save_trace(t: Variant, db: Variant) -> bool:
	var prepared := _run_inputs("ai", db)
	if not _expect_result(t, prepared, "save trace inputs"):
		return false
	var expected: Dictionary = prepared.value.oracle
	var config: Dictionary = prepared.value.config
	var state: Dictionary = expected.initial
	var commands: Array = prepared.value.commands
	print("SIM_TRACE begin legacy save checks")
	var parsed := Save.parse_save(expected.save)
	if not _expect_result(t, parsed, "legacy save parse"):
		return false
	var original_text := Save.serialize_save(parsed.value)
	if not _expect_result(t, original_text, "legacy save serialize"):
		return false
	Oracle.match_text(t, original_text.value, expected.save, "legacy save exact codec bytes")
	var rebuilt := Save.create_save(db, {"scenario": config.sim.scenario, "setup": config.sim.setup, "seed": config.seed,
		"commands": commands, "campaignBlob": parsed.value.campaignBlob})
	if not _expect_result(t, rebuilt, "save rebuild"):
		return false
	var rebuilt_text := Save.serialize_save(rebuilt.value)
	if not _expect_result(t, rebuilt_text, "native save serialize"):
		return false
	Oracle.match_text(t, rebuilt_text.value, expected.save, "native save exact bytes")
	var blob: Dictionary = parsed.value.campaignBlob
	t.eq(blob.literal["$sim"], "number", "legacy save tag literal")
	t.eq(blob.array[0], INF, "legacy save infinity")
	t.eq(blob.array[1], -INF, "legacy save negative infinity")
	t.ok(is_nan(blob.array[2]), "legacy save NaN")
	t.eq(blob.array[3], null, "legacy save undefined array entry")
	print("SIM_TRACE begin legacy save replay")
	var loaded := Save.load_save(db, parsed.value)
	if not _expect_result(t, loaded, "legacy save replay") or not Oracle.match_full(t, loaded.value.state, state, "legacy replay complete state"):
		return false
	var saved := Save.create_save(db, {"scenario": parsed.value.scenario, "setup": parsed.value.setup,
		"seed": parsed.value.seed, "commands": parsed.value.commands, "snapshot": state, "campaignBlob": blob})
	if not _expect_result(t, saved, "native save create"):
		return false
	var serialized := Save.serialize_save(saved.value)
	if not _expect_result(t, serialized, "native serialize"):
		return false
	var round_trip := Save.parse_save(serialized.value)
	if not _expect_result(t, round_trip, "native parse"):
		return false
	print("SIM_TRACE begin snapshot verification")
	var verified := Save.load_save(db, round_trip.value, {"verifySnapshot": true})
	if not _expect_result(t, verified, "native load verified snapshot") or not Oracle.match_full(t, verified.value.state, state, "native snapshot complete state"):
		return false
	var verify := Replay.verify_replay(db, {"setup": config.sim.setup, "seed": config.seed, "commands": commands, "hash": "wrong"})
	t.eq(verify, Result.success({"ok": false, "hash": expected.hash}), "bad expected replay hash")
	var bad_commands: Array = commands.duplicate(true)
	bad_commands[2] = {"kind": "end", "actor": "missing-unit"}
	var bad := Replay.replay(db, config.sim.setup, config.seed, bad_commands)
	t.eq(bad.get("index"), 2, "bad replay index")
	t.eq(bad.get("code"), "bad-actor", "bad replay reason")
	t.eq(bad.get("command"), bad_commands[2], "bad replay command")
	print("SIM_TRACE end save checks")
	return true


static func _run_inputs(mode: String, db: Variant) -> Dictionary:
	var loaded := Oracle.trace(mode)
	if not Result.is_ok(loaded):
		return loaded
	var expected: Dictionary = loaded.value
	var opts: Dictionary = {} if mode == "formal" else {"rounds": 3}
	var sim := Run.scenario_to_setup(db, expected.id, expected.seed, opts)
	if not Result.is_ok(sim):
		return sim
	var mismatch := Oracle.first_diff(sim.value, expected.sim)
	if not mismatch.is_empty():
		return Result.failure("SimSetup " + mismatch)
	var commands: Array = []
	var state: Dictionary = expected.initial
	for record in expected.steps:
		commands.append(record.step.cmd)
		state.log.events.append_array(record.step.events)
		var applied := Oracle.apply(state, record.edits)
		if not Result.is_ok(applied):
			return applied
	return Result.success({"oracle": expected, "config": {"db": db, "seed": expected.seed, "sim": sim.value},
		"commands": commands})


static func _step_context(actual_cmd: Variant, expected_cmd: Dictionary, before: Dictionary, after: Dictionary, expected_before: Dictionary, expected_after: Dictionary) -> String:
	return " (actual cmd=%s RNG %s→%s expected cmd=%s RNG %s→%s)" % [actual_cmd, before, after, expected_cmd, expected_before, expected_after]


static func _expect_result(t: Variant, reply: Variant, label: String) -> bool:
	var ok := Result.is_ok(reply)
	t.ok(ok, label if ok else "%s (%s)" % [label, str(reply).left(200)])
	return ok
