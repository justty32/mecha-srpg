extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")


static func replay(db: Variant, setup: Dictionary, seed: Variant, commands: Array) -> Dictionary:
	var created: Dictionary = Rules.create_battle(db, setup, seed)
	if not Result.is_ok(created):
		return created
	var state: Dictionary = created.value
	var ctx: Dictionary = {"db": db, "s": state}
	var started: Dictionary = Rules.start_battle(ctx)
	if not Result.is_ok(started):
		return started
	for index in range(commands.size()):
		var cmd: Dictionary = commands[index]
		var reply: Dictionary = Rules.try_command(ctx, cmd)
		if Run.failed(reply):
			return reply
		if not reply.ok:
			var copied := Clone.clone_value(cmd)
			if not Result.is_ok(copied):
				return copied
			var code: String = reply.rejection.code
			var error := Result.failure("重播指令 #%d 被拒絕：%s" % [index, code])
			error.merge({"index": index, "command": copied.value, "code": code})
			return error
	return Result.success(state)


static func verify_replay(db: Variant, run: Dictionary) -> Dictionary:
	var replayed := replay(db, run.setup, run.seed, run.commands)
	if not Result.is_ok(replayed):
		return replayed
	var hashed := EventLog.hash_log(replayed.value.log)
	if not Result.is_ok(hashed):
		return hashed
	return Result.success({"ok": hashed.value == run.hash, "hash": hashed.value})


static func rerun_ai_and_compare(opts: Dictionary, expected: Array) -> Dictionary:
	var run := Run.run_battle(opts)
	if not Result.is_ok(run):
		return run
	var actual: Array = run.value.commands
	for index in range(maxi(actual.size(), expected.size())):
		if index >= actual.size() or index >= expected.size() \
				or expected[index] == null or Undefined.is_undefined(expected[index]):
			return Result.success({"ok": false, "firstDiff": index})
		var lhs := EventLog.canonical_json(actual[index])
		if not Result.is_ok(lhs):
			return lhs
		var rhs := EventLog.canonical_json(expected[index])
		if not Result.is_ok(rhs):
			return rhs
		if lhs.value != rhs.value:
			return Result.success({"ok": false, "firstDiff": index})
	return Result.success({"ok": true, "firstDiff": null})
