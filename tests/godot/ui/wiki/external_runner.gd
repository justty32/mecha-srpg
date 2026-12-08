extends SceneTree
const M = preload("res://game/ui/wiki/markdown.gd")
const I = preload("res://game/ui/wiki/index.gd")
var passed := 0
var failed := 0
func _initialize() -> void:
	call_deferred("run")
func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		print("FAIL ", label)
func run() -> void:
	var index := I.new()
	index.build([])
	var recorded: Array = []
	var container := VBoxContainer.new()
	var label: RichTextLabel = M.rich(container, "[外站](https://example.com/a(b)) [惡](javascript:alert(1))", index, "lore", func(route: Dictionary) -> void: recorded.append(route))
	check(label.text.contains("[url=external:") and not label.text.contains("[url=javascript"), "external-safe-scheme-positive-negative")
	var target := "https://example.com/a(b)"
	label.meta_clicked.emit("external:" + target.uri_encode())
	check(recorded == [{"page":"external", "url":target}], "external-meta-recording-no-os")
	label.meta_clicked.emit("external:" + "javascript:alert(1)".uri_encode())
	label.meta_clicked.emit("external:" + "https://example.com/\nunsafe".uri_encode())
	check(recorded.size() == 1, "external-meta-reject-scheme-control")
	check(M.inline("[字](https://x/[b])", index, "lore").contains("%5Bb%5D"), "external-meta-bracket-encoded")
	container.free()
	var scene: PackedScene = load("res://scenes/wiki/page.tscn")
	var page: Control = scene.instantiate()
	page.configure({"wiki_files":[{"pack":"lore", "path":"character/a.json", "data":{"id":"character/a", "name":"長中文名字".repeat(12), "summary":"長中文摘要".repeat(50), "body":"[外站](https://example.com)"}}]})
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	page.size = Vector2(360, 800)
	page.navigate({"v":"entry", "key":"lore:character/a"})
	page.route_requested.connect(func(route: Dictionary) -> void: recorded.append(route))
	await process_frame
	await process_frame
	var before: Dictionary = page.view.duplicate(true)
	page.navigate({"page":"wiki"})
	check(page.view == before, "shell-reentry-preserves-reading-view")
	page.navigate({"page":"external", "url":"https://example.com"})
	check(recorded.back() == {"page":"external", "url":"https://example.com"} and page.view == before, "external-page-preserves-view-emits-shell-route")
	for button: Button in find_buttons(page):
		if not button.is_visible_in_tree():
			continue
		var rect: Rect2 = button.get_global_rect()
		var viewport: Rect2 = page.get_global_rect()
		check(rect.position.x >= viewport.position.x - 1 and rect.end.x <= viewport.end.x + 1, "360-visible-button-bounds-" + button.text)
	check(page.content.size.x <= 360 and page.search.size.x <= 360, "360-long-chinese-reading-search-bounds")
	page.index.build([
		{"pack":"lore", "path":"era/a.json", "data":{"id":"era/a", "name":"時代", "from":"2100"}},
		{"pack":"lore", "path":"faction/a.json", "data":{"id":"faction/a", "name":"勢力"}},
		{"pack":"lore", "path":"timeline.json", "data":{"entries":[{"date":"2108", "era":"era/a", "title":"沒有事件引用的紀事", "factions":["faction/a"]}]}}])
	page.navigate({"v":"timeline"})
	var era_link := false
	var faction_link := false
	for button: Button in find_buttons(page.content):
		if button.get_meta("entry_key", "") == "lore:era/a":
			era_link = true
		if button.get_meta("entry_key", "") == "lore:faction/a":
			faction_link = true
	check(era_link and faction_link, "timeline-era-faction-crosslinks")
	page.search.text = "pending"
	page.search.text_changed.emit("pending")
	page.navigate({"v":"home"})
	await create_timer(0.16).timeout
	check(page.view.v == "home", "navigation-cancels-pending-search")
	page.perform("help")
	check(page.help.visible, "help-button-action")
	page.queue_free()
	await process_frame
	print("RESULT wiki external ", passed, " passed ", failed, " failed")
	quit(1 if failed else 0)
func find_buttons(node: Node) -> Array:
	var result: Array = []
	for child: Node in node.get_children():
		if child is Button:
			result.append(child)
		result.append_array(find_buttons(child))
	return result


