extends RefCounted

const Text = preload("res://game/ui/battle/text.gd")
const Keys = preload("res://game/ui/battle/keys.gd")
var controller: Variant

func _init(value: Variant) -> void:
	controller = value

func option(id: String, label: String, action: Dictionary, reason: String = "", tip: String = "", key: String = "") -> Dictionary:
	return {"id": id, "label": label, "action": action, "enabled": reason.is_empty(), "reason": reason, "tooltip": tip + ("\n" + reason if not reason.is_empty() else ""), "key": key}

func preview_reason(cmd: Dictionary) -> String:
	var reply: Dictionary = controller.session.preview(cmd)
	if reply.has("error"):
		controller.error = str(reply.error)
		return Text.rejection(reply)
	return "" if reply.result.ok else Text.rejection(reply.result)

func build() -> Array:
	var session: Variant = controller.session
	var s: Dictionary = session.state
	var actor: Variant = session.actor()
	var subject: Variant = actor if session.human() else controller.selected
	var unavailable: String = "戰鬥已結束" if session.outcome() != null else ("敵方回合中" if not session.human() else "")
	if subject == null and unavailable.is_empty():
		unavailable = "尚未選擇棋子"
	var out: Array = []
	var reach: Dictionary = controller.reachable()
	out.append(option("move", "移動", {"type": "beginMove"}, unavailable if not unavailable.is_empty() else ("沒有可達格" if reach.is_empty() else ""), "選擇可達格移動", "M"))
	for item: Array in [["standby", "待機", "end", "W"], ["defer", "延後", "wait", "D"], ["eject", "棄機", "eject", "⇧X"], ["retreat", "撤離", "retreat", "⇧R"]]:
		var reason: String = unavailable
		if reason.is_empty() and actor != null:
			reason = preview_reason({"kind": item[2], "actor": actor})
		out.append(option(item[0], item[1], {"type": item[0]}, reason, item[1], item[3]))
	out.append(option("end", "結束回合", {"type": "endTurn"}, "戰鬥已結束" if session.outcome() != null else "", "未行動單位會要求確認", "E"))
	out.append(option("skip", "跳過演出", {"type": "skip"}, "目前沒有演出" if not controller.busy() else "", "推進至玩家或結局", "K"))
	if subject != null and s.units[subject].owner == session.player_slot:
		var abilities: Variant = controller.checked(session.query.abilities_of(s, subject))
		if abilities == null:
			return out
		for index: int in range(abilities.size()):
			var id: String = abilities[index]
			var def: Variant = controller.checked(session.query.ability_def(id))
			if def == null:
				return out
			var check: Variant = controller.checked(session.query.check_ability(s, subject, id))
			var reason: String = unavailable
			if reason.is_empty():
				reason = "此能力自動觸發" if def.mode in ["passive", "reaction"] else (Text.rejection(check) if check != null else "")
			out.append(option("ability:" + id, def.name, {"type": "beginAbility", "ability": id}, reason, ability_description(subject, def), str(index + 1)))
			var cell: Dictionary = controller.map_view.cell(controller.cursor.x, controller.cursor.y)
			if cell.has("feature") and not def.packets.is_empty() and def.mode == "activated":
				var command := {"kind": "useAbility", "actor": subject, "ability": id, "target": {"cell": controller.cursor.duplicate()}}
				out.append(option("attackFeature:" + id, def.name + "：攻擊地物", {"type": "attackFeature", "ability": id, "cell": controller.cursor.duplicate()}, unavailable if not unavailable.is_empty() else preview_reason(command), "地物命中率：100%"))
	if subject != null:
		for object: Dictionary in s.map.get("objects", []):
			if object.get("collected", false) or not controller.map_view.object_known(object):
				continue
			if object.get("effects", []).is_empty() and object.get("debris", 0) == 0 and object.get("salvage", {}).is_empty():
				continue
			out.append(option("interact:" + object.id, "回收" + object.name, {"type": "interact", "object": object.id}, unavailable if not unavailable.is_empty() else preview_reason({"kind": "interact", "actor": subject, "object": object.id}), "同格或相鄰格回收 · 位置 %s,%s" % [object.at.x, object.at.y]))
		if s.map.get("debrisAmmo", {}).get(subject, 0) > 0:
			for target: String in s.knowledge.get(session.player_slot, {}).get("visible", []):
				if s.units[target].owner != session.player_slot:
					out.append(option("throwDebris:" + target, "投石攻擊" + Text.unit_name(session.db, s, target, false), {"type": "throwDebris", "target": target}, unavailable if not unavailable.is_empty() else preview_reason({"kind": "throwDebris", "actor": subject, "target": target}), "碎石彈藥 %s" % s.map.debrisAmmo[subject]))
	for target: String in s.get("rt", {}).get("presences", {}):
		var p: Dictionary = s.rt.presences[target]
		if s.rt.unitStatus.get(target) == "presence" and not p.get("engaged", false):
			out.append(option("engagePresence:" + target, "迎戰" + Text.unit_name(session.db, s, target, false), {"type": "engagePresence", "target": target}, unavailable if not unavailable.is_empty() else ("此戰場不可主動迎戰" if not p.get("engageable", false) else ""), "確認迎戰後才可攻擊或捕捉"))
	if controller.mode.kind != "idle":
		out.append(option("cancel", "取消", {"type": "cancel"}, "", "取消目前操作", "Esc"))
	for entry: Dictionary in out:
		entry["active"] = (entry.action.type == "beginMove" and controller.mode.kind == "move") or (entry.action.type == "beginAbility" and controller.mode.kind in ["target", "part"] and controller.mode.ability == entry.action.ability)
		var binding: String = "abilitySlot:" + entry.key if entry.action.type == "beginAbility" else entry.action.type
		entry.key = "Esc" if entry.action.type == "skip" else Keys.key_label(controller.keymap, binding)
		if not entry.key.is_empty(): entry.tooltip += "\n快捷鍵：" + entry.key
	return out

func ability_description(actor: String, def: Dictionary) -> String:
	var session: Variant = controller.session
	var span: Variant = controller.checked(session.query.ability_range(session.state, actor, def.id))
	if span == null:
		return ""
	var costs: Array[String] = []
	for cost: Dictionary in def.costs:
		costs.append("%s %s" % [pool_name(actor, cost.owner, cost.pool), expression(actor, cost.amount)])
	var damage: Array[String] = []
	for packet: Dictionary in def.packets:
		damage.append("%s %s" % [{"kinetic":"動能", "acid":"酸蝕", "energy":"能量", "thermal":"熱能", "pierce":"穿刺"}.get(packet.type, packet.type), expression(actor, packet.amount)])
	var produced: Array[String] = []
	for entry: Dictionary in def.produces: produced.append("%s %s" % [pool_name(actor, entry.owner, entry.pool), expression(actor, entry.amount)])
	var effects: Array[String] = []
	for trigger: Dictionary in def.effects:
		for ref: Variant in trigger.apply:
			var effect: Variant = session.db.get_def("effect", ref if ref is String else ref.effect)
			if effect != null and not effect.get("ui", {}).get("hidden", false): effects.append(effect.name)
	var shape: String = {"self":"自身", "unit":"單體", "part":"單一部位", "cell":"單格", "ball":"球", "line":"線", "cone":"錐"}.get(def.target.kind, def.target.kind)
	if def.target.has("radius"): shape += "／半徑 %s 格" % expression(actor, def.target.radius)
	var pattern: Dictionary = def.get("partPattern", {})
	var part_note: String = "單一部位"
	if pattern.get("kind") == "penetrate": part_note = "穿透最多 %s 個部位，保留 %s%% 剩餘傷害；遇盾先穿盾與承傷臂，僅實際剩餘能量再進原瞄準部位，無餘量即止" % [pattern.maxParts, pattern.falloff * 100]
	if pattern.get("kind") == "spread": part_note = "分散份額 %s；指定部位是主入口，盾擋只保護主片" % "／".join(pattern.fractions.map(func(n: Variant) -> String: return "%s%%" % (n * 100)))
	var summary: String = "消耗：%s\n射程：%s–%s\n範圍：%s\n傷害（基礎）：%s\n部位傷害：%s\n效果：%s\n產出：%s\n冷卻：%s 回合" % ["、".join(costs) if not costs.is_empty() else "無", span.min, span.max, shape, "、".join(damage) if not damage.is_empty() else "無", part_note, "、".join(effects) if not effects.is_empty() else "無", "、".join(produced) if not produced.is_empty() else "無", expression(actor, def.get("cooldown", 0))]
	if def.get("defense") != null:
		var defense: Dictionary = def.defense
		summary += "\n防禦：%s · 接下 %s 次命中 · 單次傷害 ≤%s · 攻方體型 ≤%s 倍" % ["盾擋" if defense.kind == "block" else "招架", defense.charges, defense.maxImpact, defense.maxSizeRatio]
	return summary

func pool_name(actor: String, owner: String, pool: String) -> String:
	var s: Dictionary = controller.session.state
	var declarations: Variant
	if owner == "mech": declarations = controller.checked(controller.session.query.pool_decls(s, actor))
	else:
		var person: Variant = controller.checked(controller.session.query.commander_of(s, actor))
		declarations = controller.session.db.get_def("person", s.persons[person].def).pools if person != null else []
	if declarations != null:
		for declaration: Dictionary in declarations:
			if declaration.id == pool: return declaration.name
	return Text.label(pool)

func expression(actor: String, value: Variant) -> String:
	if str(value).contains("target."):
		return "依目標而定"
	var evaluated: Variant = controller.checked(controller.session.query.eval_num(controller.session.state, value, actor))
	return str(evaluated) if evaluated != null else "未知"
