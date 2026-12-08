extends Control

const Palette = preload("res://game/ui/shared/theme.gd")
const Widgets = preload("res://game/ui/shared/widgets.gd")
const Bootstrap = preload("res://game/ui/bootstrap.gd")
const Reaper = preload("res://game/ui/shared/job_reaper.gd")
const ReleaseSmoke = preload("res://game/ui/release_smoke.gd")
const Routes = preload("res://game/ui/routes.gd")
const WebNavigation = preload("res://game/ui/web_navigation.gd")
const PAGE_PATHS := {"battle": "res://scenes/battle/page.tscn", "ops": "res://scenes/ops/page.tscn", "wiki": "res://scenes/wiki/page.tscn"}

var context: Dictionary = {"seed": 1, "spectate": false}
var current_page: String = "battle"
var pages: Dictionary = {}
var history: Array[Dictionary] = []
var external_opener: Callable
var web_location_reader: Callable
var _host: MarginContainer
var _nav: Dictionary = {}
var _status: Label
var _root: VBoxContainer
var _bootstrap := Bootstrap.new()
var _closing: bool = false
var _web: Variant
var _navigating: bool = false

func _ready() -> void:
	get_tree().auto_accept_quit = false
	var initial_route: Dictionary = {"page": current_page}
	var web_location: Dictionary = web_location_reader.call() if web_location_reader.is_valid() else WebNavigation.location()
	if not web_location.is_empty():
		context.merge(Routes.initial_context(web_location.search), true)
		initial_route = Routes.parse_hash(web_location.hash)
		_web = WebNavigation.new()
		_web.start(web_location.hash, web_location_reader)
		_web.route_changed.connect(func(route: Dictionary) -> void: navigate(route, false))
		add_child(_web)
	var release_mode: bool = ReleaseSmoke.enabled()
	if release_mode:
		ReleaseSmoke.stage("enabled")
		context.merge({"scenario": "scenario/quarry-duel", "spectate": true, "seed": 1}, true)
		initial_route = {"page": "battle"}
	theme = Palette.create_theme()
	var backdrop := ColorRect.new()
	backdrop.color = Palette.BACKGROUND
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	_root = VBoxContainer.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_theme_constant_override("separation", 0)
	add_child(_root)
	var header := HBoxContainer.new()
	header.add_child(Widgets.label("2108  /  地月戰區", 28))
	_status = Widgets.label("戰術指揮系統", 14)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_status)
	_root.add_child(Widgets.panel(header))
	var navigation := HBoxContainer.new()
	for entry: Array in [["battle", "戰術戰場"], ["ops", "艦隊營運"], ["wiki", "戰區百科"]]:
		var page: String = entry[0]
		var button: Button = Widgets.button(entry[1], navigate.bind({"page": page}))
		button.name = "Nav" + page.capitalize()
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		navigation.add_child(button)
		_nav[page] = button
	_root.add_child(navigation)
	_host = MarginContainer.new()
	_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for edge: String in ["left", "right", "top", "bottom"]:
		_host.add_theme_constant_override("margin_" + edge, 16)
	_root.add_child(_host)
	resized.connect(_layout)
	_layout()
	if release_mode: ReleaseSmoke.stage("before-navigate")
	navigate(initial_route, false)
	if release_mode:
		ReleaseSmoke.stage("after-navigate")
		var diagnostic := ReleaseSmoke.new()
		add_child(diagnostic)
		diagnostic.start(self)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_close()

func request_close(exit_code: int = 0) -> void:
	if _closing: return
	_closing = true
	for page: Control in pages.values():
		if page.has_method("dispose"): page.dispose()
		page.process_mode = Node.PROCESS_MODE_DISABLED
		page.hide()
	_status.text = "正在關閉背景工作…"
	Reaper.ensure(get_tree()).request_shutdown(get_tree().quit.bind(exit_code))

func _layout() -> void:
	if _host == null:
		return
	var margin: int = 16 if size.x >= 960 else 8
	for edge: String in ["left", "right", "top", "bottom"]:
		_host.add_theme_constant_override("margin_" + edge, margin)
	_status.visible = size.x >= 700

func navigate(route: Dictionary, record: bool = true) -> void:
	if _closing: return
	var page: String = str(route.get("page", "battle"))
	if page == "external":
		open_external(str(route.get("url", "")))
		return
	if not PAGE_PATHS.has(page):
		page = "battle"
	if page == "wiki" and not route.has("view"):
		route = {"page": "wiki", "view": {"v": "home"}}
	if record and page != current_page:
		history.append({"page": current_page})
	current_page = page
	if not pages.has(page):
		_mount(page)
	for key: String in pages:
		var active: bool = key == page
		var node: Control = pages[key]
		node.visible = active
		node.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	for key: String in _nav:
		_nav[key].modulate = Palette.CYAN if key == page else Color.WHITE
	var target: Control = pages.get(page)
	if target != null:
		_navigating = true
		if target.has_method("navigate"):
			if page == "wiki": target.call("navigate", route, not record)
			else: target.call("navigate", route)
		if target.has_method("refresh"):
			target.call("refresh")
		_navigating = false
	if record and _web != null: _web.publish(route)
	_status.text = "地月戰區  /  " + {"battle": "戰術鏈路", "ops": "艦隊鏈路", "wiki": "情報檔案"}[page]

func _mount(page: String) -> void:
	var path: String = PAGE_PATHS[page]
	var node: Control
	var prepared: Dictionary = _bootstrap.prepare(page, context)
	var message: String = str(prepared.get("error", "找不到頁面場景：" + path))
	if prepared.ok and ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed != null:
			node = packed.instantiate() as Control
	if node == null:
		var retry := VBoxContainer.new()
		retry.add_child(Widgets.label("頁面載入失敗：" + message, 24))
		retry.add_child(Widgets.button("重新載入", _retry.bind(page)))
		node = retry
	else:
		if node.has_method("configure"):
			node.call("configure", prepared.value)
		if node.has_signal("route_requested"):
			node.connect("route_requested", navigate)
		if page == "wiki" and node.has_signal("view_changed"):
			node.connect("view_changed", _wiki_view_changed)
			if _web != null: node.set("history_back", Callable(_web, "back"))
		if page == "battle" and _web != null: node.set("scenario_loader", Callable(_web, "change_scenario"))
	node.name = page.capitalize() + "Page"
	pages[page] = node
	_host.add_child(node)

func _retry(page: String) -> void:
	var node: Control = pages[page]
	_host.remove_child(node)
	node.queue_free()
	pages.erase(page)
	navigate({"page": page}, false)

func go_back() -> void:
	if _web != null:
		_web.back()
		return
	if not history.is_empty():
		navigate(history.pop_back(), false)

func _wiki_view_changed(view: Dictionary) -> void:
	if not _navigating and _web != null:
		_web.publish({"page": "wiki", "view": view})

func open_external(url: String) -> bool:
	if not (url.begins_with("https://") or url.begins_with("http://")) or "\n" in url or "\r" in url:
		return false
	if external_opener.is_valid():
		return bool(external_opener.call(url))
	# 僅由使用者點擊百科外連進入；headless注入recording Callable，禁止開GUI。
	return OS.shell_open(url) == OK

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and route_key(event as InputEventKey):
		get_viewport().set_input_as_handled()

func route_key(event: InputEventKey) -> bool:
	if _closing: return false
	if not event.pressed or event.echo:
		return false
	var focused: Control = get_viewport().gui_get_focus_owner()
	var editing: bool = focused is LineEdit or focused is TextEdit
	if event.keycode == KEY_F1:
		navigate({"page": "battle" if current_page == "wiki" else "wiki"})
		return true
	if editing and event.keycode != KEY_ESCAPE:
		return false
	if event.keycode == KEY_W and event.shift_pressed:
		navigate({"page": "wiki"})
		return true
	var node: Control = pages.get(current_page)
	return bool(node.call("handle_key", event)) if node != null and node.has_method("handle_key") else false
