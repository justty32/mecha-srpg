extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Rules = preload("res://game/rules/index.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Result = preload("res://game/core/result.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")
const Joint = preload("res://tests/godot/sim/joint_graph.gd")

static func run(t: Variant, db: Variant, id: String) -> bool:
	var source := Files.read_json("res://tests/godot/fixtures/scenarios/%s.json" % id)
	var oracle := Oracle.trace(id)
	if not _expect_result(t, source, id + " source") or not _expect_result(t, oracle, id + " oracle"):
		return false
	var fixture: Dictionary = source.value
	if not Joint.audit(t, oracle.value, "replyAliasAudit", fixture.commands.size()):
		return false
	var expected: Dictionary = oracle.value.initial
	var started: Dictionary = Rules.create_battle(db, fixture.setup, fixture.seed)
	if not _expect_result(t, started, id + " create"):
		return false
	var ctx: Dictionary = {"db": db, "s": started.value}
	var begun: Dictionary = Rules.start_battle(ctx)
	if not _expect_result(t, begun, id + " start"):
		return false
	if not Oracle.match_full(t, ctx.s, expected, id + " initial state"):
		return false
	t.eq(fixture.commands.size(), oracle.value.steps.size(), id + " step count")
	if fixture.commands.size() != oracle.value.steps.size():
		return false
	for index in range(fixture.commands.size()):
		var input: Dictionary = fixture.commands[index]
		var cmd: Dictionary = input.get("cmd", input)
		var before: Dictionary = ctx.s.rng.duplicate()
		var expected_before: Dictionary = expected.rng.duplicate()
		var reply: Dictionary = Rules.try_command(ctx, cmd)
		var step: Dictionary = oracle.value.steps[index]
		var applied := Oracle.apply(expected, step.edits)
		var label := "%s #%d" % [id, index]
		var detail := _step_context(cmd, cmd, before, ctx.s.rng, expected_before, expected.rng)
		if not _expect_result(t, applied, label + " oracle delta" + detail):
			return false
		if not Oracle.match_full(t, reply, step.reply, label + " reply", detail):
			return false
		if input.has("reject"):
			t.eq(reply.rejection.code, input.reject, label + " rejection")
		if not Oracle.match_state(t, ctx.s, expected, label, detail):
			return false
		if not Joint.golden(t, ctx.s, reply, expected, step, label, detail):
			return false
	var hashed := EventLog.hash_log(ctx.s.log)
	if not _expect_result(t, hashed, id + " hash"):
		return false
	var legacy := FileAccess.get_file_as_string("res://tests/godot/fixtures/golden/%s.hash" % id).strip_edges()
	t.eq(hashed.value, legacy, id + " legacy hash")
	t.eq(hashed.value, oracle.value.hash, id + " oracle hash")
	return true


static func _step_context(actual_cmd: Variant, expected_cmd: Dictionary, before: Dictionary, after: Dictionary, expected_before: Dictionary, expected_after: Dictionary) -> String:
	return " (actual cmd=%s RNG %s→%s expected cmd=%s RNG %s→%s)" % [actual_cmd, before, after, expected_cmd, expected_before, expected_after]


static func _expect_result(t: Variant, reply: Variant, label: String) -> bool:
	var ok := Result.is_ok(reply)
	t.ok(ok, label if ok else "%s (%s)" % [label, str(reply).left(200)])
	return ok
