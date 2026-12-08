extends SceneTree
const Index = preload("res://game/ui/wiki/index.gd")
const Q = preload("res://game/ui/wiki/query.gd")
const Visibility = preload("res://game/ui/wiki/visibility.gd")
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

func file(data: Variant, pack: String = "lore", path: String = "fixtures/item.json") -> Dictionary:
	return {"pack": pack, "path": path, "data": data}

func key(code: Key, shift: bool = false, alt: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.shift_pressed = shift
	event.alt_pressed = alt
	return event

func buttons(node: Node) -> Array:
	var result: Array = []
	for child: Node in node.get_children():
		if child is Button:
			result.append(child)
		result.append_array(buttons(child))
	return result

func text_dump(node: Node) -> String:
	var text := ""
	if node is RichTextLabel:
		text += node.get_parsed_text() + "\n"
	if node is Label or node is Button:
		text += node.text + "\n"
	for child: Node in node.get_children():
		text += text_dump(child)
	return text

func run() -> void:
	var index := Index.new()
	index.build([])
	check(index.entries.is_empty() and index.issues.is_empty(), "index-empty")
	index.build([file(null), file([]), file({"id": 7}), file({"id": "frame/a"}), file({"id": "frame/a", "name": "後筆"})])
	check(index.issues.size() == 4 and index.entries.size() == 1, "invalid-and-duplicate")
	var fixtures: Array = [
		file({"id":"faction/hidden", "name":"秘密陣營", "visibility":"hidden", "body":"絕密內容"}),
		file({"id":"faction/a", "name":"Alpha", "aka":["Alias"], "nameEn":"English", "etymology":"語源", "summary":"概要", "body":"## 正文\n[[faction/b|盟友]] [[faction/hidden]] [秘密文字](faction/hidden) <script>安全文字</script>", "hidden":"秘密欄", "fieldVisibility":{"hidden":"hidden"}, "relations":[{"faction":"faction/b", "stance":"allied", "note":"護航"}, {"faction":"faction/hidden", "stance":"敵對"}], "secrets":[{"visibility":"hidden", "text":"秘密記錄"}, {"visibility":"rumor", "text":"傳聞記錄"}]}),
		file({"id":"faction/b", "name":"Beta", "visibility":"rumor"}),
		file({"id":"event/possible", "name":"可能事件", "occurs":"possible", "date":"2110"}),
		file({"id":"event/sure", "name":"確定事件", "date":"2108", "period":"era/new"}),
		file({"id":"era/new", "name":"新時代", "from":"2100"}),
		file({"entries":[{"date":"2107", "title":"公開紀事", "event":"event/sure", "era":"era/new", "factions":["faction/a"], "tags":["歷史"]}, {"date":"2110", "event":"event/possible"}, {"date":"2101", "visibility":"hidden", "title":"秘密年表"}]}, "lore", "timeline.json"),
		file({"id":"frame/a", "name":"Orion", "grade":"S", "tags":["rare"], "bodyPlan":"bodyplan/a", "innateAbilities":["ability/missing"]}, "base"),
		file({"id":"frame/b", "name":"Orion crew", "grade":"D", "cls":"mechanical"}, "base"),
		file({"id":"bodyplan/a", "name":"構型", "parts":[{"name":"核心", "layers":[{"type":"armor", "hp":20}]}]}, "base"),
		file({"id":"species/a", "name":"裂爪", "family":"beast", "gradeRange":["D", "B"]}, "base"),
		file({"id":"monster/a", "species":"species/a", "grade":"B"}, "base"),
		file({"setting":true}, "base", "rules/combat.json")]
	var original: String = JSON.stringify(fixtures)
	index.build(fixtures)
	var dump: String = JSON.stringify(index.entries) + JSON.stringify(index.timeline) + JSON.stringify(index.backlinks)
	for secret: String in ["秘密陣營", "絕密內容", "秘密欄", "秘密記錄", "秘密年表", "faction/hidden"]:
		check(not dump.contains(secret) and Q.search(index, secret).is_empty(), "visibility-negative-" + secret)
	check(original.contains("秘密欄") and JSON.stringify(fixtures) == original, "visibility-counterexample-no-mutation")
	check(dump.contains("傳聞記錄") and Q.badge(index.entries["lore:faction/b"]).contains("傳聞"), "rumor-positive")
	check(index.timeline.size() == 1 and index.timeline[0].title == "公開紀事", "timeline-hidden-possible-dedup")
	check(Q.timeline_rows(index, {"tag":"歷史", "faction":"lore:faction/a"}).size() == 1, "timeline-filter-positive")
	check(Q.timeline_rows(index, {"tag":"不存在"}).is_empty(), "timeline-filter-negative")
	check(index.entries["base:monster/a"].name == "裂爪 B", "derived-name")
	check(index.entries["base:monster/a"].facets.family == ["beast"], "inherited-family")
	check(index.entries["base:file/rules/combat"].category == "base:rules", "file-key-kind")
	check(index.resolve("faction/a", "lore") == "lore:faction/a" and index.resolve("frame/a", "lore") == "base:frame/a", "resolve-packs")
	check(index.resolve("words", "lore").is_empty() and index.resolve("ability/missing", "base").is_empty(), "unresolved")
	check(index.backlinks["lore:faction/b"].size() >= 1 and index.entries["base:frame/a"].refs.size() == 2, "refs-and-backlinks")
	check(Q.relations(index).size() == 1 and Q.relations(index)[0].note == "護航", "relations-note-hidden-dedup")
	check(Q.search(index, "orion")[0].score == 800 and Q.search(index, "ORION").size() == 2, "search-order-case")
	for term: String in ["Alias", "English", "語源", "概要", "正文", "frame/a", "rare"]:
		check(not Q.search(index, term).is_empty(), "search-field-" + term)
	check(Q.search(index, " ").is_empty() and Q.search(index, "orion", 1).size() == 1, "search-empty-limit")
	check(Q.list_entries(index, "base:frame", "grade")[0].key == "base:frame/b", "grade-sort")
	check(Q.list_entries(index, "base:frame", "grade", true)[0].key == "base:frame/a", "grade-desc")
	check(Q.list_entries(index, "base:frame", "name", false, {"grade":"D", "cls":"mechanical"}).size() == 1, "facets-and")
	var dates: Array = ["-8900", "-120", "2037", "2108-03", "約 2110", "不明"]
	for i: int in range(1, dates.size()):
		check(Q.date_key(dates[i - 1]) < Q.date_key(dates[i]), "date-order-" + str(i))
	var scene: PackedScene = load("res://scenes/wiki/page.tscn")
	var page: Control = scene.instantiate()
	page.configure({"wiki_files": fixtures})
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	page.size = Vector2(1280, 800)
	await process_frame
	await process_frame
	check(page.sidebar.visible and page.content.size.x <= 821, "layout-1280-reading-width")
	page.size = Vector2(960, 800)
	await process_frame
	check(not page.sidebar.visible, "layout-960-sidebar")
	page.size = Vector2(360, 800)
	await process_frame
	check(page.content.custom_minimum_size.x <= 360, "layout-narrow")
	page.perform("sidebar")
	check(page.sidebar.visible, "sidebar-drawer-toggle")
	page.search.grab_focus()
	page.search.text = "Orion"
	page.search.caret_column = 2
	var search_id: int = page.search.get_instance_id()
	page.refresh()
	check(page.search.get_instance_id() == search_id and page.search.has_focus() and page.search.caret_column == 2, "refresh-focus-caret-identity")
	check(not page.handle_key(key(KEY_T)), "typing-no-navigation")
	check(page.handle_key(key(KEY_ESCAPE)) and not page.search.has_focus(), "escape-blur")
	page.search.text_changed.emit("Orion")
	await create_timer(0.16).timeout
	check(page.view.v == "search" and page.view.q == "Orion", "debounce-search")
	for button: Button in buttons(page.content):
		if button.get_meta("entry_key", "") == "base:frame/a":
			button.pressed.emit()
			break
	check(page.view.v == "entry" and page.view.key == "base:frame/a", "e2e-search-button-detail")
	await process_frame
	check(text_dump(page.content).contains("耐久") and text_dump(page.content).contains("20"), "detail-bodyplan-expansion")
	for button: Button in buttons(page.content):
		if button.get_meta("entry_key", "") == "base:bodyplan/a":
			button.pressed.emit()
			break
	check(page.view.key == "base:bodyplan/a", "e2e-crosslink-button")
	page.handle_key(key(KEY_LEFT, false, true))
	check(page.view.key == "base:frame/a", "e2e-history-back")
	await process_frame
	page.content_scroll.scroll_vertical = 40
	await process_frame
	var scroll: int = page.content_scroll.scroll_vertical
	check(scroll > 0, "refresh-scroll-positive-control" )
	var content_id: int = page.content.get_child(0).get_instance_id()
	page.refresh()
	await process_frame
	check(page.content_scroll.scroll_vertical == scroll and page.content.get_child(0).get_instance_id() == content_id, "refresh-scroll-content-identity")
	page.navigate({"v":"entry", "key":"lore:faction/a"})
	await process_frame
	check(text_dump(page.content).contains("傳聞") and text_dump(page.content).contains("<script>安全文字</script>"), "detail-rumor-html-literal")
	check(not text_dump(page.content).contains("秘密記錄"), "detail-hidden-negative")
	check(page.handle_key(key(KEY_T)) and page.view.v == "timeline", "keyboard-timeline")
	check(page.handle_key(key(KEY_R)) and page.view.v == "relations", "keyboard-relations")
	var routes: Array = []
	page.route_requested.connect(func(route: Dictionary) -> void: routes.append(route))
	page.handle_key(key(KEY_F1))
	check(routes == [{"page":"battle"}], "e2e-F1-route")
	page.hide()
	check(not page.handle_key(key(KEY_G)), "hidden-page-no-key")
	page.queue_free()
	await process_frame
	preload("res://tests/godot/ui/wiki/details_suite.gd").run(check)
	var official := Index.new()
	official.load_official()
	check(official.entries.size() > 1000 and official.issues.is_empty(), "official-all-packs")
	var base_count := 0
	var card_count := 0
	for entry: Dictionary in official.entries.values():
		if entry.pack == "base":
			base_count += 1
		check(official.categories.has(entry.category), "official-category-" + entry.key)
		for ref: Dictionary in entry.refs:
			check(ref.target.is_empty() or official.entries.has(ref.target), "official-ref-" + entry.key)
		var card := VBoxContainer.new()
		preload("res://game/ui/wiki/cards.gd").render(card, official, entry, func(_view: Dictionary) -> void: pass)
		check(card.get_child_count() > 0, "official-card-" + entry.key)
		card.free()
		card_count += 1
	print("OFFICIAL wiki entries ", official.entries.size(), " base ", base_count, " cards ", card_count, " issues ", official.issues.size())
	var secrets: Array = []
	var source_pack := preload("res://game/platform/content_files.gd").read_pack_dir("res://content/lore")
	for data: Variant in source_pack.files.values():
		collect_secrets(data, secrets)
	var public_dump: String = JSON.stringify(official.entries) + JSON.stringify(official.timeline) + JSON.stringify(official.backlinks)
	check(secrets.size() >= 5, "official-hidden-counterexample-count")
	for secret: String in secrets:
		check(not public_dump.contains(secret) and Q.search(official, secret.substr(0, 12)).is_empty(), "official-hidden-" + secret.substr(0, 10))
	print("RESULT wiki ", passed, " passed ", failed, " failed")
	quit(1 if failed > 0 else 0)

func collect_secrets(data: Variant, output: Array) -> void:
	if data is Array:
		for value: Variant in data:
			collect_secrets(value, output)
	elif data is Dictionary:
		if data.get("visibility") == "hidden":
			for field: String in ["text", "summary", "title"]:
				if data.get(field) is String and data[field].length() >= 8:
					output.append(data[field])
		for value: Variant in data.values():
			collect_secrets(value, output)



