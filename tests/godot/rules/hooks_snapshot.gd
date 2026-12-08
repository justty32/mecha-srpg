extends RefCounted

const Hooks = preload("res://game/rules/hooks.gd")
const Snapshots = preload("res://game/rules/hooks_snapshot.gd")
const Result = preload("res://game/core/result.gd")


static func run(t: Variant) -> bool:
	var captured := Hooks.capture_native_snapshot()
	t.ok(Result.is_ok(captured), "capture original rule tables")
	t.ok(Hooks.has_native_registry(), "native predicate accepts original callbacks")
	if not Result.is_ok(captured):
		return false
	var invalid: Dictionary = captured.value.duplicate(true)
	invalid.commands["snapshot-custom"] = _custom_command
	t.eq(Hooks.install_native_snapshot(invalid), Result.failure("ai-plan-custom-rules"), "reject forged callback table")
	t.eq(Snapshots.thread_count(), 0, "rejection installs no thread table")
	var kind: String = captured.value.commands.keys()[0]
	var ready := Semaphore.new()
	var release := Semaphore.new()
	var threads: Array[Thread] = []
	for index: int in 2:
		var thread := Thread.new()
		var error := thread.start(_worker.bind(captured.value.duplicate(true), kind, ready, release), Thread.PRIORITY_LOW)
		t.eq(error, OK, "start isolated rule worker")
		if error == OK:
			threads.append(thread)
	for thread: Thread in threads:
		ready.wait()
	t.eq(Snapshots.thread_count(), threads.size(), "two overlapping rule registries")
	Hooks.register_command(kind, _custom_command)
	t.ok(not Hooks.has_native_registry(), "native predicate rejects replaced command")
	t.eq(Hooks.command_handler(kind).call({}, {}), "global-only", "global registration immediately visible to main")
	t.eq(Hooks.capture_native_snapshot(), Result.failure("ai-plan-custom-rules"), "changed command rejects new async capture")
	Hooks.register_verb("snapshot-custom", _custom_verb)
	Hooks.on_signal("snapshot-custom", "handler", 1, _custom_signal)
	var context := {"hits": 0}
	Hooks.dispatch_signal(context, "snapshot-custom", {})
	t.eq(context.hits, 1, "main custom signal remains callable")
	for thread: Thread in threads:
		release.post()
	for thread: Thread in threads:
		var output: Variant = thread.wait_to_finish()
		t.ok(output is Dictionary, "rule worker returns after cleanup")
		if output is Dictionary:
			t.ok(output.installed and output.duplicate_rejected and output.native_command, "worker keeps original command callbacks")
			t.eq(output.hits, 0, "global custom signal cannot enter native worker")
			t.eq(output.failure, Result.failure("intentional-body-failure"), "body failure preserved through cleanup")
	t.eq(Snapshots.thread_count(), 0, "every failed worker body clears registry")
	Hooks._activate_modules(Hooks.REGISTRATION_ORDER)
	t.ok(Result.is_ok(Hooks.capture_native_snapshot()), "restored native tables accepted")
	t.ok(Hooks.has_native_registry(), "native predicate accepts restored callbacks")
	Hooks.register_verb("snapshot-custom", _custom_verb)
	t.ok(not Result.is_ok(Hooks.capture_native_snapshot()), "custom verb alone rejects capture")
	Hooks._activate_modules(Hooks.REGISTRATION_ORDER)
	Hooks.on_signal("snapshot-custom", "handler", 1, _custom_signal)
	t.ok(not Result.is_ok(Hooks.capture_native_snapshot()), "custom signal alone rejects capture")
	Hooks._activate_modules(Hooks.REGISTRATION_ORDER)
	return true


static func _worker(snapshot: Dictionary, kind: String, ready: Semaphore, release: Semaphore) -> Dictionary:
	var installed := Hooks.install_native_snapshot(snapshot)
	var duplicate := Hooks.install_native_snapshot(snapshot)
	ready.post()
	release.wait()
	var context := {"hits": 0}
	Hooks.dispatch_signal(context, "snapshot-custom", {})
	var output := {"installed": Result.is_ok(installed), "duplicate_rejected": not Result.is_ok(duplicate),
		"native_command": Hooks.command_handler(kind) == snapshot.commands[kind], "hits": context.hits,
		"failure": _body()}
	Hooks.clear_thread_snapshot()
	return output


static func _body() -> Variant:
	return Result.failure("intentional-body-failure")


static func _custom_command(_context: Dictionary, _command: Dictionary) -> Variant:
	return "global-only"


static func _custom_verb(_context: Dictionary, _action: Dictionary, _hook_context: Dictionary) -> Variant:
	return null


static func _custom_signal(context: Dictionary, _payload: Dictionary) -> Variant:
	context.hits += 1
	return null
