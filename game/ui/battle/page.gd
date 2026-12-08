extends Control
signal route_requested(route: Dictionary)
signal battle_finished(result: Dictionary)
const Controller = preload("res://game/ui/battle/controller.gd")
const Keys = preload("res://game/ui/battle/keys.gd")
const Details = preload("res://game/ui/battle/details.gd")
const Widgets = preload("res://game/ui/shared/widgets.gd")
const Grid = preload("res://game/ui/shared/grid.gd")
const Shortcuts = preload("res://game/ui/battle/shortcuts.gd")
const Effects = preload("res://game/ui/battle/effects.gd")
const DisplaySettings = preload("res://game/ui/battle/display_settings.gd")
const Refresh = preload("res://game/ui/battle/page_refresh.gd")
const AsyncFlow = preload("res://game/ui/battle/async_flow.gd")
var ai_flow: RefCounted
var scenario_loader: Callable
var action_sink: Callable
var _presentation_rect := Rect2i()
var controller: Variant
var context: Dictionary = {}
var last_snapshot: Dictionary = {}
var grid: Control
var body: HBoxContainer
var board_column: VBoxContainer
var detail_scroll: ScrollContainer
var detail_column: VBoxContainer
var command_column: VBoxContainer
var quick_column: VBoxContainer
var part_column: VBoxContainer
var header: Label
var mission: Label
var status: Label
var unit_details: Label
var inspect: Label
var help: Label
var confirm_label: Label
var confirm_row: HBoxContainer
var outcome: Label
var log_list: VBoxContainer
var log_scroll: ScrollContainer
var scenario_choice: OptionButton
var spectate: CheckButton
var animation: OptionButton
var detail_toggle: Button
var buttons: Dictionary = {}
var quick_buttons: Dictionary = {}
var part_buttons: Dictionary = {}
var log_buttons: Dictionary = {}
var _timer: Timer
var _updating: bool = false
var _finished: bool = false
var _show_details: bool = false
var _scenario_ids: Array = []
var shortcuts: VBoxContainer
var effects: Control
var display_settings: Variant
func configure(value: Dictionary) -> void:
	context = value.duplicate()
	context["boundedReplay"] = true
	context["autoAdvance"] = false
	var created: Dictionary = Controller.create(context)
	if created.ok:
		controller = created.value
	else:
		context["error"] = str(created.get("error", "無法建立戰鬥"))
	if is_node_ready(): ai_flow = AsyncFlow.new(self)
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	header = Widgets.label("戰術終端", 28)
	root.add_child(header)
	var toolbar := HFlowContainer.new()
	root.add_child(toolbar)
	scenario_choice = OptionButton.new()
	scenario_choice.fit_to_longest_item = false
	scenario_choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	scenario_choice.custom_minimum_size = Vector2(180, 44)
	if controller != null:
		for definition: Dictionary in controller.session.db.all("scenario"):
			_scenario_ids.append(definition.id)
			scenario_choice.add_item(definition.get("name", definition.id))
		_scenario_ids.append("debug-big")
		scenario_choice.add_item("160×160 大地圖")
		var chosen: int = _scenario_ids.find(context.get("scenario", "scenario/skirmish-whitegloves"))
		if chosen >= 0: scenario_choice.select(chosen)
	toolbar.add_child(scenario_choice)
	scenario_choice.disabled = context.has("session")
	scenario_choice.item_selected.connect(_scenario_changed)
	spectate = CheckButton.new()
	spectate.text = "全 AI 觀戰"
	spectate.button_pressed = context.get("spectate", false)
	toolbar.add_child(spectate)
	var restart := Widgets.button("載入情境", _restart)
	restart.disabled = context.has("session")
	toolbar.add_child(restart)
	for entry: Array in [["＋", 1], ["－", -1], ["貼合", 0]]:
		toolbar.add_child(Widgets.button(entry[0], _action.bind({"type": "zoom", "dir": entry[1]})))
	animation = OptionButton.new()
	for label: String in ["動畫：開", "動畫：快", "動畫：關"]: animation.add_item(label)
	display_settings = DisplaySettings.new()
	animation.select(context.get("animation", display_settings.animation))
	animation.item_selected.connect(func(mode: int) -> void: display_settings.save(mode, display_settings.zoom))
	animation.custom_minimum_size.y = 44
	toolbar.add_child(animation)
	detail_toggle = Widgets.button("詳情／地圖", _toggle_details)
	toolbar.add_child(detail_toggle)
	mission = Widgets.label("")
	mission.visible = false
	root.add_child(Widgets.button("任務目標（收合／展開）", func() -> void: mission.visible = not mission.visible))
	root.add_child(mission)
	status = Widgets.label("")
	root.add_child(status)
	body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	board_column = VBoxContainer.new()
	board_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(board_column)
	grid = Grid.new()
	if display_settings.zoom > 0: grid.tile_size = display_settings.zoom
	grid.name = "BattleGrid"
	board_column.add_child(grid)
	effects = Effects.new()
	effects.grid = grid
	grid.add_child(effects)
	grid.cell_pressed.connect(func(cell: Vector2i) -> void: _action({"type": "clickCell", "x": cell.x, "y": cell.y}))
	grid.cell_hovered.connect(func(cell: Vector2i) -> void: _action({"type": "hoverCell", "x": cell.x, "y": cell.y}))
	grid.viewport_changed.connect(_viewport_changed)
	quick_column = VBoxContainer.new()
	board_column.add_child(quick_column)
	detail_scroll = ScrollContainer.new()
	detail_scroll.custom_minimum_size.x = 330
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(detail_scroll)
	detail_column = VBoxContainer.new()
	detail_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(detail_column)
	command_column = VBoxContainer.new()
	detail_column.add_child(command_column)
	shortcuts = Shortcuts.new()
	shortcuts.snapshot_provider = func() -> Dictionary: return controller.snapshot()
	shortcuts.activated.connect(_action)
	detail_column.add_child(Widgets.button("快捷操作（收合／展開）", func() -> void: shortcuts.visible = not shortcuts.visible))
	shortcuts.visible = false
	detail_column.add_child(shortcuts)
	confirm_label = Widgets.label("")
	detail_column.add_child(confirm_label)
	confirm_row = HBoxContainer.new()
	confirm_row.add_child(Widgets.button("確定", _confirm))
	confirm_row.add_child(Widgets.button("取消", _action.bind({"type": "cancel"})))
	detail_column.add_child(confirm_row)
	part_column = VBoxContainer.new()
	detail_column.add_child(part_column)
	unit_details = Widgets.label("")
	detail_column.add_child(unit_details)
	inspect = Widgets.label("", 14)
	detail_column.add_child(inspect)
	outcome = Widgets.label("")
	detail_column.add_child(outcome)
	detail_column.add_child(Widgets.button("返回營運", func() -> void: route_requested.emit({"page": "ops"})))
	help = Widgets.label(Keys.help_text(), 14)
	detail_column.add_child(help)
	var log_title := Widgets.button("戰鬥記錄（收合／展開）", func() -> void: log_scroll.visible = not log_scroll.visible)
	root.add_child(log_title)
	log_scroll = ScrollContainer.new()
	log_scroll.custom_minimum_size.y = 110
	root.add_child(log_scroll)
	log_list = VBoxContainer.new()
	log_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_scroll.add_child(log_list)
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(func() -> void: _action({"type": "step"}))
	add_child(_timer)
	ai_flow = AsyncFlow.new(self)
	visibility_changed.connect(_visibility)
	resized.connect(_responsive)
	_responsive()
	refresh()
func _restart() -> void:
	if context.has("session") or _scenario_ids.is_empty(): return
	if scenario_loader.is_valid() and scenario_loader.call(_scenario_ids[scenario_choice.selected]): return
	dispose()
	effects.reset()
	context["scenario"] = _scenario_ids[scenario_choice.selected]
	context["spectate"] = spectate.button_pressed
	_finished = false
	configure(context)
	refresh()
func _scenario_changed(_index: int) -> void:
	if context.has("session"): return
	spectate.button_pressed = false
	_restart()
func _confirm() -> void:
	var pending: Variant = last_snapshot.get("confirm")
	_action({"type": "endTurn" if pending != null and pending.action == "endTurn" else "confirm"})
func _action(action: Dictionary) -> void:
	if controller == null: return
	if action.type == "zoom":
		controller.confirmation = null
		if action.dir == 0: grid.fit_map()
		else: grid.zoom_step(action.dir, Vector2i(controller.cursor.x, controller.cursor.y))
		display_settings.save(animation.selected, 0 if action.dir == 0 else grid.tile_size)
		refresh()
		return
	if action.type == "cycleAnim":
		controller.confirmation = null
		animation.select((animation.selected + 1) % 3)
		display_settings.save(animation.selected, display_settings.zoom); refresh()
		return
	if action.type == "navigate":
		if action_sink.is_valid(): action_sink.call(action); return
		route_requested.emit({"page": action.page})
		return
	if action_sink.is_valid(): action_sink.call(action); return
	if ai_flow != null and ai_flow.intercept(action): return
	if not last_snapshot.is_empty(): shortcuts.record(action)
	var previous: Dictionary = controller.mode.duplicate(true)
	last_snapshot = controller.dispatch(action)
	refresh()
	load("res://game/ui/battle/focus_flow.gd").transition(self, previous)
func refresh() -> void:
	Refresh.run(self)
func _process(_delta: float) -> void:
	if ai_flow != null: ai_flow.poll()
func _sync_buttons(parent: VBoxContainer, cache: Dictionary, options: Array) -> void:
	var active: Dictionary = {}
	for option: Dictionary in options:
		active[option.id] = true
		var button: Button = cache.get(option.id)
		if button == null:
			button = Widgets.button("", _button_pressed.bind(cache, option.id))
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			parent.add_child(button)
			cache[option.id] = button
		button.set_meta("action", option.action)
		button.toggle_mode = true
		button.set_pressed_no_signal(option.get("active", false))
		button.text = option.label + ("  [%s]" % option.key if not option.key.is_empty() else "") + ("\n" + option.reason if not option.reason.is_empty() else "")
		button.tooltip_text = option.tooltip
		button.disabled = not option.enabled
		button.visible = true
	for id: String in cache: cache[id].visible = active.has(id)
func _button_pressed(cache: Dictionary, id: String) -> void:
	_action(cache[id].get_meta("action"))
func _viewport_changed(rect: Rect2i) -> void:
	if controller == null or _updating or rect.size.x < 1 or rect.size.y < 1: return
	if action_sink.is_valid():
		if rect.size != _presentation_rect.size: action_sink.call({"type": "resize", "w": rect.size.x, "h": rect.size.y})
		if rect.position != _presentation_rect.position: action_sink.call({"type": "setViewport", "x": rect.position.x, "y": rect.position.y})
		_presentation_rect = rect
		return
	controller.map_view.set_viewport(rect)
	refresh()
func handle_key(event: InputEventKey) -> bool:
	if not is_visible_in_tree(): return false
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit: return false
	if focus_owner is BaseButton and event.keycode in [KEY_ENTER, KEY_SPACE]: return false
	var action: Dictionary = Keys.resolve(event, controller.keymap if controller != null else {})
	if action.is_empty(): return false
	_action(action)
	return true
func _toggle_details() -> void:
	_show_details = not _show_details
	_responsive()
func _responsive() -> void:
	if detail_scroll == null: return
	detail_toggle.visible = size.x < 1100
	detail_scroll.visible = size.x >= 1100 or _show_details
	detail_scroll.custom_minimum_size.x = 330 if size.x >= 1100 else mini(330, int(size.x * 0.48))
	board_column.visible = size.x >= 650 or not _show_details
	if size.x < 650: detail_scroll.custom_minimum_size.x = 0
func _visibility() -> void:
	if not is_visible_in_tree():
		if ai_flow != null: ai_flow.suspend()
		_timer.stop()
		grid.cancel_drag()
		effects.clear()
	else: refresh()
func dispose() -> void:
	if ai_flow != null: ai_flow.close()
	if controller != null: controller.close()
	if _timer != null: _timer.stop()
func _exit_tree() -> void:
	dispose()
