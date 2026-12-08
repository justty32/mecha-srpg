extends RefCounted

const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Run = preload("res://game/sim/run.gd")
const Ai = preload("res://game/ai/index.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const ContentDb = preload("res://game/content/content_db.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const ProbeWorker = preload("res://game/sim/probe_worker.gd")
const Job = preload("res://game/sim/session_job.gd")
const Snapshots = preload("res://game/sim/session_plan_snapshot.gd")

var closed := false
var pending_native := false
var _job: Variant
var _ticket: Dictionary = {}
var _serial := 0


func active() -> bool:
	return _job != null


func can_replay() -> bool:
	return not pending_native or Hooks.has_native_registry()


func start(session: Variant) -> Dictionary:
	if closed:
		return Result.failure("ai-plan-closed")
	if not Job.threads_available():
		return Result.failure("ai-plan-threads-unavailable")
	if active() or session._busy:
		return Result.failure("ai-plan-busy")
	if not session._pending.is_empty():
		return Result.failure("ai-plan-pending")
	if session._stalled or session._attempts >= session._max_steps:
		return Result.failure("ai-plan-no-turn")
	var outcome: Variant = session.outcome()
	if Run.failed(outcome):
		return outcome
	var actor: Variant = session.current_actor()
	if Run.failed(actor):
		return actor
	if outcome != null or actor == null or session._human_actor(actor):
		return Result.failure("ai-plan-no-turn")
	if not Job.has_capacity():
		return Result.failure("ai-plan-capacity")
	if not _native(session.content_db, ContentDb) or not _native(session.rules_query, Adapter):
		return Result.failure("ai-plan-custom-context")
	var began := Time.get_ticks_usec()
	var snapshot := Snapshots.capture(session._ais)
	if not Result.is_ok(snapshot):
		return snapshot
	var context: Dictionary = session._plan_context(session.state)
	context["ais"] = snapshot.value
	var policies := Ai.capture_policy_snapshot()
	if not Result.is_ok(policies):
		return policies
	var hooks := Hooks.capture_native_snapshot()
	if not Result.is_ok(hooks):
		return hooks
	var db_data := ProbeWorker.snapshot_db(session.content_db)
	if _has_custom_policy(context, db_data[3].get("aiprofile", {}), policies.value):
		return Result.failure("ai-plan-custom-policy")
	var cloned := Clone.clone_value(context)
	if not Result.is_ok(cloned):
		return cloned
	_serial += 1
	var ticket := _position(session, actor)
	var request := {"context": cloned.value, "db": db_data, "actor": actor, "policies": policies.value, "hooks": hooks.value}
	var launched := Job.launch(request, Time.get_ticks_usec() - began)
	if not Result.is_ok(launched):
		return launched
	_job = launched.value
	_ticket = ticket
	return launched


func accept(session: Variant, job: Variant) -> Dictionary:
	if _job == null or not is_same(job, _job):
		return Result.failure("ai-plan-stale")
	if not job.is_done():
		return Result.failure("ai-plan-not-done")
	var actor: Variant = session.current_actor()
	var outcome: Variant = session.outcome()
	if Run.failed(actor) or Run.failed(outcome) or outcome != null or not session._pending.is_empty() \
			or _ticket != _position(session, actor):
		job.discard()
		_forget()
		return Result.failure("ai-plan-stale")
	if not Hooks.has_native_registry():
		job.discard()
		_forget()
		return Result.failure("ai-plan-custom-rules")
	var result: Dictionary = job._consume()
	_forget()
	if not Result.is_ok(result):
		return result
	var planned: Dictionary = result.value
	session._ais = Snapshots.restore(planned.ais)
	session._round_number = planned.roundNumber
	session._pending = planned.pending
	pending_native = true
	return Result.success(null)


func cancel(expected: Variant = null) -> void:
	if _job != null and (expected == null or is_same(expected, _job)):
		_job.discard()
		_forget()


func _forget() -> void:
	_job = null
	_ticket = {}


func _position(session: Variant, actor: Variant) -> Dictionary:
	var state: Dictionary = session.state
	var events: Array = state.log.events
	return {"serial": _serial, "actor": actor, "round": state.round, "attempts": session._attempts,
		"logSize": events.size(), "logOffset": state.log.get("seqOffset", 0),
		"lastSeq": events[-1].seq if not events.is_empty() else null,
		"rngState": state.rng.state, "rngInc": state.rng.inc}


static func _native(object: Variant, script: Script) -> bool:
	return object is RefCounted and object.get_script() == script


static func _has_custom_policy(context: Dictionary, profiles: Dictionary, native: Dictionary) -> bool:
	var custom := Ai.policy_ids().filter(func(id: String) -> bool: return not native.has(id))
	if custom.is_empty():
		return false
	for profile: Dictionary in profiles.values():
		if profile.policy in custom:
			return true
	for slot in context.state.factions.keys():
		if slot in context.human:
			continue
		var profile: Dictionary = context.slotProfiles.get(slot, {})
		if profile.get("policy", "tactical") in custom:
			return true
		for id in context.unitPolicies.get(slot, {}).values():
			if id in custom:
				return true
		var ai: Dictionary = context.ais.get(slot, {})
		if ai.get("defaultPolicy") in custom:
			return true
		for agent: Dictionary in ai.get("agents", {}).values():
			if agent.policy in custom:
				return true
	return false
