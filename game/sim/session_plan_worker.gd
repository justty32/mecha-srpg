extends RefCounted

const Result = preload("res://game/core/result.gd")
const ContentDb = preload("res://game/content/content_db.gd")
const Ai = preload("res://game/ai/index.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Run = preload("res://game/sim/run.gd")
const Plan = preload("res://game/sim/session_plan.gd")
const Snapshots = preload("res://game/sim/session_plan_snapshot.gd")


static func run(request: Dictionary, canceled: Callable) -> Dictionary:
	var began := Time.get_ticks_usec()
	var timings: Dictionary = {"workerStartedUs": began}
	var reply: Variant = _build_plan(request, canceled, timings)
	Ai.clear_policy_snapshot()
	Ai.clear_objective_snapshot_thread_cache()
	Hooks.clear_thread_snapshot()
	timings["workerUs"] = Time.get_ticks_usec() - began
	return {"reply": reply if reply is Dictionary and reply.has("ok") else Result.failure("ai-plan-worker-failed"),
		"timings": timings}


static func _build_plan(request: Dictionary, canceled: Callable, timings: Dictionary) -> Variant:
	if canceled.call():
		return Result.failure("ai-plan-canceled")
	timings["policyInstallStartedUs"] = Time.get_ticks_usec()
	var installed := Ai.install_policy_snapshot(request.policies)
	timings["policyInstallEndedUs"] = Time.get_ticks_usec()
	if not Result.is_ok(installed):
		return installed
	timings["hooksInstallStartedUs"] = Time.get_ticks_usec()
	var hooked := Hooks.install_native_snapshot(request.hooks)
	timings["hooksInstallEndedUs"] = Time.get_ticks_usec()
	if not Result.is_ok(hooked):
		return hooked
	var source: Array = request.db
	timings["dbCreateStartedUs"] = Time.get_ticks_usec()
	var made := ContentDb.create_content_db(source[0], source[1], source[2], source[3])
	timings["dbCreateEndedUs"] = Time.get_ticks_usec()
	if not Result.is_ok(made):
		return made
	var context: Dictionary = request.context
	context["ais"] = Snapshots.restore(context.ais)
	var query := Adapter.create_rules_query(made.value)
	if canceled.call():
		return Result.failure("ai-plan-canceled")
	timings["planningStartedUs"] = Time.get_ticks_usec()
	var ready: Variant = Plan.prepare(context, query)
	if Run.failed(ready):
		return ready
	var planned := Plan.plan(context, request.actor, made.value, query, canceled)
	timings["planningEndedUs"] = Time.get_ticks_usec()
	if not Result.is_ok(planned):
		return planned
	if canceled.call():
		return Result.failure("ai-plan-canceled")
	var snapshot := Snapshots.capture(context.ais)
	if not Result.is_ok(snapshot):
		return snapshot
	return Result.success({"pending": planned.value, "ais": snapshot.value, "roundNumber": context.roundNumber})
