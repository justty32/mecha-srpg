extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")

static func policy() -> Dictionary:
	return {"id": "scripted", "band": 1, "propose": propose, "score": score, "onExecuted": on_executed}


static func _step(agent: Dictionary) -> float:
	var step: Variant = agent.memory.get("step")
	return step if step is int or step is float else 0.0


static func propose(_ctx: Dictionary, agent: Dictionary) -> Variant:
	var steps: Array = agent.memory.get("script", [])
	var step := _step(agent)
	var cmd: Dictionary = {"kind": "end", "actor": agent.unit}
	if step >= 0 and step < steps.size() and floorf(step) == step and steps[int(step)] != null:
		var copied := Clone.clone_value(steps[int(step)])
		if not Result.is_ok(copied):
			return copied
		cmd = copied.value
		cmd["actor"] = agent.unit
	return [{"cmd": cmd}]


static func score(ctx: Dictionary, _agent: Dictionary, _candidate: Dictionary) -> float:
	return ctx.params.get("scriptedScore", 1)


static func on_executed(agent: Dictionary, _candidate: Dictionary) -> void:
	agent.memory["step"] = _step(agent) + 1
