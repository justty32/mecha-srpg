extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")
const Values = preload("res://game/ai/score_math.gd")

static func preview_outcome(q: Variant, view: Dictionary, cmd: Dictionary, move: Variant = null, tries: float = Values.DEFAULTS.tries, inspect: Callable = Callable()) -> Dictionary:
	var outcome := {"damage": {}, "killed": [], "hitRuns": 0, "runs": 0}
	var state := view
	if move != null:
		var path: Variant = q.path_to(view, cmd.actor, move)
		if Query.failed(path):
			return path
		if path == null:
			return outcome
		var moved: Variant = q.preview_command(view, {"kind": "move", "actor": cmd.actor, "path": path})
		if Query.failed(moved):
			return moved
		if Query.failed(moved.result):
			return moved.result
		if not moved.result.ok:
			return outcome
		state = moved.state
	var samples: float = tries + (1 if Query.unit(state, cmd.actor).get("controlMode") == "scripted" else 0)
	for i: int in range(ceili(samples)):
		var seed: int = Values.DEFAULTS.scriptedPreviewSeed if i == tries else Values.DEFAULTS.previewSeed + i
		var rng := Rng.create_rng(seed, Values.DEFAULTS.previewStream)
		if not Result.is_ok(rng):
			return rng
		var sample := state.duplicate()
		sample["rng"] = rng.value
		var preview: Variant = q.preview_command(sample, cmd)
		if Query.failed(preview):
			return preview
		if Query.failed(preview.result):
			return preview.result
		outcome["runs"] += 1
		if not preview.result.ok:
			continue
		if inspect.is_valid():
			var error: Variant = inspect.call(preview, state)
			if Query.failed(error):
				return error
		var events: Array = preview.result.events
		var hit := events.any(func(e: Dictionary) -> bool: return e.type == "Hit")
		if hit:
			outcome["hitRuns"] += 1
		for event: Dictionary in events:
			var unit: Variant = event.payload.get("unit")
			if not unit is String:
				continue
			if event.type == "UnitDied" and unit not in outcome.killed:
				outcome.killed.append(unit)
			var amount: Variant = event.payload.get("amount")
			if hit and event.type == "LayerDamaged" and (amount is float or amount is int):
				outcome.damage[unit] = float(outcome.damage.get(unit, 0)) + amount
	if outcome.hitRuns > 0:
		var damage: Dictionary = {}
		for id: String in Query.keys(outcome.damage):
			damage[id] = float(outcome.damage[id]) / outcome.hitRuns
		outcome["damage"] = damage
	outcome.killed.sort_custom(Query.utf16_less)
	return outcome
