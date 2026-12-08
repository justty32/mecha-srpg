extends RefCounted

const Oracle = preload("res://tests/godot/sim/oracle.gd")
const Clone = preload("res://game/core/clone_state.gd")


static func audit(t: Variant, meta: Dictionary, key: String, count: int) -> bool:
	var value: Variant = meta.get(key)
	var valid: bool = value is Dictionary and value.get("snapshots") == count
	t.ok(valid, "source joint graph audit " + key)
	return valid


static func golden(t: Variant, actual_state: Dictionary, actual_reply: Dictionary, expected_state: Dictionary,
		record: Dictionary, label: String, detail: String) -> bool:
	if not record.has("replyEventIndices"):
		t.ok(false, label + " missing reply event identity indices")
		return false
	var expected_reply: Dictionary = record.reply.duplicate()
	if expected_reply.ok:
		var linked: Array = []
		for position: Variant in record.replyEventIndices:
			if not (position is int or position is float) or position < 0 or position >= expected_state.log.events.size():
				t.ok(false, label + " invalid reply event identity index")
				return false
			linked.append(expected_state.log.events[int(position)])
		expected_reply.events = linked
	return Oracle.match_full(t, {"state": actual_state, "reply": actual_reply},
		{"state": expected_state, "reply": expected_reply}, label + " state/reply joint graph", detail)


static func session(t: Variant, actual_state: Dictionary, actual_step: Variant, actual_notification: Variant,
		expected_state: Dictionary, record: Dictionary, label: String, detail: String) -> bool:
	if not record.has("notification"):
		t.ok(false, label + " missing source notification graph")
		return false
	return Oracle.match_full(t,
		{"state": actual_state, "step": actual_step, "notification": actual_notification},
		{"state": expected_state, "step": record.step, "notification": record.notification},
		label + " state/step/notification joint graph", detail)


static func run(t: Variant) -> bool:
	var event := {"type": "Example", "payload": {"unit": "a"}}
	var step := {"events": [event], "cmd": {"kind": "end", "actor": "a"}}
	var graph := {"state": {"events": [event]}, "step": step, "notification": step}
	var copied := Clone.clone_value(graph)
	t.ok(copied.ok, "joint graph fixture clones")
	if not copied.ok:
		return false
	t.eq(Oracle.first_diff(copied.value, graph), "", "joint event and notification references preserved")
	copied.value.step.events[0] = event.duplicate(true)
	t.ok(not Oracle.first_diff(copied.value, graph).is_empty(), "equal-value detached event must fail")
	copied = Clone.clone_value(graph)
	copied.value.notification = copied.value.step.duplicate()
	t.ok(not Oracle.first_diff(copied.value, graph).is_empty(), "equal-value detached notification must fail")
	return true
