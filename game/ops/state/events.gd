extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const NumberText = preload("res://game/core/number_text.gd")
const EVENT_TYPES := ["DayStart", "DaySummary", "RiftPhase", "PlaceBlighted", "PlaceReclaimed", "Arrived", "Encounter", "EventOffered", "Chosen", "JobDone", "WearWarning", "BrokeLoose", "Sustained", "Stiffened", "Mounted", "MyceliumOvergrown", "Suppressed", "Devoured", "MoltStarted", "Molted", "Brooded", "Mutated", "Accompanied", "NodeMastered", "WagePaid", "WageOwed", "InterestPosted", "Posted", "ContractOffered", "ContractAccepted", "ContractDone", "ContractFailed", "ContractCancelled", "ContractExpired", "Hired", "Left", "Died", "BattleResolved", "AbilityGained", "SoulAwakened", "Woken", "Named", "CampaignEnd", "LostMech", "CampaignStarted", "OpsEffectApplied", "CarcassSalvaged", "SalvageGained", "SalvageStashed", "Resupplied", "DebtArrears", "DebtCured", "MechSeized", "DebtCleared", "SeleneEmbargo", "DebtDemand", "DebtCollection", "DebtUltimatum", "DebtBorrowed"]

static func event_ref(event: Dictionary) -> String:
	return "event-%s" % int(event.seq)

static func _safe_integer(v: Variant) -> bool:
	return NumberText.is_safe_integer(v)

static func emit(s: Dictionary, type: String, payload: Dictionary = {}) -> Dictionary:
	for key in payload:
		var v: Variant = payload[key]
		if key in ["cell", "loc"] and v is Dictionary:
			var cell: Variant = v if key == "cell" else v.get("cell")
			if cell is Dictionary and _safe_integer(cell.get("x")) and _safe_integer(cell.get("y")) and (key == "cell" or v.get("map") is String and v.get("region") is String):
				continue
		if not (v is String or (v is int or v is float) and is_finite(float(v))):
			return Result.failure("事件 payload.%s 只准 id 與有限數字" % key)
	var cloned := Clone.clone_value(payload)
	if not Result.is_ok(cloned): return cloned
	var event := {"seq": s.log.size(), "day": s.clock.day, "type": type, "payload": cloned.value}
	s.log.append(event)
	return Result.success(event)
