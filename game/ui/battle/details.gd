extends RefCounted

static func unit_text(unit: Variant) -> String:
	if unit == null or unit.is_empty():
		return "選取單位查看詳情"
	var lines: Array[String] = [unit.name, "%s · %s · %s" % ["我方" if unit.side == "self" else "敵方", unit.status, "最後所見（第 %s 輪）" % unit.seenRound if unit.stale else "即時情報"]]
	lines.append("%s · %s" % [unit.get("frameClassName", ""), unit.get("movementName", "")])
	if unit.has("familyName"): lines.append("怪獸家族：" + unit.familyName)
	lines.append_array(unit.get("ecologyNotes", []))
	if unit.has("presenceNote"): lines.append(unit.presenceNote)
	if unit.has("auraNote"): lines.append(unit.auraNote)
	if unit.has("defenseNote"): lines.append(unit.defenseNote)
	if unit.has("movement"):
		var m: Dictionary = unit.movement
		lines.append("本回合移動：剩 %s／上限 %s · 已花 %s" % [m.remaining, m.effective, m.spent])
		lines.append("平地約 %s 格 · AP %s · 移動部位完整度 %s%%\n負載 %s／%s · 負載扣減 %s" % [m.reachableBudget, m.apRemaining, snappedf(m.integrity * 100, 0.1), m.mass, m.capacity if m.capacity != null else "無上限", m.loadPenalty])
	for pool: Dictionary in unit.pools:
		lines.append("%s  %s／%s" % [pool.name, pool.cur, pool.max if is_finite(pool.max) else "∞"])
	for person: Dictionary in unit.persons:
		lines.append("乘員：%s · %s" % [person.name, person.role])
	for effect: Dictionary in unit.effects:
		lines.append("%s ×%s · %s" % [effect.name, effect.stacks, "%s回合" % effect.remaining if effect.remaining != null else "持續"])
	lines.append("\n部位與防護")
	for part: Dictionary in unit.parts:
		lines.append("%s%s" % [part.name, " · 已損毀" if part.broken else ""])
		for layer: Dictionary in part.layers:
			lines.append("　%s%s  %s／%s" % ["◆" if layer.structural else "◇", layer.type, layer.hp if layer.hp != null else "？", layer.max])
		if part.has("functions") and not part.functions.is_empty(): lines.append("　功能：" + "、".join(part.functions))
		for component: Dictionary in part.get("components", []):
			lines.append("　%s 配件：%s" % [component.get("slot", ""), component.name])
			if not component.get("functions", []).is_empty(): lines.append("　　" + "、".join(component.functions))
	return "\n".join(lines)

static func part_text(option: Dictionary) -> String:
	var lines: Array[String] = ["命中率：%s" % ("%s%%" % snappedf(option.chance, 0.1) if option.chance != null else "未知")]
	for layer: Dictionary in option.protection:
		lines.append("%s %s／%s" % [layer.type, layer.hp if layer.hp != null else "？", layer.max])
	lines.append("功能：" + "、".join(option.functions))
	lines.append_array(option.consequences)
	lines.append_array(option.hitNotes)
	lines.append(option.aimNote)
	if not option.defenseNote.is_empty(): lines.append(option.defenseNote)
	return "\n".join(lines)

static func mission_text(mission: Dictionary) -> String:
	var lines: Array[String] = []
	for objective: Dictionary in mission.objectives:
		lines.append("%s：%s" % [{"win":"勝利", "lose":"失敗", "continue":"繼續"}.get(objective.effect, objective.effect), objective.text])
	lines.append(mission.retreat)
	if not mission.timeout.is_empty(): lines.append(mission.timeout)
	return "\n".join(lines)
