extends RefCounted
const SYMBOLS := ".#~^:=;!$%&*+-/\\|_0123456789abcdefghijklmnopqrstuvwxyz"

static func glyph(index: int) -> String:
	return String.chr(65 + index) if index < 26 else glyph(index / 26 - 1) + glyph(index % 26)

static func effect_summary(view: Variant, ref: Variant) -> String:
	var id: String = ref if ref is String else ref.effect
	var definition: Variant = view.session.content_db.get_def("effect", id)
	if definition == null: return id.get_file()
	var value: Callable = func(v: Variant) -> String: return str(view.display(v)) if v is float or v is int else "隨條件變動"
	var lines: Array = []
	for c: Dictionary in definition.contribs:
		var key: String = c.path.get_slice(".", c.path.get_slice_count(".") - 1)
		var label: String = view.session.content_db.registries.get("attrs", {}).get(key, {}).get("name", key)
		lines.append(label + {"add":"加","mul":"乘","set":"設為","min":"至少","max":"至多"}.get(c.op, c.op) + value.call(c.value))
	for when: String in definition.hooks:
		for action: Dictionary in definition.hooks[when]:
			var trigger: String = {"onEnter":"進入時","onApply":"施加時","onExpire":"結束時","onTick":"週期","onTurnStart":"回合開始","onTurnEnd":"回合結束","onMove":"移動時"}.get(when, when)
			var text := ""
			match action["do"]:
				"pool": text = "%s 加 %s" % [action.pool, value.call(action.delta)]
				"apply": text = "施加 " + "、".join(action.effects.map(func(e: Variant) -> String: return view.content_name("effect", e if e is String else e.effect)))
				"damage": text = "造成 " + "、".join(action.packets.map(func(p: Dictionary) -> String: return "%s %s" % [p.type, value.call(p.amount)])) + " 傷害"
				_: text = {"remove":"移除效果","setControl":"改變控制模式","moraleCheck":"檢定士氣","spawn":"生成單位","emit":"觸發事件"}.get(action["do"], action["do"])
			lines.append(trigger + text)
	return "%s（%s）" % [view.content_name("effect", id), "，".join(lines) if not lines.is_empty() else "施加狀態標記"]

static func build(view: Variant, window: Dictionary) -> Dictionary:
	var s: Dictionary = view.session.state
	var q: Variant = view.session.rules_query
	var actor_id: Variant = view.checked(view.session.current_actor())
	if not view.error.is_empty(): return {}
	var actor: Dictionary = s.units.get(actor_id, {})
	var large: bool = s.map.width > 40 or s.map.height > 40 or not window.is_empty()
	var w: int = mini(s.map.width, mini(window.get("w", 40), 40) if large else s.map.width)
	var h: int = mini(s.map.height, mini(window.get("h", 40), 40) if large else s.map.height)
	var x: int = clampi(window.get("x", int(actor.get("pos", {}).get("x", 0)) - w / 2) if large else 0, 0, int(s.map.width) - w)
	var y: int = clampi(window.get("y", int(actor.get("pos", {}).get("y", 0)) - h / 2) if large else 0, 0, int(s.map.height) - h)
	var own: Array = []
	for u: Dictionary in s.units.values():
		if u.owner != view.player_slot: continue
		var active: Variant = view.checked(q.is_active(s, u.id))
		if not view.error.is_empty(): return {}
		if active: own.append(u)
	var can_see: Callable = func(c: Dictionary) -> bool:
		if view.spectate: return true
		for u: Dictionary in own:
			var distance: Variant = view.checked(q.distance(u.pos, c))
			if not view.error.is_empty(): return false
			var perception: Variant = view.checked(q.perception(s, u.id))
			if not view.error.is_empty(): return false
			if distance > perception: continue
			var los: Variant = view.checked(q.los(s, u.pos, c))
			if not view.error.is_empty(): return false
			if los: return true
		return false
	var terrains: Array = []
	for id: String in s.map.terrain:
		if id not in terrains: terrains.append(id)
	terrains.sort()
	var symbols: Dictionary = {}
	for i: int in terrains.size(): symbols[terrains[i]] = SYMBOLS[i] if i < SYMBOLS.length() else "_%s" % i
	var legend: Array = []
	for u: Dictionary in view.units("brief"):
		var active: Variant = true if u.stale else view.checked(q.is_active(s, u.id))
		if not view.error.is_empty(): return {}
		if active: legend.append({"glyph": glyph(legend.size()), "id": u.id, "name": u.name, "owner": u.owner, "pos": u.pos, "stale": u.stale})
	var width: int = 1
	for u: Dictionary in legend: width = maxi(width, u.glyph.length())
	for symbol: String in symbols.values(): width = maxi(width, symbol.length())
	var header := " ".repeat(w * width)
	for xx: int in range(x, x + w):
		var label := str(xx)
		var at: int = (xx - x) * width
		if xx % 5 == 0 and at + label.length() <= header.length(): header = header.substr(0, at) + label + header.substr(at + label.length())
	var rows: Array = ["     " + header]
	var visible_terrains: Array = []
	var drawn: Array = []
	var exits: Variant = view.checked(q.exits_for(s, view.player_slot))
	if not view.error.is_empty(): return {}
	for yy: int in range(y, y + h):
		var row: String = str(yy).lpad(4) + " " if yy % 5 == 0 else "     "
		for xx: int in range(x, x + w):
			var c := {"x": xx, "y": yy}
			var units: Array = legend.filter(func(u: Dictionary) -> bool: return not u.stale and u.pos.x == xx and u.pos.y == yy)
			var terrain: String = s.map.terrain[yy * int(s.map.width) + xx]
			var see: bool = can_see.call(c)
			if not view.error.is_empty(): return {}
			if not units.is_empty(): drawn.append(units[0].glyph)
			elif see and terrain not in visible_terrains: visible_terrains.append(terrain)
			var exit: bool = exits.any(func(p: Dictionary) -> bool: return p.x == xx and p.y == yy)
			row += (">" if exit else units[0].glyph if not units.is_empty() else symbols[terrain] if see else "?").rpad(width)
		rows.append(row)
	visible_terrains.sort()
	var terrain_legend: Array = []
	for id: String in visible_terrains:
		var def: Variant = view.session.content_db.get_def("terrain", id)
		var effects: Array = []
		for ref: Variant in def.onEnter: effects.append("進入：" + effect_summary(view, ref))
		for ref: Variant in def.onTurnStart: effects.append("回合開始：" + effect_summary(view, ref))
		terrain_legend.append({"id": id, "glyph": symbols[id], "name": view.content_name("terrain", id), "cover": view.display(def.cover), "moveCost": view.display(def.moveCost), "blocksLos": def.blocksLos, "effects": effects})
	var keys: Array = ["> 出口（靜態；有單位時仍畫出口，單位見圖例座標）", "? 不可見"]
	for t: Dictionary in terrain_legend:
		var costs: Array = []
		for key: String in t.moveCost: costs.append("%s %s" % [key, t.moveCost[key] if t.moveCost[key] != null else "不可通行"])
		keys.append("%s %s：掩蔽 %s；移動成本 %s%s%s" % [t.glyph, t.name, t.cover, "/".join(costs), "；擋視線" if t.blocksLos else "", "；" + "；".join(t.effects) if not t.effects.is_empty() else ""])
	return {"rows": rows, "legend": legend.filter(func(u: Dictionary) -> bool: return u.glyph in drawn), "terrainLegend": terrain_legend, "cellWidth": width, "window": {"x": x, "y": y, "w": w, "h": h}, "key": "\n".join(keys)}
