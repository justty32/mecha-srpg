extends RefCounted

const W = preload("res://game/ui/shared/widgets.gd")
const Q = preload("res://game/ui/wiki/query.gd")
const Age = preload("res://game/core/age.gd")
const Markdown = preload("res://game/ui/wiki/markdown.gd")

static func render(parent: VBoxContainer, index: RefCounted, entry: Dictionary, navigate: Callable) -> void:
	parent.add_child(W.label(entry.name + Q.badge(entry), 28))
	parent.add_child(W.label("%s · %s" % [Q.kind_label(entry.kind), entry.id], 14))
	if not entry.summary.is_empty():
		parent.add_child(W.label(entry.summary))
	if not entry.aka.is_empty():
		parent.add_child(W.label("別名　" + "、".join(entry.aka), 14))
	var data: Dictionary = entry.data
	var unknown: Dictionary = {}
	if entry.kind == "person" and data.get("kind") == "human" and (data.get("age") is float or data.get("age") is int):
		var rules: Dictionary = index.entries.get(entry.pack + ":file/rules/cockpit", {}).get("data", {})
		var growth: Dictionary = rules.get("growth", {})
		if growth.has("daysPerYear") and growth.has("driveHoursPerYear") and growth.has("agingRate"):
			var appearance: Variant = Age.apparent_age(data, {}, 0.0, growth)
			parent.add_child(W.label("外貌 %d 歲（實齡 %d）" % [int(appearance), int(data.age)]))
	if not entry.body.is_empty():
		parent.add_child(W.label("本文", 22))
		markdown(parent, entry.body, index, entry.pack, navigate)
	for field: String in data:
		if field in ["id", "name", "title", "summary", "description", "body", "aka", "visibility", "fieldVisibility", "occurs"]:
			continue
		if not Q.FIELDS.has(field):
			unknown[field] = data[field]
			continue
		var marked: bool = data.get("fieldVisibility", {}).get(field) == "rumor"
		var section := VBoxContainer.new()
		section.add_child(W.label(Q.field_label(field) + (" · 傳聞" if marked else ""), 22))
		var shown: Variant = data[field]
		if field == "mercPolicy" and shown is Dictionary:
			shown = shown.duplicate(true)
			for rating: String in ["generosity", "reliability"]:
				if shown.get(rating) is int or shown.get(rating) is float: shown[rating] = str(shown[rating]) + "／5"
		value(section, shown, index, entry.pack, navigate, 0)
		parent.add_child(W.panel(section))
	if not unknown.is_empty():
		var raw := VBoxContainer.new()
		raw.visible = false
		var toggle := W.button("其他原始資料　展開 / 收合", func() -> void:
			if raw.get_child_count() == 0:
				value(raw, unknown, index, entry.pack, navigate, 0)
			raw.visible = not raw.visible)
		parent.add_child(toggle)
		parent.add_child(raw)
	for field: String in ["bodyPlan", "species"]:
		var target: Dictionary = index.entries.get(index.resolve(str(data.get(field, "")), entry.pack), {})
		if target.is_empty():
			continue
		var section := VBoxContainer.new()
		section.add_child(W.label("%s · %s" % [Q.field_label(field), target.name], 22))
		for nested: String in ["family", "gradeRange", "parts", "baseAttrsByGrade", "pools"]:
			if target.data.has(nested):
				section.add_child(W.label(Q.field_label(nested)))
				value(section, target.data[nested], index, target.pack, navigate, 0)
		if field == "species":
			var body_key: String = index.resolve(str(target.data.get("bodyPlan", "")), target.pack)
			var body: Dictionary = index.entries.get(body_key, {})
			if body.get("data", {}).has("parts"):
				section.add_child(W.label("物種 · 部位與層", 22))
				value(section, body.data.parts, index, body.pack, navigate, 0)
		parent.add_child(W.panel(section))
	parent.add_child(W.label("引用", 22))
	for ref: Dictionary in entry.refs:
		link(parent, index, ref.target, "%s · %s" % [ref.label, ref.field], navigate, ref.raw)
	parent.add_child(W.label("反向引用", 22))
	var grouped: Dictionary = {}
	for back: Dictionary in index.backlinks.get(entry.key, []):
		var source: Dictionary = index.entries[back.from]
		if not grouped.has(source.category):
			grouped[source.category] = []
		grouped[source.category].append(back)
	for category: String in grouped:
		parent.add_child(W.label(index.categories[category].label, 18))
		for back: Dictionary in grouped[category]:
			link(parent, index, back.from, "%s · %s" % [back.fromName, back.field], navigate)

static func link(parent: Node, index: RefCounted, key: String, title: String, navigate: Callable, raw: String = "") -> void:
	if key.is_empty() or not index.entries.has(key):
		parent.add_child(W.label((raw if not raw.is_empty() else title) + "（未建立）", 14))
	else:
		var button: Button = W.button(title, func() -> void: navigate.call({"v": "entry", "key": key}))
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.set_meta("entry_key", key)
		parent.add_child(button)

static func value(parent: Node, data: Variant, index: RefCounted, pack: String, navigate: Callable, depth: int) -> void:
	if depth > 16:
		parent.add_child(W.label("內容層次過深", 14))
		return
	if data is Dictionary:
		for key: String in data:
			if key in ["visibility", "fieldVisibility"]:
				continue
			parent.add_child(W.label("　".repeat(mini(depth, 3)) + Q.field_label(key) + (" · 傳聞" if data.get("visibility") == "rumor" else ""), 14))
			var target: String = index.resolve(key, pack)
			if not target.is_empty():
				link(parent, index, target, index.entries[target].name, navigate)
			value(parent, data[key], index, pack, navigate, depth + 1)
	elif data is Array:
		if data.is_empty():
			parent.add_child(W.label("—", 14))
		for item: Variant in data:
			value(parent, item, index, pack, navigate, depth + 1)
	elif data is String:
		var target: String = index.resolve(data, pack)
		if not target.is_empty() or index.id_regex.search(data) != null:
			link(parent, index, target, index.entries.get(target, {}).get("name", data), navigate, data)
		else:
			parent.add_child(W.label(Q.ENUMS.get(data, data)))
	else:
		parent.add_child(W.label("是" if data is bool and data else ("否" if data is bool else str(data))))

static func markdown(parent: Node, body: String, index: RefCounted, pack: String, navigate: Callable) -> void:
	Markdown.render(parent, body, index, pack, navigate)


