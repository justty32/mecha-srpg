extends RefCounted

static func fit_cell_size(panel_width: float, panel_height: float, map_width: int, map_height: int) -> int:
	return clampi(floori(minf(panel_width / maxi(1, map_width), panel_height / maxi(1, map_height))), 24, 72)

static func zoom_step(value: float, direction: int) -> float:
	return clampf(value * 1.25 if direction > 0 else value / 1.25, 12, 96)

static func anchor_viewport(old: Rect2i, next: Vector2i, at: Vector2i, map_size: Vector2i) -> Vector2i:
	return Vector2i(_axis(old.position.x, old.size.x, next.x, at.x, map_size.x), _axis(old.position.y, old.size.y, next.y, at.y, map_size.y))

static func _axis(origin: int, span: int, next: int, cell: int, total: int) -> int:
	var ratio: float = clampf((cell - origin + 0.5) / maxi(1, span), 0, 1)
	var desired: int = roundi(cell + 0.5 - ratio * next)
	return clampi(clampi(desired, cell - next + 1, cell), 0, maxi(0, total - next))
