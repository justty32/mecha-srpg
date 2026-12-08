extends RefCounted

static func exits_for(s: Dictionary, slot: String) -> Array:
	var runtime: Dictionary = s.get("rt", {})
	var cells: Array = runtime.get("exitsBySlot", {}).get(slot, runtime.get("exits", []))
	return cells.map(func(cell: Dictionary) -> Dictionary: return cell.duplicate())

static func retreat_cells_for(s: Dictionary, slot: String) -> Array:
	var runtime: Dictionary = s.get("rt", {})
	if runtime.get("noRetreat", false):
		return []
	var cells := exits_for(s, slot)
	# An explicitly empty per-slot list disables exits for that slot.
	if not cells.is_empty() or runtime.get("exitsBySlot", {}).has(slot):
		return cells
	var width: int = s.map.width
	var height: int = s.map.height
	for y: int in range(height):
		if y == 0 or y == height - 1:
			for x: int in range(width):
				cells.append({"x": x, "y": y})
		elif width > 0:
			cells.append({"x": 0, "y": y})
			if width > 1:
				cells.append({"x": width - 1, "y": y})
	return cells
