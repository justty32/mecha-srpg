extends Control

signal cell_pressed(cell: Vector2i)
signal cell_hovered(cell: Vector2i)
signal viewport_changed(rect: Rect2i)

const Zoom = preload("res://game/ui/shared/zoom.gd")
const Painter = preload("res://game/ui/shared/grid_painter.gd")

var map_size := Vector2i(20, 20)
var origin := Vector2i.ZERO
var tile_size: int = 48
var cells: Dictionary = {}
var _dragging: bool = false
var _drag_start := Vector2.ZERO
var _moved: bool = false
var _last_rect := Rect2i()
var _drag_last := Vector2.ZERO
var _drag_fraction := Vector2.ZERO
var _touch_index: int = -1

func _ready() -> void:
	custom_minimum_size = Vector2(220, 220)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	resized.connect(_announce)
	mouse_exited.connect(cancel_drag)

func visible_rect() -> Rect2i:
	return Rect2i(origin, Vector2i(mini(map_size.x - origin.x, ceili(size.x / tile_size)), mini(map_size.y - origin.y, ceili(size.y / tile_size))))

func set_map(dimensions: Vector2i, values: Array) -> void:
	map_size = dimensions
	cells.clear()
	for cell: Dictionary in values:
		cells[Vector2i(int(cell.x), int(cell.y))] = cell
	pan_to(origin)

func pan_to(value: Vector2i) -> void:
	var span := Vector2i(maxi(1, floori(size.x / tile_size)), maxi(1, floori(size.y / tile_size)))
	origin = Vector2i(clampi(value.x, 0, maxi(0, map_size.x - span.x)), clampi(value.y, 0, maxi(0, map_size.y - span.y)))
	_announce()

func zoom(amount: int) -> void:
	tile_size = clampi(tile_size + amount, 12, 96)
	pan_to(origin)

func zoom_step(direction: int, anchor: Vector2i = Vector2i(-1, -1)) -> void:
	var old := visible_rect()
	var at: Vector2i = old.get_center() if anchor.x < 0 else anchor
	tile_size = roundi(Zoom.zoom_step(tile_size, direction))
	var span := Vector2i(maxi(1, floori(size.x / tile_size)), maxi(1, floori(size.y / tile_size)))
	pan_to(Zoom.anchor_viewport(old, span, at, map_size))

func fit_map() -> void:
	tile_size = Zoom.fit_cell_size(size.x, size.y, map_size.x, map_size.y)
	pan_to(origin)

func _announce() -> void:
	queue_redraw()
	var rect := visible_rect()
	if rect != _last_rect:
		_last_rect = rect
		viewport_changed.emit(rect)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c1620"))
	var area := visible_rect()
	var font: Font = get_theme_default_font()
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell: Dictionary = cells.get(Vector2i(x, y), {})
			var rect := Rect2(Vector2(Vector2i(x, y) - origin) * tile_size, Vector2.ONE * (tile_size - 1))
			var terrain: Dictionary = cell.terrain if cell.get("terrain") is Dictionary else {}
			var fill := Color.from_string(str(terrain.get("color", "#243c43")), Color("243c43"))
			if cell.get("highlight", "") in ["reach", "path"]:
				fill = fill.lerp(Color("3d969d"), 0.55)
			elif cell.get("highlight", "") in ["target", "range"]:
				fill = fill.lerp(Color("b16b4b"), 0.5)
			draw_rect(rect, fill)
			Painter.terrain(self, rect, terrain, Vector2i(x, y))
			var unit: Dictionary = cell.unit if cell.get("unit") is Dictionary else {}
			if not unit.is_empty():
				Painter.unit(self, rect, unit, font)
			elif tile_size >= 40:
				draw_string(font, rect.position + Vector2(7, tile_size * 0.62), str(terrain.get("glyph", "·")), HORIZONTAL_ALIGNMENT_LEFT, tile_size - 8, 16, Color("78999d"))
			Painter.highlight(self, rect, cell)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			var was_dragging: bool = _dragging
			_dragging = button.pressed
			if button.pressed:
				_drag_start = button.position
				_drag_last = button.position
				_drag_fraction = Vector2.ZERO
				_moved = false
			elif was_dragging and not _moved:
				cell_pressed.emit(_at(button.position))
		elif button.pressed and button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var amount: int = -2 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 2
			pan_to(origin + (Vector2i(amount, 0) if button.shift_pressed else Vector2i(0, amount)))
		accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _dragging:
			var delta: Vector2 = motion.position - _drag_start
			_moved = _moved or delta.length() > 6
			if _moved:
				_drag_to(motion.position)
		else:
			cell_hovered.emit(_at(motion.position))
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _touch_index >= 0 and touch.index != _touch_index:
			cancel_drag()
			return
		if not touch.pressed and touch.index != _touch_index:
			return
		var was_dragging: bool = _dragging
		_dragging = touch.pressed
		if touch.pressed:
			_touch_index = touch.index
			_drag_start = touch.position
			_drag_last = touch.position
			_drag_fraction = Vector2.ZERO
			_moved = false
		else:
			_touch_index = -1
			if was_dragging and not _moved:
				cell_pressed.emit(_at(touch.position))
	elif event is InputEventScreenDrag and _dragging:
		var drag := event as InputEventScreenDrag
		if drag.index != _touch_index:
			return
		var delta: Vector2 = drag.position - _drag_start
		_moved = _moved or delta.length() > 6
		if _moved:
			_drag_to(drag.position)

func _drag_to(point: Vector2) -> void:
	_drag_fraction += point - _drag_last
	_drag_last = point
	var step := Vector2i(_drag_fraction / tile_size)
	var desired: Vector2i = origin - step
	pan_to(desired)
	_drag_fraction -= Vector2(step) * tile_size
	if desired.x != origin.x:
		_drag_fraction.x = 0
	if desired.y != origin.y:
		_drag_fraction.y = 0

func cancel_drag() -> void:
	_dragging = false
	_moved = false
	_touch_index = -1
	_drag_fraction = Vector2.ZERO

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		cancel_drag()

func _at(point: Vector2) -> Vector2i:
	return Vector2i(clampi(origin.x + floori(point.x / tile_size), 0, map_size.x - 1), clampi(origin.y + floori(point.y / tile_size), 0, map_size.y - 1))
