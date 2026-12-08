extends RefCounted

const CallGuard = preload("res://game/rules/call_guard.gd")
const ModuleCache = preload("res://game/rules/module_cache.gd")
const Objectives = preload("res://game/rules/objectives.gd")
const Result = preload("res://game/core/result.gd")

static func run(t: Variant) -> bool:
	_wave(t, "part-hits", ["movement", "resistance"])
	_wave(t, "aim", ["defense", "effects"])
	var ctx := {"s": {"rt": {"outcome": null}}}
	var failure: Variant = Objectives.defer_battle_end(ctx, func() -> Dictionary:
		return Result.failure("intentional failure"))
	t.ok(not Result.is_ok(failure), "Deferred callback error propagates")
	t.ok(Objectives._deferred._threads.is_empty(), "Deferred callback error reclaims guard bucket")
	return true

static func _wave(t: Variant, module: String, separate_modules: Array) -> void:
	var ready := Semaphore.new()
	var release := Semaphore.new()
	var guard := CallGuard.new()
	var shared_state := {}
	var workers: Array[Thread] = []
	for other: String in separate_modules:
		var worker := Thread.new()
		var started := worker.start(_worker.bind(ready, release, guard, shared_state, module, other))
		t.eq(started, OK, "Start concurrent rules worker")
		if started == OK:
			workers.append(worker)
	for worker: Thread in workers:
		ready.wait()
	for worker: Thread in workers:
		release.post()
	var first_script: Variant = null
	for worker: Thread in workers:
		var completed: Dictionary = worker.wait_to_finish()
		t.ok(completed.entered and completed.reentrant and completed.cleaned, "Per-thread reentry guard")
		t.ok(completed.shared is Script and completed.other is Script, "Both concurrent module loads succeed")
		if first_script == null:
			first_script = completed.shared
		else:
			t.ok(is_same(first_script, completed.shared), "Cold concurrent requests publish the same script")
	t.ok(guard._threads.is_empty(), "Joined workers reclaimed all guard buckets")

static func _worker(ready: Semaphore, release: Semaphore, guard: CallGuard, state: Dictionary, module: String, other: String) -> Dictionary:
	var entered: Variant = guard.enter(state)
	var reentrant: bool = guard.enter(state) == null
	ready.post()
	release.wait()
	var shared: Variant = ModuleCache.resolve_module(module)
	var separate: Variant = ModuleCache.resolve_module(other)
	if entered != null:
		guard.leave()
	return {"entered": entered != null, "reentrant": reentrant, "cleaned": guard.find(state) == null,
		"shared": shared, "other": separate}
