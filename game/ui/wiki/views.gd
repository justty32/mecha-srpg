extends RefCounted
const W = preload("res://game/ui/shared/widgets.gd")
const Q = preload("res://game/ui/wiki/query.gd")
const Cards = preload("res://game/ui/wiki/cards.gd")

static func render(page: Control) -> void:
	var content: VBoxContainer = page.content
	var index: RefCounted = page.index
	var view: Dictionary = page.view
	var navigate: Callable = page.navigate
	match view.v:
		"entry":
			var entry: Dictionary = index.entries.get(view.get("key", ""), {})
			if entry.is_empty():
				content.add_child(W.label("找不到這筆公開條目", 28))
			else:
				content.add_child(W.button("百科 › " + index.categories[entry.category].label, func() -> void: navigate.call({"v": "cat", "query": {"category": entry.category}})))
				Cards.render(content, index, entry, navigate)
		"search":
			content.add_child(W.label("搜尋結果", 28))
			var hits: Array = Q.search(index, view.get("q", ""))
			content.add_child(W.label("%d 筆符合（最多顯示50筆）" % hits.size(), 14))
			for hit: Dictionary in hits:
				entry_row(content, index, index.entries[hit.key], navigate, hit.snippet)
		"cat":
			category(page)
		"timeline":
			timeline(page)
		"relations":
			content.add_child(W.label("勢力關係", 28))
			content.add_child(W.label("世界觀與遊戲資料分開標示；每列依來源方向閱讀。", 14))
			var filters: Dictionary = view.get("query", {})
			var rels: Array = []
			for row: Dictionary in Q.relations(index):
				if not row.rel in rels:
					rels.append(row.rel)
			add_filter(page, "關係", "rel", rels, filters)
			for row: Dictionary in Q.relations(index):
				if not str(filters.get("rel", "")).is_empty() and row.rel != filters.rel:
					continue
				var box := VBoxContainer.new()
				Cards.link(box, index, row.from, index.entries[row.from].name, navigate)
				box.add_child(W.label("↓ %s · %s\n%s" % [Q.ENUMS.get(row.rel, row.rel), "世界觀" if row.source == "lore" else "遊戲資料", row.note]))
				Cards.link(box, index, row.to, index.entries[row.to].name, navigate)
				content.add_child(W.panel(box))
		_:
			content.add_child(W.label("2108 地月戰爭百科", 28))
			content.add_child(W.label("查閱機體與能力、認識世界勢力，沿交叉引用閱讀地月歷史。傳聞不等於已知事實。"))
			for category: Dictionary in index.categories.values():
				var key: String = category.key
				content.add_child(W.button("%s / %s　%d" % [category.group, category.label, category.count], func() -> void: navigate.call({"v": "cat", "query": {"category": key}})))
			var broken: Array = []
			var broken_count := 0
			for entry: Dictionary in index.entries.values():
				for ref: Dictionary in entry.refs:
					if ref.target.is_empty():
						broken_count += 1
						if broken.size() < 30:
							broken.append({"entry":entry, "ref":ref})
			if broken_count > 0:
				content.add_child(W.label("未建立引用 %d 筆（顯示前30筆）" % broken_count, 22))
				for item: Dictionary in broken:
					Cards.link(content, index, item.entry.key, item.entry.name + " → " + item.ref.raw, navigate)
			if not index.issues.is_empty():
				content.add_child(W.label("內容載入問題", 22))
				for issue: Dictionary in index.issues:
					content.add_child(W.label(str(issue.get("file", "")) + " " + str(issue.get("message", "無法解析")), 14))

static func entry_row(parent: Node, index: RefCounted, entry: Dictionary, navigate: Callable, snippet: String = "") -> void:
	var box := VBoxContainer.new()
	Cards.link(box, index, entry.key, entry.name + Q.badge(entry), navigate)
	if entry.kind == "model":
		box.add_child(W.label(entry.id, 14))
	if not entry.tags.is_empty():
		box.add_child(W.label("標籤　" + "、".join(entry.tags), 14))
	box.add_child(W.label(snippet if not snippet.is_empty() else entry.summary))
	var facets: Array = []
	for field: String in ["grade", "family", "cls", "origin", "mode", "slot", "scope", "symmetry"]:
		for value: String in entry.facets.get(field, []):
			facets.append(Q.field_label(field) + " " + Q.ENUMS.get(value, value))
	if not facets.is_empty():
		box.add_child(W.label(" · ".join(facets), 14))
	parent.add_child(W.panel(box))

static func category(page: Control) -> void:
	var query: Dictionary = page.view.get("query", {})
	var key: String = query.get("category", "")
	var category_data: Dictionary = page.index.categories.get(key, {})
	if category_data.is_empty():
		page.content.add_child(W.label("分類不存在", 28))
		return
	page.content.add_child(W.label(category_data.label, 28))
	var controls := HFlowContainer.new()
	page.content.add_child(controls)
	var sort := OptionButton.new()
	for name: String in ["名稱", "等級", "ID"]:
		sort.add_item(name)
	var sort_values: Array = ["name", "grade", "id"]
	sort.select(maxi(0, sort_values.find(query.get("sort", "name"))))
	sort.item_selected.connect(func(i: int) -> void:
		var next: Dictionary = query.duplicate(true)
		next.sort = sort_values[i]
		page.navigate({"v": "cat", "query": next}))
	controls.add_child(sort)
	controls.add_child(W.button("降冪" if query.get("desc", false) else "升冪", func() -> void:
		var next: Dictionary = query.duplicate(true)
		next.desc = not query.get("desc", false)
		page.navigate({"v": "cat", "query": next})))
	var all: Array = Q.list_entries(page.index, key)
	var facets: Dictionary = {}
	for entry: Dictionary in all:
		for field: String in entry.facets:
			if not facets.has(field):
				facets[field] = []
			for value: String in entry.facets[field]:
				if not value in facets[field]:
					facets[field].append(value)
	for field: String in facets:
		if not facets[field].is_empty():
			add_filter(page, Q.field_label(field), field, facets[field], query.get("filters", {}), true)
	var rows: Array = Q.list_entries(page.index, key, query.get("sort", "name"), query.get("desc", false), query.get("filters", {}))
	page.content.add_child(W.label("%d 筆條目" % rows.size(), 14))
	for entry: Dictionary in rows:
		entry_row(page.content, page.index, entry, page.navigate)

static func add_filter(page: Control, title: String, field: String, values: Array, current: Dictionary, nested: bool = false) -> void:
	if nested:
		values = Q.facet_values(page.index, field, values)
	var row := HBoxContainer.new()
	row.add_child(W.label(title, 14))
	var select := OptionButton.new()
	select.clip_text = true
	select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	select.add_item("全部")
	for value: String in values:
		var entry: Dictionary = page.index.entries.get(value, {})
		select.add_item(entry.get("name", Q.ENUMS.get(value, value)))
	select.select(values.find(current.get(field, "")) + 1)
	select.item_selected.connect(func(i: int) -> void:
		var next: Dictionary = page.view.duplicate(true)
		if not next.has("query"):
			next.query = {}
		if nested and not next.query.has("filters"):
			next.query.filters = {}
		var target: Dictionary = next.query.filters if nested else next.query
		target[field] = "" if i == 0 else values[i - 1]
		page.navigate(next))
	row.add_child(select)
	page.content.add_child(row)

static func timeline(page: Control) -> void:
	page.content.add_child(W.label("地月年表", 28))
	var filters: Dictionary = page.view.get("query", {})
	for field: String in ["era", "faction", "tag"]:
		var values: Array = []
		for row: Dictionary in page.index.timeline:
			var options: Array = [row.era] if field == "era" else row.get("factions" if field == "faction" else "tags", [])
			for item: String in options:
				if not item in values:
					values.append(item)
		add_filter(page, Q.field_label(field), field, values, filters)
	for section: Dictionary in Q.timeline_sections(page.index, filters):
		if not section.key.is_empty():
			Cards.link(page.content, page.index, section.key, section.label, page.navigate)
		else:
			page.content.add_child(W.label(section.label, 22))
		for row: Dictionary in section.items:
			var box := VBoxContainer.new()
			box.add_child(W.label(row.date + (" · 傳聞" if row.visibility == "rumor" else ""), 14))
			if row.get("event_raw", "").is_empty():
				box.add_child(W.label(row.get("title", "事件"), 22))
			else:
				Cards.link(box, page.index, row.event, row.get("title", "事件"), page.navigate, row.event_raw)
			box.add_child(W.label(row.get("summary", "")))
			for faction: String in row.get("factions", []):
				var target: String = page.index.resolve(faction, "lore")
				Cards.link(box, page.index, target, page.index.entries.get(target, {}).get("name", faction), page.navigate, faction)
			page.content.add_child(W.panel(box))

