extends RefCounted

var session: Variant
var units: Variant
var viewport := Rect2i(0, 0, 40, 25)
var known_objects: Dictionary = {}

func _init(value: Variant, unit_views: Variant) -> void:
	session = value
	units = unit_views
	set_viewport(viewport)

func set_viewport(rect: Rect2i) -> void:
	var map: Dictionary = session.state.map
	var span := Vector2i(clampi(rect.size.x, 1, map.width), clampi(rect.size.y, 1, map.height))
	viewport = Rect2i(Vector2i(clampi(rect.position.x, 0, map.width - span.x), clampi(rect.position.y, 0, map.height - span.y)), span)

func object_known(object: Dictionary) -> bool:
	var source: String = str(object.get("sourceUnit", ""))
	var s: Dictionary = session.state
	if source.is_empty() or s.units.get(source, {}).get("owner") == session.player_slot or known_objects.has(object.id):
		return true
	for unit: Dictionary in s.units.values():
		if unit.owner == session.player_slot and session.query.is_active(s, unit.id) == true:
			var perception: Variant = units.checked(session.query.perception(s, unit.id))
			if perception != null and session.query.distance(unit.pos, object.at) <= perception:
				known_objects[object.id] = true
				return true
	return false

func cell(x: int, y: int) -> Dictionary:
	var s: Dictionary = session.state
	var terrain: Variant = session.db.get_def("terrain", s.map.terrain[y * int(s.map.width) + x])
	var result := {"x": x, "y": y, "terrain": {"id": terrain.id, "name": terrain.name, "color": terrain.color, "glyph": terrain.glyph, "height": terrain.height, "cover": terrain.cover, "blocksLos": terrain.blocksLos}, "objects": []}
	var at := {"x": x, "y": y}
	var exits: Variant = units.checked(session.query.exits_for(s, session.player_slot))
	var retreat: Variant = units.checked(session.query.retreat_cells_for(s, session.player_slot))
	if exits == null or retreat == null:
		return result
	var explicit: bool = exits.any(func(c: Dictionary) -> bool: return c.x == x and c.y == y)
	var allowed: bool = retreat.any(func(c: Dictionary) -> bool: return c.x == x and c.y == y)
	if explicit or allowed:
		result["exit"] = {"kind": "explicit" if explicit else "boundary", "retreatAllowed": allowed}
	if terrain.has("destructible") and s.map.get("featureHp", {}).get("%s,%s" % [x, y], 0) > 0:
		result["feature"] = {"hp": s.map.featureHp["%s,%s" % [x, y]], "max": terrain.destructible.hp}
	for object: Dictionary in s.map.get("objects", []):
		if not object.get("collected", false) and object.at.x == x and object.at.y == y and object_known(object):
			var notes: Array[String] = []
			for ref: Variant in object.get("effects", []):
				var effect: Variant = session.db.get_def("effect", ref if ref is String else ref.effect)
				if effect != null: notes.append(effect.name)
			if object.get("debris", 0) > 0: notes.append("碎石彈藥 +%s" % object.debris)
			for material: String in object.get("salvage", {}): notes.append("%s +%s" % [{"scrap":"廢料", "flesh":"生質"}.get(material, material), object.salvage[material]])
			result.objects.append({"id": object.id, "name": object.name, "kind": object.kind, "note": "、".join(notes) if not notes.is_empty() else "僅供查看"})
	var knowledge: Dictionary = s.knowledge.get(session.player_slot, {})
	var id: Variant = units.checked(session.query.unit_at(s, at))
	if id != null and s.units[id].owner != session.player_slot and id not in knowledge.get("visible", []) and not s.get("rt", {}).get("presences", {}).has(id):
		id = null
	if id == null:
		var ids: Array = knowledge.get("lastSeen", {}).keys()
		ids.sort()
		for candidate: String in ids:
			if s.units.has(candidate) and s.units[candidate].owner != session.player_slot and candidate not in knowledge.get("visible", []) and knowledge.lastSeen[candidate].cell.x == x and knowledge.lastSeen[candidate].cell.y == y:
				id = candidate
				break
	if id == null:
		return result
	var view: Dictionary = units.unit(id)
	if view.is_empty():
		return result
	var hp: float = 0
	var maximum: float = 0
	var unknown: bool = false
	for part: Dictionary in view.parts:
		for layer: Dictionary in part.layers:
			if layer.structural:
				maximum += layer.max
				unknown = unknown or layer.hp == null
				hp += layer.hp if layer.hp != null else 0
	result["unit"] = {"id": id, "name": view.name, "label": view.frameName.left(2), "side": view.side, "owner": view.owner, "stale": view.stale, "seenRound": view.seenRound, "selectable": view.selectable, "status": view.status, "active": id == session.actor() and not view.stale, "hpRatio": null if unknown or maximum == 0 else clampf(hp / maximum, 0, 1)}
	result.unit.status = "presence" if not view.selectable else ("derelict" if view.status == "棄機" else "active")
	if view.side == "self":
		for pool: Dictionary in view.pools:
			if pool.id == "blood":
				var blood: Dictionary = pool.duplicate()
				blood["bleeding"] = s.units[id].effects.any(func(e: Dictionary) -> bool:
					var definition: Variant = session.db.get_def("effect", e.effect)
					return definition != null and "bleeding" in definition.tags)
				result.unit["blood"] = blood
	if view.has("presenceNote"): result.unit["notice"] = view.presenceNote + "\n" + view.get("auraNote", "")
	return result
