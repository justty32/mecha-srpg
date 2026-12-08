extends RefCounted

const Text = preload("res://game/ui/battle/text.gd")

static func build(session: Variant) -> Dictionary:
	var s: Dictionary = session.state
	var rt: Dictionary = s.get("rt", {})
	var slot: String = session.player_slot
	var exits: Array = session.query.exits_for(s, slot)
	var retreat: Array = session.query.retreat_cells_for(s, slot)
	var objectives: Array = rt.get("objectives", [])
	if objectives.is_empty():
		objectives = [{"kind": "eliminate", "params": {}, "for": slot, "onComplete": "win"}]
	var own: Array = []
	for objective: Dictionary in objectives:
		if objective["for"] != slot:
			continue
		var p: Dictionary = objective.params
		var ids: Array = p.get("units", []).duplicate()
		if p.has("unit") and p.unit not in ids:
			ids.append(p.unit)
		var names: Array[String] = []
		var public_targets: Array = []
		for id: String in ids:
			var u: Dictionary = s.units.get(id, {})
			var public_name: bool = not u.is_empty() and (u.owner == slot or id in s.knowledge.get(slot, {}).get("visible", []) or rt.get("presences", {}).has(id))
			names.append(Text.unit_name(session.db, s, id, u.get("owner") == slot) if public_name else "指定目標")
			if public_name: public_targets.append({"id": id, "owner": u.owner, "name": names[-1]})
		var targets: String = "、".join(names) if not names.is_empty() else "指定目標"
		var goal: String = ""
		var goal_exits: Array = session.query.exits_for(s, objective["for"])
		var goal_retreat: Array = session.query.retreat_cells_for(s, objective["for"])
		var exit_goal: String = "抵達明列出口格" if not goal_exits.is_empty() else "到地圖邊界撤離點使用「撤離」（僅抵達邊界不算完成）"
		if not goal_exits.is_empty() and not goal_retreat.is_empty():
			exit_goal += "或使用「撤離」"
		elif rt.get("noRetreat", false):
			exit_goal = ("抵達明列出口格（本場禁止撤離）" if not goal_exits.is_empty() else "完成撤離（本場無明列出口且禁止撤離，尚未撤離的單位無法達成）")
		elif goal_retreat.is_empty() and goal_exits.is_empty():
			exit_goal = "完成撤離（本陣營無出口且無可用撤離格，尚未撤離的單位無法達成）"
		if objective.kind == "escort" and (public_targets.size() != ids.size() or public_targets.any(func(t: Dictionary) -> bool: return t.owner != objective["for"])):
			var capabilities: Array[String] = []
			for target: Dictionary in public_targets:
				var cells: Array = session.query.retreat_cells_for(s, target.owner)
				capabilities.append("%s：%s可用撤離格" % [target.name, "無" if cells.is_empty() else "有"])
			exit_goal = ("抵達任務陣營的明列出口格，或完成撤離" if not goal_exits.is_empty() else "完成撤離（本任務陣營無明列出口）") + "（各目標須依所屬陣營的可用撤離格使用「撤離」，任務出口不保證可撤離；已撤離的目標仍視為達成%s%s%s）" % ["；本場禁止撤離" if rt.get("noRetreat", false) else "", "；" + "；".join(capabilities) if not capabilities.is_empty() else "", "；未公開目標的撤離能力未知" if public_targets.size() != ids.size() else ""]
		match objective.kind:
			"eliminate": goal = "擊敗或擊退所有敵軍（使其失去作戰能力，含撤離、被俘）"
			"survive": goal = "存活至第 %s 輪輪末" % p.get("rounds", "未設定")
			"killTarget": goal = "擊殺%s（所有指定目標均須死亡）" % targets
			"capture": goal = "捕獲%s並歸我方控制" % targets
			"reachExit": goal = "使我方的%s%s" % [targets, exit_goal]
			"escort": goal = "護送%s全部存活並%s；各目標依所屬陣營可用撤離格使用「撤離」，任務出口不保證可撤離；已撤離目標視為達成" % [targets, exit_goal]
			"hold":
				var zone: Array = p.get("zone", [])
				var area: String = "指定區域（%s）" % "；".join(zone.map(func(at: Dictionary) -> String: return "%s,%s" % [at.x, at.y])) if p.has("zone") else "戰場"
				goal = "連續守住%s %s 輪（每輪末有己方作戰單位且無敵對作戰單位）" % [area, p.get("rounds", "未設定")]
		own.append({"effect": objective.onComplete, "text": goal})
	if own.is_empty():
		own.append({"effect": "win", "text": "其他目標尚未定局時，保持我方作戰單位存活，擊退所有敵軍（至少一個已撤離）。"})
	return {"objectives": own, "retreat": "本場禁止撤離。" if rt.get("noRetreat", false) else ("本陣營無可用撤離格。" if retreat.is_empty() else "每台各自到%s使用「撤離」；是否完成任務依本場目標判定。" % ("明列出口格" if not exits.is_empty() else "地圖邊界撤離點")), "timeout": "第 %s 輪輪末仍無目標決定勝負：平局（超時）。" % rt.maxRounds if rt.get("maxRounds") != null else ""}
