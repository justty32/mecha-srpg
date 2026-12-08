extends Control
signal route_requested(route: Dictionary)
const Controller = preload("res://game/ui/ops/controller.gd")
const W = preload("res://game/ui/shared/widgets.gd")
const Grid = preload("res://game/ui/ops/world_grid.gd")
const Rows = preload("res://game/ui/ops/rows.gd")
const Overlays = preload("res://game/ui/ops/overlays.gd")
const World = preload("res://game/ui/ops/world.gd")
const Parts = preload("res://game/ui/ops/page_parts.gd")
const Shortcuts = preload("res://game/ui/ops/shortcuts.gd")
const Store = preload("res://game/ui/ops/campaign_store.gd")
const Resources = preload("res://game/ui/ops/resources.gd")
var controller: RefCounted
var _context: Dictionary = {}
var _body: VBoxContainer
var _outer: ScrollContainer
var _shortcuts: Shortcuts
var _title: Label
var _resources: Resources
var _message: Label
var _tabs: HFlowContainer
var _time: HFlowContainer
var _workspace: HBoxContainer
var _list: Rows
var _scroll: ScrollContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _grid: Grid
var _world_tools: HFlowContainer
var _overlay: Overlays
var _log: RichTextLabel
var _filter: OptionButton
var _save_text: TextEdit
var _save_panel: VBoxContainer
var _battle_host: VBoxContainer
var _battle_page: Control
var _return_button: Button
var _active_tab: String = ""
var _scrolls: Dictionary = {}
var _snapshot: Dictionary = {}
var _refreshing: bool = false
var _disposed: bool = false
var _show_detail: bool = false
var _layers_open: bool = false
var _store: RefCounted

func configure(context: Dictionary) -> void:
	_context = context
	if context.get("controller") != null: controller = context.controller
	else:
		var result: Dictionary = Controller.create(context)
		if result.ok: controller = result.value
		else: _context["error"] = str(result.error)

func _ready() -> void:
	_store = Store.new(_context.get("save_path","user://campaign-save.json"))
	_outer = ScrollContainer.new(); _outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); _outer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; add_child(_outer)
	_body = VBoxContainer.new(); _body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _body.add_theme_constant_override("separation",12); _outer.add_child(_body)
	_title = W.label("艦隊營運",28); _body.add_child(_title)
	_resources = Resources.new(); _body.add_child(_resources)
	_tabs = HFlowContainer.new(); _body.add_child(_tabs)
	for i: int in Controller.Vm.TABS.size():
		var tab: String = Controller.Vm.TABS[i]
		var b := W.button(Controller.Vm.TITLES[i],func() -> void: send({"type":"tab","tab":tab}))
		b.name = "Tab_"+tab; _tabs.add_child(b)
	var time := HFlowContainer.new(); _time = time; _body.add_child(time)
	time.add_child(W.button("推進一天",func() -> void: send({"type":"advance","until":"day"})))
	time.add_child(W.button("到下個事件",func() -> void: send({"type":"advance","until":"event"})))
	time.add_child(W.button("出戰編成",func() -> void: send({"type":"sortieOpen"})))
	time.add_child(W.button("存檔／匯入匯出",_open_save))
	time.add_child(W.button("操作說明",func() -> void: send({"type":"toggleHelp"})))
	time.add_child(W.button("切換詳情",func() -> void: _show_detail = not _show_detail; _layout()))
	_shortcuts = Shortcuts.new(); _shortcuts.action_requested.connect(send); _body.add_child(_shortcuts)
	_message = W.label(""); _message.modulate = Color("efbd68"); _body.add_child(_message)
	_overlay = Overlays.new(); _overlay.action_requested.connect(send); _body.add_child(W.panel(_overlay))
	_workspace = HBoxContainer.new(); _workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL; _body.add_child(_workspace)
	var main := VBoxContainer.new(); main.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _workspace.add_child(main)
	_world_tools = HFlowContainer.new(); main.add_child(_world_tools)
	_grid = Grid.new(); main.add_child(_grid)
	_grid.cell_pressed.connect(func(cell: Vector2i) -> void: send({"type":"mapSelect","cell":{"x":cell.x,"y":cell.y}}))
	_grid.viewport_changed.connect(func(rect: Rect2i) -> void:
		if controller != null and not _refreshing and _active_tab == "world": send({"type":"mapViewport","rect":rect}))
	_scroll = ScrollContainer.new(); _scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; main.add_child(_scroll)
	_list = Rows.new(); _list.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _list.action_requested.connect(send); _scroll.add_child(_list)
	_detail_scroll = ScrollContainer.new(); _detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; _workspace.add_child(_detail_scroll)
	_detail = VBoxContainer.new(); _detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _detail_scroll.add_child(_detail)
	_filter = OptionButton.new(); _filter.custom_minimum_size.y = 44
	for f: Dictionary in Controller.Text.OPS_LOG_FILTERS: _filter.add_item(f.label); _filter.set_item_metadata(_filter.item_count-1,f.id)
	_filter.item_selected.connect(func(index: int) -> void: send({"type":"logFilter","filter":_filter.get_item_metadata(index)})); _body.add_child(_filter)
	_log = RichTextLabel.new(); _log.custom_minimum_size.y = 104; _body.add_child(_log)
	Parts.build_save(self)
	_battle_host = VBoxContainer.new(); _battle_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); _battle_host.visible = false; add_child(_battle_host)
	resized.connect(_layout); refresh(); _layout()

func _open_save() -> void:
	_save_panel.visible = not _save_panel.visible
	if _save_panel.visible: _export_save()

func _export_save() -> void:
	if controller == null: return
	var result: Dictionary = controller.serialize()
	if result.ok: _save_text.text = result.value; _message.text = "戰役JSON已匯出，可複製保存。"
	else: _message.text = str(result.error)

func send(action: Dictionary) -> void:
	if controller == null: return
	if str(action.get("type","")).begins_with("map") and (not controller._state.pendingChoices.is_empty() or controller._state.get("pendingEncounter") != null or controller.ui.help or not controller.ui.report.is_empty() or not controller.ui.draft.is_empty()): return
	if action.get("type") == "cmd":
		if action.cmd.v == "save": _open_save(); return
		if action.cmd.v == "help": action = {"type":"toggleHelp"}
	if action.get("type") == "mapZoom":
		if action.dir == 0: _grid.fit_map()
		else: _grid.zoom_step(int(action.dir))
		return
	if action.get("type") == "mapMaps":
		if _world_tools.get_child_count() > 0:
			var select: OptionButton = _world_tools.get_child(0); select.grab_focus(); select.show_popup()
		return
	if action.get("type") == "mapLayers":
		_layers_open = not _layers_open
		for child: Node in _world_tools.get_children():
			if child is CheckButton: child.visible = _layers_open
		return
	if action.get("type") == "mapScroll":
		_grid.pan_to(_grid.origin+Vector2i(int(action.dx),int(action.dy))); return
	if str(action.get("type","")).begins_with("map"):
		World.action(controller,action); controller._cache = {}
	else: controller.dispatch(action)
	refresh()
	if action.get("type") in ["mapMove","mapNext","mapCenter"]:
		var cursor: Vector2i = Vector2i(int(controller.ui.map.cursor.x),int(controller.ui.map.cursor.y))
		if not _grid.visible_rect().has_point(cursor) or action.type != "mapMove": _grid.pan_to(cursor-_grid.visible_rect().size/2)
	if not controller.live.is_empty() and _battle_page == null: Parts.open_battle(self)

func refresh() -> void:
	if not is_node_ready(): return
	if controller == null: _message.text = _context.get("error","戰役無法開啟"); return
	_refreshing = true; _snapshot = controller.snapshot()
	if _snapshot.has("error"): _message.text = _snapshot.error; _refreshing = false; return
	var h: Dictionary = _snapshot.header
	_title.text = "艦隊營運  ·  %s  ·  %s" % [h.date,h.location]
	_resources.refresh(h)
	_message.text = str(_snapshot.message)+(" 停泊港已失守：可能遭受襲擊。" if h.unsafe else "")
	var modal: bool = not _snapshot.prompt.is_empty() or not _snapshot.draft.is_empty() or not _snapshot.report.is_empty() or _snapshot.help
	_workspace.visible = not modal
	for tab: Button in _tabs.get_children(): tab.disabled = modal or tab.name == "Tab_"+str(_snapshot.tab)
	for b: Button in _time.get_children(): b.disabled = modal
	(_time.get_child(2) as Button).disabled = modal or not str(_snapshot.sortieButton.disabled).is_empty()
	(_time.get_child(2) as Button).tooltip_text = str(_snapshot.sortieButton.disabled)
	_filter.disabled = modal; _shortcuts.refresh(modal,_snapshot.tab == "world")
	var switching: bool = _active_tab != _snapshot.tab
	if switching and not _active_tab.is_empty(): _scrolls[_active_tab] = _scroll.scroll_vertical
	_active_tab = _snapshot.tab
	_overlay.refresh(_snapshot)
	var is_world: bool = _active_tab == "world"
	_grid.visible = is_world; _world_tools.visible = is_world; _scroll.visible = not is_world
	if is_world: Parts.update_world(self,_snapshot.world)
	else:
		_list.reconcile(_snapshot.rows)
		if switching: _scroll.set_deferred("scroll_vertical",_scrolls.get(_active_tab,0))
	Parts.update_detail(self,_snapshot.world if is_world else _snapshot.detail,is_world)
	var lines: PackedStringArray = []
	for event: Variant in _snapshot.log: lines.append(str(event.get("text",event.get("line",""))) if event is Dictionary else str(event))
	var log_text: String = "\n".join(lines) if not lines.is_empty() else "目前沒有重點通知" if controller.ui.logFilter == "important" else "此分類尚無記錄"
	if _log.text != log_text:
		var scroll: Range = _log.get_v_scroll_bar(); var old_scroll: float = scroll.value
		_log.text = log_text; scroll.set_deferred("value",old_scroll)
	for i: int in _filter.item_count:
		if _filter.get_item_metadata(i) == controller.ui.logFilter: _filter.select(i)
	_refreshing = false; _layout()
	if is_world and controller.ui.map.viewport != _grid.visible_rect():
		call_deferred("send",{"type":"mapViewport","rect":_grid.visible_rect()})

func _layout() -> void:
	if _detail == null: return
	_detail.visible = size.x >= 960 or _show_detail
	_detail_scroll.visible = _detail.visible
	_detail_scroll.custom_minimum_size.x = 300 if size.x >= 1200 else 250 if size.x >= 960 else 0
	_workspace.get_child(0).visible = size.x >= 960 or not _show_detail
	_detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL if size.x < 960 else Control.SIZE_SHRINK_END
	_body.custom_minimum_size.y = size.y
	_log.custom_minimum_size.y = 104 if size.y >= 650 else 58

func handle_key(event: InputEventKey) -> bool:
	if not visible or controller == null: return false
	if _battle_page != null:
		if event.pressed and event.keycode == KEY_ENTER and controller.live.session.outcome() != null: complete_battle(); return true
		return _battle_page.handle_key(event)
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return false
	if focus is OptionButton and event.keycode != KEY_ESCAPE: return false
	var action: Dictionary = controller.key(event)
	if action.is_empty(): return false
	send(action); return true

func complete_battle() -> void:
	if controller.live.is_empty(): return
	controller.dispatch({"type":"battleDone"})
	if not controller.live.is_empty(): return
	if _battle_page != null:
		if _battle_page.has_method("dispose"): _battle_page.dispose()
		_battle_host.remove_child(_battle_page); _battle_page.queue_free(); _battle_page = null
	_battle_host.remove_child(_return_button); _return_button.queue_free(); _battle_host.hide(); _outer.show(); refresh()

func dispose() -> void:
	if _disposed: return
	_disposed = true
	if _battle_page != null and _battle_page.has_method("dispose"): _battle_page.dispose()
	if controller != null: controller.close()

func _exit_tree() -> void:
	dispose()
