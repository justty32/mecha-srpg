extends Control

var grid: Control
var items: Array = []
var epoch: int = -1
var last_id: int = 0
var _timer: Timer

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(func() -> void: items.clear(); queue_redraw())
	add_child(_timer)

func present(fx: Dictionary, animation: int) -> void:
	if fx.epoch != epoch:
		items.clear()
		epoch = fx.epoch
	for item: Dictionary in fx.items:
		if item.id <= last_id: continue
		last_id = item.id
		if animation == 2 and item.kind == "attack": continue
		items.append(item)
	if not items.is_empty(): _timer.start(0.6 if animation == 0 else 0.2)
	queue_redraw()

func point(cell: Dictionary) -> Vector2:
	return (Vector2(cell.x, cell.y) - Vector2(grid.origin) + Vector2(0.5, 0.5)) * grid.tile_size

func _draw() -> void:
	if grid == null: return
	for item: Dictionary in items:
		if item.kind == "path":
			for index: int in range(1, item.cells.size()):
				draw_line(point(item.cells[index - 1]), point(item.cells[index]), Color("6ddfe1"), 3, true)
		elif item.kind == "attack":
			draw_line(point(item.from), point(item.to), Color("f3c16b"), 3, true)
			draw_arc(point(item.to), grid.tile_size * 0.35, 0, TAU, 24, Color("f3c16b"), 2, true)
		elif item.kind == "float":
			draw_string(get_theme_default_font(), point(item.at) + Vector2(-14, -12), item.text, HORIZONTAL_ALIGNMENT_LEFT, 240, 18, Color("f8d493"))

func clear() -> void:
	items.clear()
	if _timer != null: _timer.stop()
	queue_redraw()

func reset() -> void:
	clear()
	epoch = -1
	last_id = 0
