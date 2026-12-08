extends RefCounted
const Ids = preload("res://game/core/ids.gd")

const Text = preload("res://game/ui/battle/text.gd")
var c: Variant

func _init(value: Variant) -> void:
	c = value

func target_at(ability: String, cell: Dictionary) -> Dictionary:
	var session: Variant = c.session
	var def: Variant = c.checked(session.query.ability_def(ability))
	if def == null:
		return {}
	if def.target.kind == "self":
		return {"unit": session.actor()}
	if def.target.kind not in ["unit", "part"]:
		return {"cell": cell.duplicate()}
	var view: Dictionary = c.map_view.cell(cell.x, cell.y)
	if not view.has("unit"):
		return {"cell": cell.duplicate()} if view.has("feature") and not def.packets.is_empty() else {}
	if view.unit.stale or not view.unit.selectable:
		return {}
	var target := {"unit": view.unit.id}
	if def.target.kind == "part":
		var parts: Variant = c.checked(session.query.part_defs(session.state, view.unit.id))
		if parts == null:
			return {}
		for part: Dictionary in parts:
			if c.checked(session.query.check_ability(session.state, session.actor(), ability, {"unit": view.unit.id, "part": part.id})) == null and c.error.is_empty():
				target["part"] = part.id
				break
	return target

func begin(ability: String) -> void:
	var session: Variant = c.session
	var actor: Variant = session.actor()
	if actor == null or not session.human():
		c.message = Text.rejection({"code": "not-active"})
		return
	var rejected: Variant = c.checked(session.query.check_ability(session.state, actor, ability))
	if rejected != null:
		c.message = Text.rejection(rejected)
		return
	var def: Variant = c.checked(session.query.ability_def(ability))
	if def == null:
		return
	if def.mode in ["passive", "reaction"]:
		c.message = "此能力自動觸發"
		return
	c.selected = actor
	if def.target.kind == "self":
		c.send({"kind": "useAbility", "actor": actor, "ability": ability})
	else:
		c.mode = {"kind": "target", "ability": ability, "abilityName": def.name}

func click(cell: Dictionary) -> void:
	var session: Variant = c.session
	var s: Dictionary = session.state
	if session.query.in_bounds(s, cell) != true:
		c.message = "座標超出地圖"
		return
	c.focus(cell)
	var actor: Variant = session.actor()
	if c.mode.kind == "idle":
		var view: Dictionary = c.map_view.cell(cell.x, cell.y)
		if c.selected == actor and c.reachable().has(Ids.cell_key(cell.x, cell.y)):
			move(actor, cell)
		elif view.has("unit") and not view.unit.stale and view.unit.selectable:
			c.selected = view.unit.id
	elif actor == null or not session.human():
		c.message = Text.rejection({"code": "not-active"})
	elif c.mode.kind == "move":
		move(actor, cell)
	elif c.mode.kind == "target":
		var target: Dictionary = target_at(c.mode.ability, cell)
		var ability: Variant = c.checked(session.query.ability_def(c.mode.ability))
		if ability == null:
			return
		if target.has("unit") and (ability.get("partAim", {}).get("allowed", false) or ability.target.kind == "part"):
			var options: Array = part_options(ability, target.unit)
			if options.any(func(o: Dictionary) -> bool: return o.enabled):
				c.mode = {"kind": "part", "ability": ability.id, "abilityName": ability.name, "target": target.unit, "options": options}
				return
		c.send({"kind": "useAbility", "actor": actor, "ability": c.mode.ability, "target": target})

func move(actor: String, cell: Dictionary) -> void:
	var path: Variant = c.checked(c.session.query.path_to(c.session.state, actor, cell))
	if path == null or path.is_empty():
		c.message = Text.rejection({"code": "bad-path"})
	else:
		c.send({"kind": "move", "actor": actor, "path": path})

func part_options(ability: Dictionary, target: String) -> Array:
	var view: Dictionary = c.units.unit(target)
	var ids: Array = [] if ability.target.kind == "part" else [null]
	for part: Dictionary in view.parts:
		if not part.broken:
			ids.append(part.id)
	var out: Array = []
	for part: Variant in ids:
		var target_data := {"unit": target}
		if part != null:
			target_data["part"] = part
		var rejected: Variant = c.checked(c.session.query.check_ability(c.session.state, c.session.actor(), ability.id, target_data))
		var info: Variant = c.checked(c.session.inner.part_target_info(c.session.actor(), ability.id, target, part)) if not view.stale else null
		var protection: Array = []
		var label: String = "普通射擊（不指定部位）"
		for item: Dictionary in view.parts:
			if part == null or item.id == part:
				protection.append_array(item.layers)
				if item.id == part:
					label = item.name
		var option := {"n": out.size() + 1, "part": part, "label": label, "enabled": rejected == null and c.error.is_empty(), "reason": Text.rejection(rejected) if rejected != null else "", "chance": info.get("chance") if info != null else null, "protection": protection, "functions": [], "consequences": [], "hitNotes": [], "aimNote": "目前瞄準條件未知", "defenseNote": ""}
		if info != null:
			var preview: Variant = c.checked(c.session.preview({"kind": "useAbility", "actor": c.session.actor(), "ability": ability.id, "target": target_data}))
			if preview != null and preview.result.ok:
				for event: Dictionary in preview.result.events:
					if event.type in ["Hit", "Miss"] and event.payload.get("target") == target:
						option.chance = event.payload.get("chance", info.chance)
						break
			option.functions = info.functions.map(func(f: String) -> String: return Text.label(f))
			if info.fatalOnBreak:
				option.consequences.append("此部位損毀會導致單位死亡")
			for id: String in info.disabledAbilities:
				option.consequences.append("失去能力：" + c.session.query.ability_def(id).name)
			for id: String in info.effectsOnBreak:
				option.consequences.append("損毀效果：" + c.session.db.get_def("effect", id).name)
			option.consequences.append("損毀後移動：" + (Text.label(info.mobilityAfter) if info.mobilityAfter != null else "無法移動"))
			var aim: Dictionary = info.aim
			option.aimNote = "距離 %s · 露出半徑 %s · 誤差圓 %s\n橫移 %s · 主動迴避 %s · 遮蔽 %s%% · 技量倍率 %s" % [aim.distance, aim.radius, aim.error, aim.lateral, aim.maneuver, aim.cover * 100, aim.skill]
			for hit: Dictionary in info.partHits:
				var part_name: String = hit.part
				for item: Dictionary in view.parts:
					if item.id == hit.part: part_name = item.name
				option.hitNotes.append("%s%s%s%s" % ["主命中" if hit.primary else "可波及", part_name, " · 總傷份額 %s%%" % (hit.fraction * 100) if hit.fraction != null else "", "（需打穿前部位）" if hit.conditional else ""])
			if part == null:
				option.hitNotes.append("普通射擊隨機決定主命中部位；最多波及 %s 個部位（不代表全部受傷）" % info.maxParts)
			if info.pattern == "spread": option.hitNotes.append("總傷按份額分配；盾擋僅保護主片，旁波仍可能傷到其他部位")
			if info.pattern == "penetrate": option.hitNotes.append("遇盾先穿盾與承傷臂（承傷臂計入上限），僅實際剩餘能量再進原瞄準部位，無餘量即止")
			if info.defense != null:
				option.defenseNote = "此攻擊超出防禦容量，會破勢" if info.defense.overloaded else ("命中後%s承傷：%s · 剩餘 %s 次" % ["盾擋" if info.defense.kind == "block" else "招架", info.defense.part, info.defense.charges] if info.defense.applies else "此攻擊不適用目前防禦")
		out.append(option)
	return out

func pick(n: int) -> void:
	if c.mode.kind != "part":
		return
	for option: Dictionary in c.mode.options:
		if option.n == n:
			if not option.enabled:
				c.message = option.reason
				return
			var target := {"unit": c.mode.target}
			if option.part != null:
				target["part"] = option.part
			c.send({"kind": "useAbility", "actor": c.session.actor(), "ability": c.mode.ability, "target": target})
			return
	c.message = "此位置沒有部位"
