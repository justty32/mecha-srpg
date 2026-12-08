extends "res://game/ai/adapters/rules_adapter.gd"

var _metrics: Dictionary


static func counters() -> Dictionary:
	return {"previewCalls": 0, "previewCloneUs": 0, "previewExecutionUs": 0,
		"predictionCalls": 0, "predictionCloneUs": 0, "abilityCheckCalls": 0, "abilityCheckUs": 0}


func _init(db: Variant, snapshot: Variant, metrics: Dictionary) -> void:
	super(db, snapshot)
	_metrics = metrics


func for_snapshot(s: Dictionary) -> RefCounted:
	return get_script().new(_db, s, _metrics)


func preview_command(s: Dictionary, cmd: Dictionary) -> Variant:
	# 分段量原 preview_command 的 clone、命令，再套相同 adapter Result 規約。
	var began := Time.get_ticks_usec()
	var state := Clone.clone_battle_state(s)
	var cloned := Time.get_ticks_usec()
	var reply: Dictionary = Rules.try_command(_ctx(state), cmd)
	var executed := Time.get_ticks_usec()
	_metrics["previewCalls"] += 1
	_metrics["previewCloneUs"] += cloned - began
	_metrics["previewExecutionUs"] += executed - cloned
	return reply if Query.failed(reply) else {"result": reply, "state": state}


func prediction_state(s: Dictionary) -> Dictionary:
	var began := Time.get_ticks_usec()
	var state := super(s)
	_metrics["predictionCalls"] += 1
	_metrics["predictionCloneUs"] += Time.get_ticks_usec() - began
	return state


func check_ability(s: Dictionary, id: String, ability: String, target: Variant = null) -> Variant:
	var began := Time.get_ticks_usec()
	var reply: Variant = super(s, id, ability, target)
	_metrics["abilityCheckCalls"] += 1
	_metrics["abilityCheckUs"] += Time.get_ticks_usec() - began
	return reply
