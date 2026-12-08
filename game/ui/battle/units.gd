extends RefCounted

const Text = preload("res://game/ui/battle/text.gd")
const POOL_LABELS := {"ap": "行動點", "hp": "生命", "heat": "熱量", "charge": "蓄能", "fatigue": "疲勞", "rune-round": "符文彈", "rune-shell": "符文砲彈"}
var session: Variant
var seen: Dictionary = {}
var error: String = ""

func _init(value: Variant) -> void:
	session = value

func checked(value: Variant) -> Variant:
	if value is Dictionary and value.has("error") and value.get("ok") == false:
		error = str(value.error)
		return null
	return value

func capture_visible() -> void:
	for id: String in session.state.knowledge.get(session.player_slot, {}).get("visible", []):
		unit(id)

func unit(id: String) -> Dictionary:
	var s: Dictionary = session.state
	var u: Dictionary = s.units.get(id, {})
	if u.is_empty():
		return {}
	var own: bool = u.owner == session.player_slot
	var knowledge: Dictionary = s.knowledge.get(session.player_slot, {})
	var public_presence: bool = s.get("rt", {}).get("presences", {}).has(id)
	var visible: bool = own or public_presence or id in knowledge.get("visible", [])
	var frame: Variant = session.db.get_def("frame", u.frame)
	if frame == null:
		frame = session.db.get_def("species", u.frame)
	var parts: Array = []
	var definitions: Variant = checked(session.query.part_defs(s, id))
	if definitions == null:
		return {}
	for definition: Dictionary in definitions:
		var layers: Array = []
		var layer_defs: Variant = checked(session.query.layer_defs(s, id, definition.id))
		if layer_defs == null:
			return {}
		for index: int in range(layer_defs.size()):
			var layer: Dictionary = layer_defs[index]
			var known_layers: Array = knowledge.get("revealed", {}).get(id, {}).get(definition.id, [])
			var hp: Variant = u.parts[definition.id].layers[index].hp if visible else (known_layers[index].get("hp") if index < known_layers.size() else null)
			layers.append({"type": Text.label(layer.type), "hp": hp, "max": layer.hp, "structural": layer.structural, "broken": hp != null and hp <= 0})
		var part := {"id": definition.id, "name": definition.name, "layers": layers, "broken": u.parts[definition.id].broken if visible else layers.any(func(l: Dictionary) -> bool: return l.structural and l.broken)}
		if own:
			part["functions"] = definition.functions.map(_function_label)
			part["components"] = _components(id, definition, u.parts[definition.id])
		parts.append(part)
	if not own and visible:
		seen[id] = {"parts": parts.duplicate(true), "round": s.round}
	elif not own and seen.has(id):
		parts = seen[id].parts.duplicate(true)
	var pools: Array = []
	var persons: Array = []
	var effects: Array = []
	if own:
		var declarations: Variant = checked(session.query.pool_decls(s, id))
		if declarations == null:
			return {}
		for pool: String in u.pools:
			var name: String = Text.label(pool)
			var minimum: float = 0
			var vital: bool = false
			for declaration: Dictionary in declarations:
				if declaration.id == pool:
					name = declaration.name
					minimum = declaration.get("min", 0)
					vital = declaration.get("vital", false)
			pools.append({"id": pool, "name": name, "cur": u.pools[pool].cur, "max": u.pools[pool].max, "min": minimum, "vital": vital})
		for pid: Variant in u.seats.values():
			var person: Dictionary = s.persons.get(pid, {})
			if person.is_empty():
				continue
			var person_def: Variant = session.db.get_def("person", person.def)
			persons.append({"id": pid, "name": person_def.name, "role": person.get("seat", {}).get("role", "乘員")})
			for pool: String in person.pools:
				pools.append({"id": "%s:%s" % [pid, pool], "name": "%s／%s" % [person_def.name, Text.label(pool)], "cur": person.pools[pool].cur, "max": person.pools[pool].max})
		for effect: Dictionary in u.effects:
			var definition: Variant = session.db.get_def("effect", effect.effect)
			if definition != null and not definition.get("ui", {}).get("hidden", false):
				effects.append({"name": definition.name, "stacks": effect.stacks, "remaining": effect.remaining})
	var status: String = s.get("rt", {}).get("unitStatus", {}).get(id, "active") if visible else "未知"
	var result := {"id": id, "name": Text.unit_name(session.db, s, id, own), "frameName": frame.name, "owner": u.owner, "side": "self" if own else "enemy", "pos": u.pos.duplicate() if visible else knowledge.get("lastSeen", {}).get(id, {}).get("cell", {"x": -1, "y": -1}).duplicate(), "stale": not visible, "seenRound": seen.get(id, {}).get("round"), "parts": parts, "pools": pools, "persons": persons, "effects": effects, "status": Text.label(status), "selectable": status != "presence", "controlMode": u.controlMode if own else "未知"}
	if not visible: result.name = frame.name
	var movement: String = "leg"
	for tag: String in frame.tags:
		if session.db.registries.get("locomotion", {}).has(tag):
			movement = tag
			break
	result["movementName"] = Text.label(movement)
	result["frameClassName"] = {"mechanical":"機械", "bio":"生體", "ancient":"古代機"}.get(frame.get("cls", "bio"), "機械")
	if visible and frame.has("family"):
		result["familyName"] = {"alien":"異形", "beast":"野獸", "insect":"蟲類", "mycelium":"菌絲"}.get(frame.family, frame.family)
		result["ecologyNotes"] = []
		for entry: Array in [["molt", "蛻皮：條件成熟時會蛻變成另一形態。"], ["spawner", "育幼：會孵育子獸加入戰場。"], ["telegraph", "預告：具備攻擊前兆，並非當下攻擊意圖。"]]:
			if frame.get("behaviors", {}).has(entry[0]): result.ecologyNotes.append(entry[1])
	if status == "presence":
		result["presenceNote"] = "在場／不可交戰：迎戰前不能攻擊或捕捉，仍佔據此格。"
	if public_presence:
		var aura: Variant = session.db.get_def("effect", s.rt.presences[id].aura)
		result["auraNote"] = "光環：%s（影響全場敵我作戰單位）" % aura.name if aura != null else ""
	if visible and u.has("defense") and u.defense != null:
		result["defenseNote"] = "已準備%s：%s · 剩餘 %s 次" % ["盾擋" if u.defense.kind == "block" else "招架", u.defense.part, u.defense.charges]
	if own:
		var budget: Variant = checked(session.inner.movement_budget(id))
		if budget != null:
			result["movement"] = budget
	return result

func _function_label(id: String) -> String:
	var name: String = session.db.registries.get("part-functions", {}).get(id, {}).get("name", "")
	if not name.is_empty() and name != id: return name
	var translated: String = Text.label(id)
	return "其他功能" if translated == id else translated

func _components(id: String, definition: Dictionary, state_part: Dictionary) -> Array:
	var out: Array = []
	var installed: Array = state_part.components.keys()
	for index: int in range(installed.size()):
		var slot: String = installed[index]
		var component_id: Variant = state_part.components[slot]
		if component_id == null: continue
		var component: Variant = session.db.get_def("component", component_id)
		if component == null: continue
		var functions: Array = []
		for ability_id: String in component.abilities:
			var ability: Variant = session.db.get_def("ability", ability_id)
			if ability != null: functions.append("能力：" + ability.name)
		for pool: Dictionary in component.pools: functions.append("資源：" + pool.name)
		var modifications: Array = component.get("poolMods", [])
		if not modifications.is_empty():
			var declarations: Variant = checked(session.query.pool_decls(session.state, id))
			if declarations == null: return []
			for modification: Dictionary in modifications:
				var name: String = POOL_LABELS.get(modification.pool, "未命名資源")
				for pool: Dictionary in declarations:
					if pool.id == modification.pool: name = pool.name
				functions.append("調整資源：" + name)
		if not component.get("attrMods", []).is_empty(): functions.append("調整機體性能")
		if not component.get("layersAdd", []).is_empty(): functions.append("加裝防護層")
		if functions.is_empty(): functions = definition.functions.map(_function_label)
		var slot_index: int = definition.slots.find_custom(func(item: Dictionary) -> bool: return item.id == slot)
		out.append({"id": component_id, "slot": "插槽 %s" % (slot_index + 1 if slot_index >= 0 else index + 1), "name": component.name, "functions": functions})
	return out
