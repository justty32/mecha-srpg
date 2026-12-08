extends RefCounted
const Results = preload("res://game/mcp/result.gd")
const Text = preload("res://game/ui/battle/text.gd")
const View = preload("res://game/mcp/battle_view.gd")

static func failed(value: Variant) -> bool:
	return value is Dictionary and value.get("ok") == false and value.has("error")

static func defense_summary(b: Dictionary, defense: Dictionary) -> String:
	var overload: Array = []
	for ref: Variant in defense.get("onOverload", []):
		var definition: Variant = b.session.content_db.get_def("effect", ref if ref is String else ref.effect)
		if definition != null and definition.get("name"): overload.append(definition.name)
	var parry: bool = defense.kind == "parry"
	var factor: String = "，傷害 ×%s" % defense.damageFactor if defense.has("damageFactor") and defense.damageFactor != 1 else ""
	return "%s：準備到下個自身回合開始，接下 %s 次%s命中，改由%s承受%s（單次傷害 ≤%s、攻方體型 ≤%s 倍；超過則照原部位受傷%s）" % ["招架" if parry else "盾擋", defense.charges, "近戰實體（動能／穿刺）" if parry else "", "武器臂" if parry else "盾臂", factor, defense.maxImpact, defense.maxSizeRatio, "並陷入" + "、".join(overload) if not overload.is_empty() else ""]

static func legal(b: Dictionary, unit: Variant, max_moves: int = 2147483647, max_targets: int = 2147483647) -> Dictionary:
	var s: Variant = b.session
	var q: Variant = s.rules_query
	var state: Dictionary = s.state
	if unit != null and not state.units.has(unit): return Results.failure("找不到單位：%s" % unit)
	if unit != null:
		var known: bool = b.view.known(unit)
		if not b.view.error.is_empty(): return Results.failure(b.view.error)
		if not known: return Results.failure("無法查詢不可見敵方的動作。")
		if unit != s.current_actor():
			var friendly: bool = b.view.friendly(state.units[unit].owner)
			if not b.view.error.is_empty(): return Results.failure(b.view.error)
			if not friendly: return Results.success("%s：不是此單位的回合；不提供敵方戰術細節。" % unit, {"actor": unit, "playerTurn": false, "moves": [], "nearestEnemy": null, "abilities": [], "options": []})
	if not b.view.error.is_empty(): return Results.failure(b.view.error)
	var legal: Dictionary = s.legal_actions(unit)
	if legal.get("ok") == false and legal.has("error"): return Results.failure(legal.error)
	var cells: Array = []
	for key: String in legal.reachable:
		var xy := key.split(",")
		cells.append({"x": int(xy[0]), "y": int(xy[1]), "cost": legal.reachable[key]})
	cells.sort_custom(func(a: Dictionary, c: Dictionary) -> bool: return a.y < c.y or a.y == c.y and a.x < c.x)
	var all_moves: Array = cells.map(func(c: Dictionary) -> String: return "%s,%s:%s" % [c.x, c.y, c.cost])
	var nearest: Variant = null
	if unit != null:
		for other: Dictionary in b.view.units("brief"):
			var hostile: Variant = q.hostile(state, unit, other.id)
			if failed(hostile): return Results.failure(hostile.error)
			if not hostile: continue
			if not other.stale:
				var active: Variant = q.is_active(state, other.id)
				if failed(active): return Results.failure(active.error)
				if not active: continue
			var distance: Variant = q.distance(state.units[unit].pos, other.pos)
			if failed(distance): return Results.failure(distance.error)
			if nearest == null or distance < nearest.distance: nearest = {"id": other.id, "name": other.name, "distance": distance, "stale": other.stale}
	var abilities: Array = []
	var omitted: int = 0
	if unit != null:
		var available: Variant = q.abilities_of(state, unit)
		if failed(available): return Results.failure(available.error)
		for id: String in available:
			var definition: Variant = q.ability_def(id)
			if failed(definition): return Results.failure(definition.error)
			var rejected: Variant = q.check_ability(state, unit, id)
			if failed(rejected): return Results.failure(rejected.error)
			var bounds: Variant = q.ability_range(state, unit, id)
			if failed(bounds): return Results.failure(bounds.error)
			var visible: Array = []
			for group: Dictionary in legal.abilities:
				if group.ability == id: visible = group.targets.filter(func(t: Dictionary) -> bool: return not t.has("unit") or b.view.known(t.unit))
			omitted += maxi(0, visible.size() - max_targets)
			var targets: Array = []
			for target: Dictionary in visible.slice(0, max_targets):
				var distance: Variant = q.distance(state.units[unit].pos, target.get("cell", state.units[target.get("unit", unit)].pos))
				if failed(distance): return Results.failure(distance.error)
				var chance: Variant = q.hit_chance(state, unit, id, target.unit, target.get("part")) if target.has("unit") else null
				if failed(chance): return Results.failure(chance.error)
				var result := {"target": target, "name": b.view.name_of(target.unit) if target.has("unit") else "地圖格", "distance": distance, "hitChance": View.display(chance), "action": {"kind": "useAbility", "actor": unit, "ability": id, "target": target}}
				if target.has("unit"):
					var damage: float = 0
					for packet: Dictionary in definition.packets:
						var amount: Variant = q.eval_num(state, packet.amount, unit, target.unit)
						if failed(amount): return Results.failure(amount.error)
						var factor: Variant = s.damage_factor(unit, id, target.unit)
						if failed(factor): return Results.failure(factor.error)
						damage += maxf(0, amount * factor)
					result["damageIfHit"] = View.display(damage)
					if target.has("part"):
						var definitions: Variant = q.part_defs(state, target.unit)
						if failed(definitions): return Results.failure(definitions.error)
						for part: Dictionary in definitions:
							if part.id == target.part: result["partName"] = part.name
				targets.append(result)
			var reason: Variant = null
			if definition.mode in ["passive", "reaction"]: reason = "自動觸發能力"
			elif unit != s.current_actor(): reason = "不是此單位的回合"
			elif targets.is_empty():
				if rejected != null: reason = Text.rejection({"rejection": rejected})
				elif nearest == null: reason = "沒有合法目標：射程 %s–%s；尚未發現敵方" % [bounds.min, bounds.max]
				else: reason = "沒有合法目標：射程 %s–%s；最近敵方 %s %s距離 %s%s" % [bounds.min, bounds.max, nearest.id, "最後所見" if nearest.stale else "", nearest.distance, "，需再接近" if nearest.distance > bounds.max else "，太近" if nearest.distance < bounds.min else "，射程內但視線受阻或目標條件不符"]
			var costs: Array = []
			for cost: Dictionary in definition.costs:
				var amount: Variant = q.eval_num(state, cost.amount, unit)
				if failed(amount): return Results.failure(amount.error)
				costs.append({"pool": cost.pool, "owner": cost.owner, "amount": View.display(amount)})
			var does: Array = []
			for packet: Dictionary in definition.packets:
				var amount: Variant = q.eval_num(state, packet.amount, unit)
				if failed(amount): return Results.failure(amount.error)
				does.append("%s %s" % [packet.type, View.display(amount)])
			for effect: Dictionary in definition.effects:
				does.append("%s：%s" % [{"hit":"命中","miss":"未中","self":"自身","cell":"地格","always":"必定"}.get(effect.on, effect.on), "、".join(effect.apply.map(func(ref: Variant) -> String: return b.view.content_name("effect", ref if ref is String else ref.effect)))])
			if definition.get("defense") is Dictionary: does.append(defense_summary(b, definition.defense))
			abilities.append({"id": id, "name": b.view.content_name("ability", id), "does": "；".join(does), "costs": costs, "range": bounds, "cooldown": state.units[unit].cooldowns.get(id, 0), "reason": reason, "targets": targets})
	var options: Array = []
	for kind: String in ["wait", "end", "retreat", "eject"]:
		if legal.get(kind, false): options.append({"action": {"kind": kind, "actor": unit}, "irreversible": kind in ["retreat", "eject"]})
	var data := {"actor": unit, "playerTurn": unit == s.current_actor() and s.is_human_turn(), "moves": all_moves.slice(0, max_moves), "moveAction": '{"kind":"move","to":{"x":X,"y":Y}}', "nearestEnemy": nearest, "abilities": abilities, "options": options, "damageEstimate": "傷害包 × 增傷 × 全域修正 × 抵抗性，未計部位減傷、層抗性與暴擊；凡鐵打獸只刮得到外甲"}
	if max_moves < 2147483647: data["movesTotal"] = all_moves.size(); data["movesOmitted"] = maxi(0, all_moves.size() - max_moves)
	if max_targets < 2147483647: data["targetsOmitted"] = omitted
	var descriptions: Array = []
	for ability: Dictionary in abilities:
		var suffix: String = "（%s）" % ability.reason if ability.reason != null else ""
		if ability.reason == null and not ability.targets.is_empty():
			var targets_text: Array = []
			for t: Dictionary in ability.targets.slice(0, 4):
				var label: String = t.target.get("unit", "%s,%s" % [t.target.get("cell", {}).get("x"), t.target.get("cell", {}).get("y")])
				if t.has("partName"): label += "/" + t.partName
				if t.hitChance != null: label += " 命中 %s%%／約 %s" % [View.display(t.hitChance), View.display(t.damageIfHit)]
				targets_text.append(label)
			suffix = "：" + "、".join(targets_text) + ("…" if ability.targets.size() > 4 else "")
		descriptions.append("%s %s目標%s" % [ability.name, ability.targets.size(), suffix])
	var option_text: Array = options.map(func(option: Dictionary) -> String: return option.action.kind + ("（不可逆）" if option.irreversible else ""))
	var summary := "%s：%s 個可達格；%s；%s\n傷害為估算：%s。" % [unit if unit != null else "無行動者", data.moves.size(), "；".join(descriptions) if not descriptions.is_empty() else "無能力", "、".join(option_text), data.damageEstimate]
	return Results.success(summary, View.display(data))
