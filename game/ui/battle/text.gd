extends RefCounted

const REJECTIONS := {"battle-over":"戰鬥已結束", "not-active":"目前不是這台的玩家回合", "bad-actor":"找不到行動單位", "no-commander":"沒有可下令的人員", "unknown-ability":"沒有這項能力", "require-failed":"未滿足使用條件", "out-of-range":"目標超出射程", "no-los":"視線遭阻擋", "bad-target":"目標不合法", "bad-part":"部位不合法", "cannot-pay":"資源不足", "cooldown":"能力仍在冷卻", "uses-exhausted":"使用次數已用盡", "bad-path":"無法沿此路徑移動", "no-locomotion":"移動部位無法運作", "wait-used":"本輪已延後過", "not-at-exit":"必須到可用撤離格", "no-retreat":"本場禁止撤離", "no-space":"附近沒有空格", "unsupported":"不支援此指令"}
const LABELS := {"shield":"護盾", "armor":"裝甲", "chitin":"甲殼", "flesh":"肉體", "organ":"器官", "cockpit-shell":"駕駛艙殼", "component":"組件", "structure":"結構", "resonant-shell":"共鳴裝甲", "ap":"行動點", "hp":"生命", "blood":"血量", "heat":"熱量", "charge":"蓄能", "fatigue":"疲勞", "leg":"步行", "track":"履帶", "hover":"潮行", "flight":"飛行", "burrow":"掘進", "core":"核心", "cockpit":"駕駛艙", "manipulator":"操作", "sensor":"感測", "locomotion":"移動", "weaponMount":"武器掛載", "spawner":"育幼", "active":"作戰中", "dead":"陣亡", "retreated":"已撤離", "derelict":"棄機", "captured":"被俘", "presence":"在場／不可交戰"}

static func label(id: String) -> String:
	return LABELS.get(id, id)

static func rejection(reply: Dictionary) -> String:
	if reply.has("error"):
		return "內部錯誤：" + str(reply.error)
	var reason: Dictionary = reply.get("rejection", reply)
	if reason.get("detail") == "resupply-unneeded":
		return "流光已滿或沒有流光池，無需補給"
	var code: String = str(reason.get("code", "unknown"))
	return REJECTIONS.get(code, "無法執行指令（%s）" % code)

static func unit_name(db: Variant, state: Dictionary, id: String, private_name: bool = true) -> String:
	var unit: Dictionary = state.units.get(id, {})
	if unit.is_empty():
		return id if not id.is_empty() else "單位"
	var body: Variant = db.get_def("frame", unit.frame)
	if body == null:
		body = db.get_def("species", unit.frame)
	var name: String = str(body.get("name", unit.frame)) if body != null else unit.frame
	var monster_id: String = state.get("rt", {}).get("monsters", {}).get(id, {}).get("def", "")
	var monster: Variant = db.get_def("monster", monster_id)
	if monster != null and (not str(monster.get("name", "")).is_empty() or not str(monster.get("epithet", "")).is_empty()):
		return str(monster.get("name", "")) + ("「%s」" % monster.epithet if not str(monster.get("epithet", "")).is_empty() else "")
	if private_name:
		for person_id: Variant in unit.seats.values():
			var person: Dictionary = state.persons.get(person_id, {})
			if person.get("seat", {}).get("role") == "pilot":
				var definition: Variant = db.get_def("person", person.def)
				if definition != null:
					return "%s／%s" % [definition.name, name]
	return name

static func event_text(db: Variant, state: Dictionary, event: Dictionary, slot: String = "player") -> String:
	var p: Dictionary = event.payload
	var id: String = str(p.get("unit", p.get("owner", p.get("person", ""))))
	var unit: String = unit_name(db, state, id, state.units.get(id, {}).get("owner") == slot)
	var target: String = unit_name(db, state, str(p.get("target", "")), false)
	var ability: Variant = db.get_def("ability", str(p.get("ability", "")))
	var ability_name: String = ability.name if ability != null else "能力"
	var part: String = str(p.get("part", "部位"))
	var body: Variant = null
	var u: Dictionary = state.units.get(id, {})
	if not u.is_empty():
		body = db.get_def("frame", u.frame)
		if body == null: body = db.get_def("species", u.frame)
		if body != null:
			var plan: Variant = db.get_def("bodyplan", body.bodyPlan)
			if plan != null:
				for definition: Dictionary in plan.parts:
					if definition.id == part:
						part = definition.name
						break
	match event.type:
		"RoundStart": return "第 %s 輪開始" % event.round
		"TurnStart": return "輪到%s行動" % unit
		"Moved": return "%s移動至（%s）" % [unit, "，".join(p.get("to", []).map(func(value: Variant) -> String: return str(value)))]
		"AbilityUsed": return "%s使用「%s」" % [unit, ability_name]
		"Hit": return "%s的「%s」命中%s" % [unit, ability_name, target]
		"Miss": return "%s的「%s」未命中%s" % [unit, ability_name, target]
		"LayerDamaged": return "%s的%s／%s受到 %s 點傷害" % [unit, part, label(str(p.get("layerType", ""))), p.get("amount", 0)]
		"LayerBroken": return "%s的%s／%s破損" % [unit, part, label(str(p.get("layerType", "")))]
		"PartBroken": return "%s的%s毀損" % [unit, part]
		"FeatureDamaged": return "地物受到 %s 點傷害" % p.get("amount", 0)
		"FeatureDestroyed": return "地物已破壞，留下可回收碎石"
		"BattlefieldObjectCollected": return "%s完成回收" % unit
		"DefensePrepared": return "%s準備以%s%s，可用 %s 次" % [unit, part, "招架" if p.get("kind") == "parry" else "盾擋", p.get("charges", 0)]
		"AttackBlocked": return "%s以%s盾擋%s的攻擊，剩餘 %s 次" % [unit, part, unit_name(db, state, str(p.get("actor", "")), false), p.get("charges", 0)]
		"AttackParried": return "%s以%s招架%s的攻擊，剩餘 %s 次" % [unit, part, unit_name(db, state, str(p.get("actor", "")), false), p.get("charges", 0)]
		"DefenseOverloaded": return "%s的%s防禦超出承受能力，失衡破勢" % [unit, part]
		"DebrisThrown": return "%s向%s投擲碎石" % [unit, target]
		"PresenceEngaged": return "%s進入交戰" % unit
		"MoraleChanged": return "%s的士氣變為%s" % [unit, {"steady":"穩定", "shaken":"動搖", "breaking":"崩潰", "fleeing":"逃離"}.get(p.get("to"), p.get("to", "未知"))]
		"UnitDied": return unit + ("失血死亡" if u.get("pools", {}).get("blood", {}).get("cur", 1) <= 0 else ("陣亡" if body != null and "infantry" in body.tags else ("死亡" if body != null and body.get("cls", "bio") == "bio" else "被擊毀")))
		"BattleEnd": return "戰鬥結束，%s" % ("平局" if p.get("winner") == null else "%s陣營獲勝%s" % [p.winner, "——對方判斷戰況不利，撤離戰場" if p.get("reason") == "repelled" or p.get("detail") == "repelled" else ""])
		"EffectApplied":
			var effect: Variant = db.get_def("effect", str(p.get("effect", "")))
			return "%s受到「%s」影響" % [unit, effect.name] if effect != null else ""
	return ""
