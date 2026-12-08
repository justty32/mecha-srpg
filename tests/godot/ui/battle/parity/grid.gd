extends RefCounted

const Page = preload("res://scenes/battle/page.tscn")
const Reaper = preload("res://game/ui/shared/job_reaper.gd")

static func run(t: Variant, db: Variant, tree: SceneTree) -> void:
	var page: Variant = Page.instantiate()
	page.configure({"db": db, "scenario": "debug-big", "size": 160, "seed": 1})
	tree.root.add_child(page)
	await tree.process_frame
	await tree.process_frame
	page._timer.stop()
	var grid: Variant = page.grid
	grid.tile_size = 24
	grid.pan_to(Vector2i(10, 10))
	var clicks: Array = []
	var capture := func(cell: Vector2i) -> void: clicks.append(cell)
	grid.cell_pressed.connect(capture)
	t.begin("grid/mouse-jitter-drag-tap")
	var commands: Array = page.controller.session.inner.commands.duplicate(true)
	var at := Vector2(80, 80)
	_mouse(grid, true, at)
	for _index: int in range(8):
		_motion(grid, at + Vector2(6, 0))
		_motion(grid, at)
	_mouse(grid, false, at)
	t.eq(clicks.size(), 1, "micro jitter retains exactly one tap")
	t.eq(grid.origin, Vector2i(10, 10), "micro jitter does not pan")
	var before: Vector2i = grid.origin
	_mouse(grid, true, at)
	_motion(grid, at + Vector2(-72, 0))
	_mouse(grid, false, at + Vector2(-72, 0))
	t.eq(grid.origin.x, before.x + 3, "mouse drag pans exact cell distance")
	t.eq(clicks.size(), 1, "drag suppresses click")
	_mouse(grid, true, at)
	_mouse(grid, false, at)
	t.eq(clicks.size(), 2, "next clean tap recovers")
	t.eq(page.controller.session.inner.commands, commands, "mouse pan/tap never submits a move outside reachable area")
	t.end()
	t.begin("grid/cancel-multitouch-boundary")
	_mouse(grid, true, at)
	grid.cancel_drag()
	_mouse(grid, false, at)
	t.eq(clicks.size(), 2, "external cancel suppresses release tap")
	_touch(grid, true, at, 0)
	_touch(grid, true, at + Vector2(10, 0), 1)
	_touch(grid, false, at, 0)
	_touch(grid, false, at, 1)
	t.eq(clicks.size(), 2, "multi-touch cancels ambiguous tap")
	_touch(grid, true, at, 0)
	_touch(grid, false, at, 0)
	t.eq(clicks.size(), 3, "single touch recovers after multi-touch")
	grid.pan_to(Vector2i.ZERO)
	_mouse(grid, true, at)
	_motion(grid, at + Vector2(120, 0))
	t.eq(grid.origin.x, 0, "left bound clamps overshoot")
	_motion(grid, at + Vector2(96, 0))
	t.eq(grid.origin.x, 1, "same gesture reverses immediately after boundary clamp")
	_mouse(grid, false, at + Vector2(96, 0))
	t.eq(page.controller.session.inner.commands, commands, "cancel and boundary reversal preserve command history")
	t.end()
	t.begin("grid/touch-cancel-event")
	var count: int = clicks.size()
	_touch(grid, true, at, 0)
	var cancelled := InputEventScreenTouch.new()
	cancelled.index = 0
	cancelled.position = at
	cancelled.pressed = false
	cancelled.canceled = true
	grid._gui_input(cancelled)
	t.eq(clicks.size(), count, "native canceled touch never becomes a tap")
	t.end()
	t.begin("grid/wheel-and-ctrl-zoom")
	grid.pan_to(Vector2i(20, 20))
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = at
	var previous: Vector2i = grid.origin
	grid._gui_input(wheel)
	t.ok(grid.origin.y > previous.y and grid.origin.x == previous.x, "ordinary wheel pans vertically")
	wheel.shift_pressed = true
	previous = grid.origin
	grid._gui_input(wheel)
	t.ok(grid.origin.x > previous.x and grid.origin.y == previous.y, "shift-wheel pans horizontally")
	wheel.shift_pressed = false
	wheel.ctrl_pressed = true
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	var old_size: int = grid.tile_size
	previous = grid.origin
	grid._gui_input(wheel)
	t.ok(grid.tile_size > old_size, "Ctrl-wheel zooms instead of ordinary pan")
	t.end()
	t.begin("e2e/160-input-and-culling")
	var move := InputEventKey.new()
	move.keycode = KEY_RIGHT
	move.shift_pressed = true
	move.pressed = true
	var old_origin: Vector2i = grid.origin
	t.ok(page.handle_key(move), "real page consumes Shift+Arrow")
	t.ok(grid.origin.x > old_origin.x, "page keymap pans actual grid")
	t.ok(grid.cells.size() <= grid.visible_rect().get_area(), "native cells restricted to visible viewport")
	t.ok(grid.get_child_count() < 10, "160 map has no per-cell Node flood")
	t.eq(page.controller.session.inner.commands, commands, "all navigation/zoom leaves exact commands unchanged")
	t.end()
	grid.cell_pressed.disconnect(capture)
	page.dispose()
	page.queue_free()
	await tree.process_frame
	await Reaper.ensure(tree).wait_until_drained()

static func _mouse(grid: Variant, pressed: bool, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	grid._gui_input(event)

static func _motion(grid: Variant, point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	grid._gui_input(event)

static func _touch(grid: Variant, pressed: bool, point: Vector2, index: int) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = point
	grid._gui_input(event)
