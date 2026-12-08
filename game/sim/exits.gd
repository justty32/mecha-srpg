extends RefCounted

const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Undefined = preload("res://game/core/undefined.gd")
const EDGES := ["left", "right", "top", "bottom"]


static func edge_cells(width: int, height: int, edge: String) -> Array:
	var cells: Array = []
	if edge == "left" or edge == "right":
		for y in range(height):
			cells.append({"x": 0 if edge == "left" else width - 1, "y": y})
	else:
		for x in range(width):
			cells.append({"x": x, "y": 0 if edge == "top" else height - 1})
	return cells


static func materialize_exits(map: Dictionary) -> Variant:
	var explicit: Variant = map.get("exitsBySlot", Undefined.value())
	var exits: Dictionary = explicit if explicit is Dictionary else {}
	var zones: Dictionary = map.get("deployZones", {})
	var slots: Array = exits.keys()
	for slot in zones:
		if slot not in slots:
			slots.append(slot)
	slots.sort_custom(Canonical._utf16_less)
	var result: Dictionary = {}
	for slot in slots:
		if exits.has(slot):
			var copied := Clone.clone_value(exits[slot])
			if not Result.is_ok(copied):
				return copied
			result[slot] = copied.value
			continue
		var zone: Array = zones.get(slot, [])
		if zone.is_empty():
			continue
		var distances: Array = [0, 0, 0, 0]
		for cell in zone:
			distances[0] += cell.x
			distances[1] += map.width - 1 - cell.x
			distances[2] += cell.y
			distances[3] += map.height - 1 - cell.y
		result[slot] = edge_cells(map.width, map.height, EDGES[distances.find(distances.min())])
	return result if not Undefined.is_undefined(explicit) or not result.is_empty() else Undefined.value()
