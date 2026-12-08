extends Control

signal route_requested(route: Dictionary)
signal view_changed(view: Dictionary)
var history_back: Callable
const Index = preload("res://game/ui/wiki/index.gd")
const W = preload("res://game/ui/shared/widgets.gd")
const ThemeFactory = preload("res://game/ui/shared/theme.gd")
const Q = preload("res://game/ui/wiki/query.gd")
const Views = preload("res://game/ui/wiki/views.gd")
const Keys = preload("res://game/ui/wiki/keys.gd")
var keymap: Dictionary = {}
var index: RefCounted = Index.new()
var view: Dictionary = {"v": "home"}
var history: Array = []
var search: LineEdit
var sidebar: ScrollContainer
var content_scroll: ScrollContainer
var content: VBoxContainer
var body_row: HBoxContainer
var status: Label
var help: Label
var debounce: Timer
var configured := false
var rendered := ""
var sidebar_open := false
var context: Dictionary = {}

func configure(value: Dictionary) -> void:
	context = value
	var key_data: Dictionary = preload("res://game/platform/content_files.gd").read_json("res://assets/ui/wiki-keymap.json")
	keymap = key_data.get("value", {})
	if value.has("wiki_files"):
		index.build(value.wiki_files)
	else:
		index.load_official()
	configured = true
	if value.get("view") is Dictionary:
		view = value.view.duplicate(true)

func _ready() -> void:
	if not configured:
		configure({})
	theme = ThemeFactory.create_theme()
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	var top := HFlowContainer.new()
	column.add_child(top)
	top.add_child(W.label("地月檔案館", 28))
	top.add_child(W.button("返回戰場", func() -> void: route_requested.emit({"page": "battle"}), "F1"))
	var tools := HFlowContainer.new()
	column.add_child(tools)
	for action: Array in [["分類", "sidebar"], ["首頁", "home"], ["年表", "timeline"], ["勢力關係", "relations"], ["返回", "back"], ["快捷鍵", "help"]]:
		var destination: String = action[1]
		tools.add_child(W.button(action[0], func() -> void: perform(destination)))
	search = LineEdit.new()
	search.name = "Search"
	search.placeholder_text = "搜尋名稱、別名、標籤與全文　/"
	column.add_child(search)
	debounce = Timer.new()
	debounce.one_shot = true
	debounce.wait_time = 0.12
	add_child(debounce)
	search.text_changed.connect(func(_text: String) -> void: debounce.start())
	debounce.timeout.connect(func() -> void: navigate({"v": "search", "q": search.text}, true))
	help = W.label(Keys.hints(keymap) + "　Alt+← 返回", 14)
	help.visible = false
	column.add_child(help)
	status = W.label("", 14)
	column.add_child(status)
	body_row = HBoxContainer.new()
	body_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body_row)
	sidebar = ScrollContainer.new()
	sidebar.name = "Categories"
	sidebar.custom_minimum_size.x = 210
	sidebar.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_row.add_child(sidebar)
	var categories := VBoxContainer.new()
	categories.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sidebar.add_child(categories)
	var groups: Array = ["世界觀", "戰鬥內容", "營運資料", "其他資料"]
	for group: String in groups:
		if not index.categories.values().any(func(category: Dictionary) -> bool: return category.group == group):
			continue
		categories.add_child(W.label(group, 22))
		for category: Dictionary in index.categories.values():
			if category.group != group:
				continue
			var key: String = category.key
			var button := W.button("%s　%d" % [category.label, category.count], func() -> void: navigate({"v": "cat", "query": {"category": key}}))
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			categories.add_child(button)
	content_scroll = ScrollContainer.new()
	content_scroll.name = "ReadingScroll"
	content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_row.add_child(content_scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_scroll.add_child(center)
	content = VBoxContainer.new()
	content.name = "Reading"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(content)
	resized.connect(layout)
	layout()
	refresh()

func layout() -> void:
	if sidebar == null:
		return
	sidebar.visible = size.x >= 1100 or sidebar_open
	sidebar.custom_minimum_size.x = 210 if size.x >= 600 else 140
	var available: float = size.x - (sidebar.custom_minimum_size.x + 55 if sidebar.visible else 35)
	content.custom_minimum_size.x = maxf(120, minf(820, available))
	content.custom_minimum_size.y = 0

func refresh() -> void:
	if content == null:
		return
	status.text = "%d 筆條目 · %d 筆年表%s" % [index.entries.size(), index.timeline.size(), " · 載入問題 %d" % index.issues.size() if not index.issues.is_empty() else ""]
	var token: String = JSON.stringify(view)
	if token == rendered:
		return
	rendered = token
	W.clear(content)
	Views.render(self)
	layout()

func navigate(next: Dictionary, replace: bool = false) -> void:
	if next.get("page") == "external":
		route_requested.emit(next)
		return
	if next.has("page") and not next.has("view"):
		return
	if debounce != null:
		debounce.stop()
	if next.has("page"):
		next = next.get("view", {"v": "home"})
	if next == view:
		return
	if not replace:
		history.append(view.duplicate(true))
	view = next.duplicate(true)
	if view.v == "search" and search.text != view.get("q", ""):
		search.text = view.get("q", "")
	if size.x < 1100:
		sidebar_open = false
	refresh()
	content_scroll.scroll_vertical = 0
	view_changed.emit(view.duplicate(true))

func show_route(route: Dictionary) -> void:
	var next: Dictionary = route.get("view", {"v": "home"})
	navigate(next)

func perform(action: String) -> void:
	match action:
		"help":
			help.visible = not help.visible
		"sidebar":
			sidebar_open = not sidebar_open
			layout()
		"back":
			debounce.stop()
			if history_back.is_valid():
				history_back.call()
				return
			if not history.is_empty():
				view = history.pop_back()
				refresh()
				view_changed.emit(view.duplicate(true))
		"home", "timeline", "relations":
			navigate({"v": action})

func handle_key(event: InputEventKey) -> bool:
	if not is_visible_in_tree() or not event.pressed or event.echo:
		return false
	var action: String = Keys.resolve(event, keymap)
	if action == "nav:battle":
		route_requested.emit({"page": "battle"})
		return true
	if search.has_focus():
		if action == "wiki:blur":
			search.release_focus()
			return true
		return false
	if event.alt_pressed and event.keycode == KEY_LEFT:
		perform("back")
		return true
	match action:
		"wiki:search":
			search.grab_focus()
		"wiki:home", "wiki:timeline", "wiki:relations", "wiki:sidebar":
			perform(action.trim_prefix("wiki:"))
		"wiki:help":
			help.visible = not help.visible
		_:
			return false
	return true
