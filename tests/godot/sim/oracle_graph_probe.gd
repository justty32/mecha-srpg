extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")


static func run(t: Variant) -> bool:
	var shared := {"value": 3}
	var left := {"a": shared, "b": shared}
	var expected_child := {"value": 3}
	var right := {"a": expected_child, "b": expected_child}
	var distinct := {"a": {"value": 3}, "b": {"value": 3}}
	t.eq(Oracle.first_diff(left, right), "", "same shared topology across separate graphs")
	t.eq(Oracle.first_diff(distinct, distinct.duplicate(true)), "", "equal content containers remain distinct")
	t.ok(Oracle.first_diff(left, distinct).begins_with("$.b 別名"), "native alias collapsed distinct expected containers")
	t.ok(Oracle.first_diff(distinct, left).begins_with("$.b 別名"), "native distinct containers split expected alias")

	var edited := {"items": []}
	var apply := Oracle.apply(edited, [
		{"path": ["item"], "value": shared}, {"path": ["items"], "append": [shared]}])
	t.ok(Result.is_ok(apply), "apply graph delta")
	if not Result.is_ok(apply):
		return false
	t.ok(is_same(edited.item, edited.items[0]), "edits preserve alias between replacement and append")
	t.ok(not is_same(edited.item, shared), "applied edit detached from oracle")
	var invalid := Oracle.apply(edited, [
		{"path": ["temporary"], "value": 42}, {"path": ["bad"], "value": RefCounted.new()}])
	t.ok(not Result.is_ok(invalid) and not edited.has("temporary"), "invalid edit graph fails before applying any edits")
	var started := Time.get_ticks_usec()
	var loaded := Oracle.trace("formal")
	if not Result.is_ok(loaded):
		t.eq(loaded.get("error"), null, "read formal graph fixture")
		return false
	var fixture_us := Time.get_ticks_usec() - started
	var state: Dictionary = loaded.value.initial
	started = Time.get_ticks_usec()
	for record in loaded.value.steps:
		state.log.events.append_array(record.step.events)
		var applied := Oracle.apply(state, record.edits)
		if not Result.is_ok(applied):
			t.eq(applied.get("error"), null, "formal graph reconstruction")
			return false
	var apply_us := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	var copied := Clone.clone_value(state)
	if not Result.is_ok(copied):
		t.eq(copied.get("error"), null, "formal graph clone")
		return false
	var clone_us := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	t.eq(Oracle.first_diff(copied.value, state), "", "formal reconstructed graph exact values and topology")
	var diff_us := Time.get_ticks_usec() - started
	print("SIM_GRAPH_BENCH fixture_us=", fixture_us, " apply_us=", apply_us, " clone_us=", clone_us,
		" diff_us=", diff_us, " events=", state.log.events.size(), " steps=", loaded.value.steps.size())
	return true
