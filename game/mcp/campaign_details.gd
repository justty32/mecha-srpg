extends RefCounted
const View = preload("res://game/mcp/campaign_view.gd")
const Text = preload("res://game/ops/text/index.gd")
const Age = preload("res://game/core/age.gd")

static func mech_text(m: Dictionary) -> String:
	var parts: Array = []
	for p: Dictionary in m.parts: parts.append(p.name + ("[損毀]" if p.broken else "") + " " + "/".join(p.layers.map(func(l: Dictionary) -> String: return "%s%%%s" % [l.percent, "[損毀]" if l.broken else ""])))
	return "%s（%s）｜駕駛 %s%s\n部位：%s\n裝備：%s；彈藥／資源：%s；待修：%s" % [m.name, m.frameName, m.pilot, "；休眠" if m.dormant else "", "；".join(parts), "、".join(m.equipment.map(func(c: Dictionary) -> String: return c.name)) if not m.equipment.is_empty() else "無", "、".join(m.pools.map(func(p: Dictionary) -> String: return "%s %s/%s" % [p.id, p.cur, p.max])) if not m.pools.is_empty() else "無", "、".join(m.repairs.map(func(j: Dictionary) -> String: return "%s %s %s/%s工時" % [j.kind, j.get("part", "全機"), j.doneHours, j.needHours])) if not m.repairs.is_empty() else "無"]

static func command_info(context: Dictionary, s: Dictionary, cmd: Dictionary) -> Variant:
	if cmd.v == "help":
		var lines: Array = Text.VERBS.filter(func(v: Dictionary) -> bool: return not cmd.get("v2") or v.v == cmd.v2 or v.zh == cmd.v2).map(func(v: Dictionary) -> String: return "%s/%s %s" % [v.zh, v.v, v.grammar])
		return "\n".join(lines) if not lines.is_empty() else "未知動詞；help 不帶參數可看全部指令。"
	if cmd.v == "talk":
		var person: Dictionary = s.roster.persons.get(cmd.who, {})
		for dialogue: Dictionary in context.world.all("dialogue"):
			if dialogue.person != person.get("def"): continue
			for topic: Dictionary in dialogue.topics:
				if cmd.get("topic") and topic.topic != cmd.topic: continue
				if not topic.get("when") is Dictionary: return {"ok":false,"error":"對話條件格式不合"}
				var enabled: Dictionary = preload("res://game/ops/content/cond.gd").eval_ops_cond(s, {"db":context.db,"world":context.world}, topic.get("when"), {"person":cmd.who})
				if not enabled.ok: return enabled
				if enabled.value: return View.person_name(context, s, cmd.who) + "：" + "\n".join(topic.lines)
		return ""
	if cmd.v == "look" and cmd.get("target"):
		if s.mechs.has(cmd.target):
			var info := View.mech_info(context, s, cmd.target)
			return info if info.get("ok") == false and info.has("error") else mech_text(info)
		if s.roster.persons.has(cmd.target):
			var p: Dictionary = s.roster.persons[cmd.target]
			var e: Dictionary = s.roster.employment.get(cmd.target, {})
			var def: Variant = context.db.get_def("person", p.def)
			var growth: Variant = context.db.rules.get("cockpit", {}).get("growth")
			var age: Variant = Age.apparent_age(def, p, s.clock.day, growth) if growth != null else null
			var real: Variant = def.age + floor(s.clock.day / growth.daysPerYear) if def.has("age") and growth != null else null
			var pools: Array = []
			for key: String in p.pools: pools.append("%s %s/%s" % [key, p.pools[key].cur, p.pools[key].max])
			var attrs: Dictionary = preload("res://game/core/js_json.gd").stringify(p.attrsBase)
			if not attrs.ok: return attrs
			return "驅動時數 %s%s\n%s｜職能 %s｜等級 %s｜士氣 %s\n薪資 %.2f；欠薪 %.2f；%s\n屬性：%s" % [p.get("driveHours", 0), "；外貌 %s 歲（實齡 %s）" % [age, real] if age != null else "", View.person_name(context, s, cmd.target), e.get("role", "未指派"), p.level, p.morale, e.get("wage", 0), e.get("owed", 0), "；".join(pools), attrs.value]
		if Text.room_definition(cmd.target, context.world) != null:
			var room := Text.describe_room(cmd.target, s, context.world, context.db)
			return "\n".join(room.value.desc) if room.ok else room
		var node: Variant = preload("res://game/ops/world/places.gd").place_def(s, {"world":context.world}, cmd.target)
		if node != null:
			var depth: Variant = s.maps.get(node.map, {}).get("known", {}).get("%s,%s" % [node.at.x,node.at.y], {}).get("blight", {}).get("depth")
			return "%s｜%s｜%s｜服務：%s" % [node.name,node.kind,{"shallow":"淺蝕","deep":"深蝕","core":"蝕核"}.get(depth,"無蝕域"),"、".join(node.services)]
	var contract: Variant = cmd.get("contract") if cmd.v == "board" else cmd.get("target") if cmd.v == "look" and s.contracts.has(cmd.get("target")) else null
	if cmd.v == "board" or contract != null:
		var lines: Array = []
		for c: Dictionary in s.contracts.values():
			if contract != null and c.id != contract: continue
			var def: Variant = context.world.get_def("contract", c.template)
			lines.append("%s %s → %s｜酬 %.2f 預付 %.2f 每頭 %.2f｜期限 day %s｜%s" % [c.id, c.status, View.name(context, s, c.target.place), c.terms.total, c.terms.advance, c.terms.perHead, c.deadlineDay, "、".join(def.objectives.map(func(o: Dictionary) -> String: return o.kind)) if def != null else c.template])
		return "契約板：\n" + ("\n".join(lines) if not lines.is_empty() else "找不到這份契約。" if contract != null else '目前沒有契約。可推進一天（{"v":"wait","days":1}），再查看契約板（{"v":"board"}）是否有新委託。')
	return ""

static func report(context: Dictionary, before: Dictionary, after: Dictionary, sortie: Dictionary, result: Dictionary) -> Dictionary:
	var contracts: Array = []
	for c: Dictionary in after.contracts.values():
		if c.status != before.contracts.get(c.id, {}).get("status"): contracts.append({"id": c.id, "node": View.name(context, before, c.target.place), "before": before.contracts.get(c.id, {}).get("status", "無"), "after": c.status})
	var rifts: Array = []
	for r: Dictionary in after.rifts.values():
		if r.phase != before.rifts.get(r.id, {}).get("phase"): rifts.append({"id": r.id, "node": View.name(context, before, r.site), "before": before.rifts.get(r.id, {}).get("phase", "無"), "after": r.phase})
	var status := {"alive":"存活","dead":"陣亡","retreated":"撤退存活","captured":"被捕獲","derelict-lost":"機甲流失","derelict-recovered":"棄機回收"}
	var mechs: Array = []
	var person_ids: Array = []
	for own: Dictionary in sortie.units:
		var matches: Array = result.units.filter(func(u: Dictionary) -> bool: return u.id == own.mech)
		var broken: Array = []
		if not matches.is_empty():
			var frame: Variant = context.db.get_def("frame", before.mechs.get(own.mech, {}).get("frame", ""))
			var body: Variant = context.db.get_def("bodyplan", frame.bodyPlan) if frame != null else null
			for id: String in matches[0].state.parts:
				var p: Dictionary = matches[0].state.parts[id]
				if p.broken or p.layers.any(func(l: Dictionary) -> bool: return l.broken or l.hp <= 0):
					var names: Array = body.parts.filter(func(d: Dictionary) -> bool: return d.id == id) if body != null else []
					broken.append(names[0].name if not names.is_empty() else id)
		mechs.append({"id": own.mech, "name": View.name(context, before, own.mech), "status": status.get(matches[0].status, matches[0].status) if not matches.is_empty() else "未回報", "brokenParts": broken})
		for pid: Variant in own.seats.values():
			if pid != null and pid not in person_ids: person_ids.append(pid)
	var persons: Array = []
	for id: String in person_ids:
		var matches: Array = result.persons.filter(func(p: Dictionary) -> bool: return p.id == id)
		var state: String = "dead" if not matches.is_empty() and matches[0].state.pools.get("hp", {}).get("cur") == 0 else matches[0].status if not matches.is_empty() else "未回報"
		persons.append({"id": id, "name": View.name(context, before, id), "status": status.get(state, state)})
	var destroyed: Array = []
	var captured: Array = []
	for enemy: Dictionary in result.units:
		if sortie.units.any(func(u: Dictionary) -> bool: return u.mech == enemy.id): continue
		var row := {"id": enemy.id, "name": View.name(context, before, enemy.state.frame)}
		if enemy.status == "dead": destroyed.append(row)
		if enemy.status == "captured": captured.append(row)
	var delta: float = after.ledger.balances.cash - before.ledger.balances.cash
	var lines: Array = ["戰果報告", "現金變化：%+.2f" % delta]
	lines.append("契約狀態：" + ("；".join(contracts.map(func(c: Dictionary) -> String: return "%s %s %s→%s" % [c.node, c.id, c.before, c.after])) if not contracts.is_empty() else "無變化"))
	lines.append("裂縫相位：" + ("；".join(rifts.map(func(r: Dictionary) -> String: return "%s %s→%s" % [r.node, r.before, r.after])) if not rifts.is_empty() else "無變化"))
	for m: Dictionary in mechs: lines.append("%s：%s；損毀部位 %s" % [m.name, m.status, "、".join(m.brokenParts) if not m.brokenParts.is_empty() else "無"])
	for p: Dictionary in persons: lines.append("%s：%s" % [p.name, p.status])
	lines.append("擊毀敵方：" + ("、".join(destroyed.map(func(e: Dictionary) -> String: return e.name)) if not destroyed.is_empty() else "無"))
	lines.append("捕獲敵方：" + ("、".join(captured.map(func(e: Dictionary) -> String: return e.name)) if not captured.is_empty() else "無"))
	lines.append("戰利品：%s 筆" % result.loot.size())
	return {"cashDelta": delta, "contracts": contracts, "rifts": rifts, "mechs": mechs, "persons": persons, "destroyed": destroyed, "captured": captured, "lootCount": result.loot.size(), "lines": lines}
