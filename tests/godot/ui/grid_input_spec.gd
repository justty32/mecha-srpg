extends RefCounted

static func run(t: Variant, grid: Variant) -> void:
	grid.tile_size = 48
	grid.pan_to(Vector2i.ZERO)
	var clicks: Array = []
	grid.cell_pressed.connect(func(cell: Vector2i) -> void: clicks.append(cell))
	grid._gui_input(_mouse(Vector2(20, 20), true))
	_motion(grid, Vector2(120, 20))
	t.eq(grid.origin, Vector2i.ZERO, "drag clamps boundary")
	_motion(grid, Vector2(72, 20))
	t.eq(grid.origin, Vector2i(1, 0), "same drag immediately reverses at boundary")
	grid._gui_input(_mouse(Vector2(72, 20), false))
	t.eq(clicks.size(), 0, "drag suppresses click")
	grid._gui_input(_mouse(Vector2(20, 20), true))
	grid.cancel_drag()
	grid._gui_input(_mouse(Vector2(20, 20), false))
	t.eq(clicks.size(), 0, "cancel suppresses pending click")
	grid._gui_input(_touch(0, true))
	grid._gui_input(_touch(1, true))
	grid._gui_input(_touch(0, false))
	t.eq(clicks.size(), 0, "multitouch cancels gesture")
	grid._gui_input(_mouse(Vector2(20, 20), true))
	grid._gui_input(_mouse(Vector2(20, 20), false))
	t.eq(clicks.size(), 1, "next tap remains usable")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.shift_pressed = true
	var before: Vector2i = grid.origin
	grid._gui_input(wheel)
	t.eq(grid.origin, before + Vector2i(2, 0), "shift wheel routes horizontal pan")

static func _mouse(point: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = pressed
	return event

static func _motion(grid: Variant, point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	grid._gui_input(event)

static func _touch(index: int, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = Vector2(20, 20)
	event.index = index
	event.pressed = pressed
	return event
