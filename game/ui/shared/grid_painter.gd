extends RefCounted

static func terrain(canvas: Control, rect: Rect2, definition: Dictionary, coordinate: Vector2i) -> void:
	var identifier: String = str(definition.get("id", ""))
	var ink := Color(0.64, 0.78, 0.79, 0.12)
	var center: Vector2 = rect.get_center()
	if "water" in identifier or "sea" in identifier:
		for index: int in range(3):
			var y: float = rect.position.y + rect.size.y * (index + 1) / 4.0
			canvas.draw_line(Vector2(rect.position.x + 5, y), Vector2(rect.end.x - 5, y), ink, 1)
	elif "hill" in identifier or "rock" in identifier or "mountain" in identifier:
		var extent: Vector2 = rect.size * 0.3
		canvas.draw_polyline(PackedVector2Array([center + Vector2(-extent.x, extent.y), center - Vector2(0, extent.y), center + extent]), ink, 1)
	else:
		var shift: float = float(posmod(coordinate.x * 7 + coordinate.y * 11, 5))
		canvas.draw_line(rect.position + Vector2(6 + shift, rect.size.y - 9), rect.position + Vector2(13 + shift, rect.size.y - 9), ink, 1)

static func unit(canvas: Control, rect: Rect2, data: Dictionary, font: Font) -> void:
	var side: String = str(data.get("side", "neutral"))
	var ink := Color("66d6db") if side in ["self", "ally"] else Color("edbd68")
	if data.get("stale", false) or data.get("status", "active") != "active":
		ink = Color("91a7b6")
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("132633")
	frame.border_color = ink.darkened(0.4)
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(5)
	canvas.draw_style_box(frame, rect.grow(-3))
	var center: Vector2 = rect.get_center() - Vector2(0, rect.size.y * 0.12)
	var scale: float = minf(rect.size.x / 48.0, 1.5)
	# 頭、肩、軀幹與腿的向量輪廓；陣營另以形狀區分。
	canvas.draw_rect(Rect2(center + Vector2(-3, -9) * scale, Vector2(6, 5) * scale), ink)
	canvas.draw_rect(Rect2(center + Vector2(-5, -3) * scale, Vector2(10, 9) * scale), ink.darkened(0.2))
	for signum: int in [-1, 1]:
		canvas.draw_line(center + Vector2(signum * 8, -3) * scale, center + Vector2(signum * 8, 5) * scale, ink, 3 * scale)
		canvas.draw_line(center + Vector2(signum * 3, 7) * scale, center + Vector2(signum * 4, 12) * scale, ink, 3 * scale)
	var marker: Vector2 = rect.position + Vector2(7, 7)
	if side == "enemy":
		canvas.draw_colored_polygon(PackedVector2Array([marker + Vector2(0, -3), marker + Vector2(3, 0), marker + Vector2(0, 3), marker + Vector2(-3, 0)]), ink)
	else:
		canvas.draw_circle(marker, 3, ink)
	if rect.size.x >= 40:
		canvas.draw_string(font, rect.position + Vector2(5, rect.size.y - 6), str(data.get("label", "機")).left(3), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8, 14, ink)
	var ratio: Variant = data.get("hpRatio")
	if ratio is float or ratio is int:
		canvas.draw_rect(Rect2(rect.position + Vector2(5, rect.size.y - 4), Vector2((rect.size.x - 10) * clampf(float(ratio), 0, 1), 2)), ink)

static func highlight(canvas: Control, rect: Rect2, data: Dictionary) -> void:
	var exit: Dictionary = data.exit if data.get("exit") is Dictionary else {}
	if not exit.is_empty():
		var ink := Color("66d6db") if exit.get("retreatAllowed", false) else Color("91a7b6")
		var start: Vector2 = rect.position + Vector2(4, 5)
		canvas.draw_line(start, start + Vector2(10, 0), ink, 2)
		canvas.draw_line(start, start + Vector2(0, 10), ink, 2)
		if exit.get("kind", "explicit") == "explicit":
			canvas.draw_circle(start + Vector2(5, 5), 2, ink)
	if data.get("feature") is Dictionary:
		var feature: Dictionary = data.feature
		var anchor: Vector2 = rect.end - Vector2(10, 10)
		canvas.draw_rect(Rect2(anchor - Vector2(4, 4), Vector2(8, 8)), Color("adbaa2"), false, 1)
		if float(feature.get("hp", 0)) <= 0:
			canvas.draw_line(anchor - Vector2(4, 4), anchor + Vector2(4, 4), Color("adbaa2"), 1)
	if not data.get("objects", []).is_empty():
		var at: Vector2 = rect.position + Vector2(rect.size.x - 8, 8)
		canvas.draw_line(at - Vector2(3, 0), at + Vector2(3, 0), Color("edbd68"), 2)
		canvas.draw_line(at - Vector2(0, 3), at + Vector2(0, 3), Color("edbd68"), 2)
	if data.get("highlight", "") == "path":
		canvas.draw_rect(rect.grow(-4), Color("66d6db"), false, 2)
		canvas.draw_circle(rect.get_center(), 2, Color("e3edf3"))
	if data.get("highlight", "") == "target":
		canvas.draw_rect(rect.grow(-3), Color("edbd68"), false, 2)
	if data.get("selected", false):
		canvas.draw_rect(rect.grow(-1), Color("e3edf3"), false, 3)
	elif data.get("cursor", false):
		canvas.draw_rect(rect.grow(-2), Color("e3edf3"), false, 1)
