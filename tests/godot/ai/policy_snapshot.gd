extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Policy = preload("res://game/ai/policy.gd")
const Result = preload("res://game/core/result.gd")


static func run(t: Variant) -> bool:
	var captured := Ai.capture_policy_snapshot()
	t.ok(Result.is_ok(captured), "capture seven native policy configurations")
	if not Result.is_ok(captured):
		return false
	t.eq(captured.value.size(), 7, "complete native registry")
	var original: Dictionary = Ai.get_policy("tactical")
	var configs: Array = [captured.value.duplicate(true), captured.value.duplicate(true)]
	configs[0].tactical["snapshotProbe"] = 0.25
	configs[1].tactical["snapshotProbe"] = 0.75
	var ready := Semaphore.new()
	var release := Semaphore.new()
	var workers: Array[Thread] = []
	for config: Dictionary in configs:
		var thread := Thread.new()
		var started := thread.start(_worker.bind(config, ready, release), Thread.PRIORITY_LOW)
		t.eq(started, OK, "start private policy worker")
		if started == OK:
			workers.append(thread)
	for thread: Thread in workers:
		ready.wait()
	var replacement := original.duplicate()
	replacement["snapshotProbe"] = 2.0
	Ai.register_policy(replacement)
	t.eq(Ai.get_policy("tactical").snapshotProbe, 2.0, "global registration remains immediate")
	t.eq(Policy.thread_registry_count(), workers.size(), "both private registries remain alive")
	for thread: Thread in workers:
		release.post()
	for index: int in workers.size():
		var reply: Variant = workers[index].wait_to_finish()
		t.ok(reply is Dictionary, "worker returned result")
		if not reply is Dictionary:
			continue
		t.ok(reply.installed and reply.native and reply.duplicate_rejected, "native install and duplicate rejection")
		t.eq(reply.value, configs[index].tactical.snapshotProbe, "global change did not alter thread snapshot")
		t.eq(reply.fallback, reply.value, "unknown policy falls back within private registry")
	Ai.register_policy(original)
	t.eq(Policy.thread_registry_count(), 0, "all joined workers clear their registries")
	_rejections(t, captured.value, original)
	return true


static func _worker(config: Dictionary, ready: Semaphore, release: Semaphore) -> Dictionary:
	var installed := Ai.install_policy_snapshot(config)
	var duplicate := Ai.install_policy_snapshot(config)
	ready.post()
	release.wait()
	var policy := Ai.get_policy("tactical")
	var reply := {"installed": Result.is_ok(installed), "duplicate_rejected": not Result.is_ok(duplicate),
		"native": Policy.uses_native_callbacks(policy), "value": policy.get("snapshotProbe"),
		"fallback": Ai.get_policy("unknown-snapshot-policy").get("snapshotProbe")}
	Ai.clear_policy_snapshot()
	return reply


static func _rejections(t: Variant, config: Dictionary, original: Dictionary) -> void:
	t.ok(not Result.is_ok(Ai.install_policy_snapshot({})), "incomplete snapshot rejected")
	var invalid := config.duplicate(true)
	invalid.tactical["propose"] = _custom
	t.ok(not Result.is_ok(Ai.install_policy_snapshot(invalid)), "snapshot callback rejected")
	invalid = config.duplicate(true)
	invalid.tactical["nested"] = {"callback": _custom}
	t.ok(not Result.is_ok(Ai.install_policy_snapshot(invalid)), "nested callback rejected by pure value clone")
	invalid = config.duplicate(true)
	invalid.tactical["id"] = "other"
	t.ok(not Result.is_ok(Ai.install_policy_snapshot(invalid)), "snapshot identity mismatch rejected")
	var custom := original.duplicate()
	custom["propose"] = _custom
	Ai.register_policy(custom)
	t.ok(not Result.is_ok(Ai.capture_policy_snapshot()), "custom global callback cannot enter background worker")
	Ai.register_policy(original)
	t.ok(Result.is_ok(Ai.capture_policy_snapshot()), "restored native callback is accepted")
	t.eq(Policy.thread_registry_count(), 0, "rejected snapshots leave no thread registry")


static func _custom(_context: Dictionary, _agent: Dictionary) -> Array:
	return []
