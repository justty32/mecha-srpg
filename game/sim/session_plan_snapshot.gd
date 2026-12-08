extends RefCounted

const Result = preload("res://game/core/result.gd")
const Strategy = preload("res://game/ai/strategy.gd")


# 以純資料傳遞預設策略。Callable 和策略實例永遠留在產生的執行緒。
static func capture(ais: Dictionary) -> Dictionary:
	var snapshots: Dictionary = {}
	for slot: String in ais:
		var original: Dictionary = ais[slot]
		var strategy: Variant = original.get("strategy")
		if not strategy is RefCounted or strategy.get_script() != Strategy:
			return Result.failure("ai-plan-custom-strategy")
		var snapshot := original.duplicate()
		snapshot["strategy"] = {"id": strategy.id, "intent": strategy._intent, "engagements": strategy._engagements}
		snapshots[slot] = snapshot
	return Result.success(snapshots)


static func restore(snapshots: Dictionary) -> Dictionary:
	var ais: Dictionary = {}
	for slot: String in snapshots:
		var snapshot: Dictionary = snapshots[slot]
		var strategy := Strategy.new()
		strategy.id = snapshot.strategy.id
		strategy._intent = snapshot.strategy.intent
		strategy._engagements = snapshot.strategy.engagements
		var ai := snapshot.duplicate()
		ai["strategy"] = strategy
		ais[slot] = ai
	return ais
