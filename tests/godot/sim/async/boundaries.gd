extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")


const GROUPS := ["tickets", "recovery", "registry"]


static func run(suite: Variant, t: Variant, selected: Array = []) -> void:
	for group in GROUPS:
		if not selected.is_empty() and group not in selected:
			continue
		var began := Time.get_ticks_usec()
		print("SIM_ASYNC boundary begin ", group, " ticks_us=", began)
		match group:
			"tickets": await _tickets(suite, t)
			"recovery": await _failure_and_close(suite, t)
			"registry":
				await _rules_change(suite, t)
				await suite.drain_jobs()
				_custom(suite, t)
		await suite.drain_jobs()
		print("SIM_ASYNC boundary end ", group, " elapsed_us=", Time.get_ticks_usec() - began)


static func _tickets(suite: Variant, t: Variant) -> void:
	var left: Variant = suite.make_session([], "scripted", 1)
	var right: Variant = suite.make_session([], "scripted", 2)
	var other: Variant = suite.make_session([], "scripted", 3)
	if left == null or right == null or other == null:
		return
	var original := Clone.clone_value(left.state)
	var original_right := Clone.clone_value(right.state)
	var first: Dictionary = suite.start(left)
	var second: Dictionary = suite.start(right)
	if not _ok(t, first, "start first worker") or not _ok(t, second, "start second worker"):
		return
	t.eq(suite.start(other), Result.failure("ai-plan-capacity"), "two worker capacity")
	t.eq(suite.start(left), Result.failure("ai-plan-busy"), "duplicate launch")
	t.eq(left.accept_ai_plan(second.value), Result.failure("ai-plan-stale"), "foreign job rejected")
	if not first.value.is_done():
		t.eq(left.accept_ai_plan(first.value), Result.failure("ai-plan-not-done"), "no premature join")
	var command := {"kind": "end", "actor": left.current_actor()}
	t.eq(left.step_ai(), null, "async worker blocks synchronous planning")
	t.eq(left.submit(command), {"ok": false, "rejection": {"code": "busy"}}, "async worker blocks submit")
	var preview_started := Time.get_ticks_usec()
	print("SIM_ASYNC preview begin ticks_us=", preview_started)
	t.ok(left.preview(command).result.ok, "preview works with a worker")
	print("SIM_ASYNC preview end elapsed_us=", Time.get_ticks_usec() - preview_started)
	var legal_started := Time.get_ticks_usec()
	print("SIM_ASYNC legal begin ticks_us=", legal_started)
	t.ok(left.legal_actions().end, "legal query works with a worker")
	print("SIM_ASYNC legal end elapsed_us=", Time.get_ticks_usec() - legal_started)
	Oracle.match_full(t, left.state, original.value, "queries left state and RNG untouched")
	await suite.await_done(first.value)
	await suite.await_done(second.value)
	left.state.rng["state"] = "0000000000000000"
	t.eq(left.accept_ai_plan(first.value), Result.failure("ai-plan-stale"), "changed RNG invalidated ticket")
	t.ok(not left.has_pending_ai() and left._ais.is_empty(), "stale plan committed nothing")
	left.state.rng["state"] = original.value.rng.state
	Oracle.match_full(t, right.state, original_right.value, "other job had private state")
	if _ok(t, right.accept_ai_plan(second.value), "accept second worker"):
		t.eq(right.accept_ai_plan(second.value), Result.failure("ai-plan-stale"), "double accept rejected")
		t.eq(suite.start(right), Result.failure("ai-plan-pending"), "reject start with pending commands")
		var applied: Variant = right.step_ai()
		t.ok(applied is Dictionary and applied.has("events"), "playback executed real command")
	left.close()
	right.close()
	other.close()


static func _failure_and_close(suite: Variant, t: Variant) -> void:
	var session: Variant = suite.make_session([], "scripted")
	var human: Variant = suite.make_session(["enemy", "player"], "scripted")
	if session == null or human == null:
		return
	t.eq(suite.start(human), Result.failure("ai-plan-no-turn"), "pure human session cannot launch")
	var original := Clone.clone_value(session.state)
	session._seed = -1
	var invalid: Dictionary = suite.start(session)
	if not _ok(t, invalid, "invalid private AI seed launches worker"):
		return
	await suite.await_done(invalid.value)
	var failure: Dictionary = session.accept_ai_plan(invalid.value)
	t.ok(not Result.is_ok(failure) and str(failure.get("error", "")).contains("seed"), "worker Result failure reached caller")
	t.ok(session._ais.is_empty() and not session.has_pending_ai(), "worker failure committed nothing")
	Oracle.match_full(t, session.state, original.value, "worker failure preserves true state")
	session._seed = 1
	var removed: Dictionary = suite.start(session)
	if not _ok(t, removed, "start worker after failure"):
		return
	session.cancel_ai_plan()
	t.eq(session.accept_ai_plan(removed.value), Result.failure("ai-plan-stale"), "canceled ticket invalid")
	var closing: Dictionary = suite.start(session)
	if not _ok(t, closing, "start worker after cancel"):
		return
	session.cancel_ai_plan(removed.value)
	t.eq(suite.start(session), Result.failure("ai-plan-busy"), "old page cannot cancel the current job")
	session.close()
	t.eq(suite.start(session), Result.failure("ai-plan-closed"), "close ends planning")
	t.eq(session.accept_ai_plan(closing.value), Result.failure("ai-plan-stale"), "closed ticket invalid")
	Oracle.match_full(t, session.state, original.value, "close kept state readable")
	var old_session: WeakRef = weakref(session)
	session = null
	for job: Variant in [removed.value, closing.value]:
		await suite.await_done(job)
		t.ok(job.discard(), "discard joins completed worker")
		t.ok(job.discard(), "discard is idempotent")
	t.eq(old_session.get_ref(), null, "live/reaped job does not hold the old session")


static func _custom(suite: Variant, t: Variant) -> void:
	var session: Variant = suite.make_session([], "scripted")
	if session == null:
		return
	var original := Ai.get_policy("scripted")
	var calls: Array = []
	var propose := func(_ctx: Dictionary, agent: Dictionary) -> Array:
		calls.append(OS.get_thread_caller_id())
		return [{"cmd": {"kind": "end", "actor": agent.unit}}]
	var score := func(_ctx: Dictionary, _agent: Dictionary, _candidate: Dictionary) -> float: return 1.0
	Ai.register_policy({"id": "scripted", "propose": propose, "score": score})
	var rejected: Dictionary = suite.start(session)
	var called_before_sync := not calls.is_empty()
	var step: Variant = session.step_ai()
	Ai.register_policy(original)
	t.ok(not Result.is_ok(rejected) and str(rejected.get("error", "")).contains("非內建回呼"),
		"custom callback rejected before worker")
	t.ok(not called_before_sync, "worker did not invoke custom callback")
	t.ok(step is Dictionary and step.has("cmd") and not calls.is_empty(), "sync still invokes custom policy")
	for caller in calls:
		t.eq(caller, OS.get_thread_caller_id(), "custom callback stayed on caller thread")
	session.close()


static func _rules_change(suite: Variant, t: Variant) -> void:
	var session: Variant = suite.make_session([], "scripted")
	if session == null:
		return
	var before := Clone.clone_value(session.state)
	var first: Dictionary = suite.start(session)
	if not _ok(t, first, "start work with original rules"):
		return
	var custom := func(_ctx: Dictionary, _cmd: Dictionary) -> Variant: return null
	var previous: Variant = Hooks.command_handler("engagePresence")
	t.ok(previous is Callable, "original command handler available for restoration")
	if not previous is Callable:
		return
	Hooks.register_command("engagePresence", custom)
	await suite.await_done(first.value)
	var rejected_accept: Dictionary = session.accept_ai_plan(first.value)
	var rejected_start: Dictionary = suite.start(session)
	Hooks.register_command("engagePresence", previous)
	t.eq(rejected_accept, Result.failure("ai-plan-custom-rules"), "reject changed foreground rules at acceptance")
	t.eq(rejected_start, Result.failure("ai-plan-custom-rules"), "refuse custom rules before start")
	var second: Dictionary = suite.start(session)
	if not _ok(t, second, "start work after original rules restored"):
		return
	await suite.await_done(second.value)
	if not _ok(t, session.accept_ai_plan(second.value), "accept a plan with original rules"):
		return
	Hooks.register_command("engagePresence", custom)
	var rejected_step: Variant = session.step_ai()
	Hooks.register_command("engagePresence", previous)
	t.eq(rejected_step, Result.failure("ai-plan-custom-rules"), "changed rules cannot replay accepted commands")
	Oracle.match_full(t, session.state, before.value, "guarded replay kept state and RNG")
	t.ok(session.has_pending_ai(), "guard left pending commands available")
	var applied: Variant = session.step_ai()
	t.ok(applied is Dictionary and applied.has("events"), "native rules restoration resumes replay")
	session.close()


static func _ok(t: Variant, reply: Dictionary, label: String) -> bool:
	var ok := Result.is_ok(reply)
	t.ok(ok, label + " " + str(reply.get("error", "")))
	return ok
