extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Visibility = preload("res://game/ui/wiki/visibility.gd")
const Query = preload("res://game/ui/wiki/query.gd")
const Markdown = preload("res://game/ui/wiki/markdown_ast.gd")
const Collation = preload("res://game/core/collation/collation.gd")
const Kinds = preload("res://game/ui/wiki/kinds.gd")
var entries: Dictionary = {}
var categories: Dictionary = {}
var backlinks: Dictionary = {}
var timeline: Array = []
var issues: Array = []
var packs: Array = []
var id_regex := RegEx.create_from_string(r"^(?:([a-z][a-z0-9-]*):)?([a-z][a-z0-9-]*/[a-z0-9][a-z0-9._-]*)$")

func load_official() -> void:
	var files: Array = []
	for pack: String in ["base", "lore"]:
		var result := Files.read_pack_dir("res://content/" + pack)
		issues.append_array(result.errors)
		for path: String in result.files:
			files.append({"pack": pack, "path": path, "data": result.files[path]})
	build(files, false)

func build(raw_files: Array, reset: bool = true) -> void:
	entries.clear()
	categories.clear()
	backlinks.clear()
	timeline.clear()
	packs.clear()
	if reset:
		issues.clear()
	var timelines: Array = []
	for file: Dictionary in Visibility.public_files(raw_files):
		var data: Variant = file.data
		if not data is Dictionary:
			issues.append({"file": file.path, "message": "JSON 頂層必須是物件"})
			continue
		if not file.pack in packs:
			packs.append(file.pack)
		if file.pack == "lore" and file.path == "timeline.json":
			if data.get("entries") is Array:
				timelines.append_array(data.entries)
			else:
				issues.append({"file": file.path, "message": "年表 entries 必須是陣列"})
			continue
		if data.has("id") and (not data.id is String or data.id.is_empty()):
			issues.append({"file": file.path, "message": "id 必須是非空字串"})
			continue
		var id: String = data.get("id", "file/" + String(file.path).trim_suffix(".json"))
		var kind: String = id.get_slice("/", 0) if data.has("id") else String(file.path).get_base_dir().get_file()
		if kind.is_empty():
			kind = "file"
		var key: String = file.pack + ":" + id
		if entries.has(key):
			issues.append({"file": file.path, "message": "重複條目，採用後一筆 " + key})
		var name: String = text(data.get("name"))
		if name.is_empty(): name = text(data.get("title"))
		var summary: String = text(data.get("summary"))
		if summary.is_empty(): summary = text(data.get("description"))
		entries[key] = {"key": key, "id": id, "pack": file.pack, "path": file.path, "kind": kind,
			"category": file.pack + ":" + kind, "name": name if not name.is_empty() else id.get_file(),
			"summary": summary, "body": text(data.get("body")),
			"aka": strings(data.get("aka", [])), "tags": strings(data.get("tags", [])), "data": data, "refs": [], "facets": {}}
	for entry: Dictionary in entries.values():
		name_entry(entry, {})
		entry["search_body"] = Markdown.plain_text(Markdown.parse(str(entry.body)))
	for entry: Dictionary in entries.values():
		scan(entry, entry.data, "")
		for raw: String in Markdown.extract_link_targets(entry.body):
			add_ref(entry, raw, "body")
		for ref: Dictionary in entry.refs:
			if not ref.target.is_empty():
				if not backlinks.has(ref.target):
					backlinks[ref.target] = []
				backlinks[ref.target].append({"from": entry.key, "fromName": entry.name, "field": ref.field, "rel": ref.rel})
		for field: String in ["grade", "family", "cls", "origin", "mode", "slot", "scope", "symmetry", "kind", "era", "period", "faction"]:
			var values: Array = strings(entry.data.get(field, []))
			if field == "grade":
				values.append_array(strings(entry.data.get("gradeRange", [])))
			if field == "family" and values.is_empty():
				var species: Dictionary = entries.get(resolve(str(entry.data.get("species", "")), entry.pack), {})
				values = strings(species.get("data", {}).get("family", []))
			if not values.is_empty():
				entry.facets[field] = values
		var eras: Array = []
		for raw: String in strings(entry.data.get("era", [])) + strings(entry.data.get("period", [])):
			var resolved: String = resolve(raw, entry.pack)
			eras.append(resolved if not resolved.is_empty() else raw)
		if not eras.is_empty():
			entry.facets.era = eras
		var factions: Array = []
		for ref: Dictionary in entry.refs:
			if entries.get(ref.target, {}).get("kind") == "faction" and not ref.target in factions:
				factions.append(ref.target)
		if not factions.is_empty():
			entry.facets.faction = factions
		entry.facets.tag = entry.tags
		var category: String = entry.category
		if not categories.has(category):
			var group: String = Kinds.group_id(entry.pack, entry.path)
			categories[category] = {"key": category, "pack": entry.pack, "kind": entry.kind, "label": ("大事件" if entry.pack == "lore" else "營運事件") if entry.kind == "event" and entry.pack in ["lore", "base"] else Query.kind_label(entry.kind), "count": 0, "group_id": group, "group": Kinds.GROUP_LABELS[group]}
		categories[category].count += 1
	var ordered_categories: Array = categories.values()
	Collation.stable_sort(ordered_categories, func(a: Dictionary, b: Dictionary) -> bool:
		var order: int = Kinds.group_rank(a.group_id) - Kinds.group_rank(b.group_id)
		if order == 0: order = Kinds.rank(a.group_id, a.kind) - Kinds.rank(b.group_id, b.kind)
		if order == 0: order = Collation.zh_hant_compare(a.label, b.label)
		if order == 0: order = Collation.default_compare(a.key, b.key)
		return order < 0)
	categories.clear()
	for category: Dictionary in ordered_categories: categories[category.key] = category
	var listed: Dictionary = {}
	for row: Variant in timelines:
		if row is Dictionary:
			listed[resolve(str(row.get("event", "")), "lore")] = true
	for entry: Dictionary in entries.values():
		if entry.pack == "lore" and entry.kind == "event" and entry.data.has("date") and not listed.has(entry.key):
			var row: Dictionary = entry.data.duplicate(true)
			row.title = entry.name
			row.event = entry.id
			timelines.append(row)
	for row: Variant in timelines:
		if not row is Dictionary:
			issues.append({"message": "年表項目必須是物件"})
			continue
		var event: String = resolve(str(row.get("event", "")), "lore")
		var data: Dictionary = entries.get(event, {}).get("data", {})
		if row.get("occurs") == "possible" or data.get("occurs") == "possible":
			continue
		var item: Dictionary = row.duplicate(true)
		item.event_raw = str(row.get("event", ""))
		item.event = event
		item.date = str(row.get("date", ""))
		item.era = str(row.get("era", row.get("period", data.get("period", data.get("era", "未分時代")))))
		item.era_key = resolve(item.era, "lore")
		if item.era_key.is_empty():
			for era: Dictionary in entries.values():
				if era.pack == "lore" and era.kind == "era" and era.name == item.era:
					item.era_key = era.key
		item.visibility = "rumor" if row.get("visibility") == "rumor" or data.get("visibility") == "rumor" else "public"
		timeline.append(item)
	Collation.stable_sort(timeline, func(a: Dictionary, b: Dictionary) -> bool: return Collation.default_compare(Query.date_key(a.date), Query.date_key(b.date)) < 0)

func name_entry(entry: Dictionary, visiting: Dictionary) -> String:
	if visiting.has(entry.key):
		return entry.name
	visiting[entry.key] = true
	if not text(entry.data.get("name")).is_empty() or not text(entry.data.get("title")).is_empty():
		return entry.name
	var field: String = "frame" if entry.kind == "model" else "species"
	var target: Dictionary = entries.get(resolve(str(entry.data.get(field, "")), entry.pack), {})
	if not target.is_empty():
		entry.name = name_entry(target, visiting)
		if field == "frame": entry.name += "（機型）"
		elif not text(entry.data.get("grade")).is_empty(): entry.name += " " + entry.data.grade
	return entry.name

func resolve(raw: String, pack: String) -> String:
	if id_regex.search(raw) == null:
		return ""
	if raw.contains(":"):
		return raw if entries.has(raw) else ""
	for candidate: String in [pack, "base"] + packs:
		if entries.has(candidate + ":" + raw):
			return candidate + ":" + raw
	return ""

func add_ref(entry: Dictionary, raw: String, field: String, rel: String = "", note: String = "") -> void:
	if id_regex.search(raw) == null:
		return
	for ref: Dictionary in entry.refs:
		if ref.raw == raw and ref.field == field:
			return
	var target: String = resolve(raw, entry.pack)
	entry.refs.append({"raw": raw, "target": target, "label": entries.get(target, {}).get("name", raw), "field": field, "rel": rel, "note": note})

func scan(entry: Dictionary, value: Variant, field: String, rel: String = "", note: String = "", ancestors: Array = []) -> void:
	if value is String:
		add_ref(entry, value, field, rel, note)
		return
	if not (value is Array or value is Dictionary) or ancestors.any(func(parent: Variant) -> bool: return is_same(parent, value)):
		return
	ancestors.append(value)
	if value is Array:
		for i: int in range(value.size()):
			scan(entry, value[i], "%s[%d]" % [field, i], rel, note, ancestors)
	elif value is Dictionary:
		if field.begins_with("relations"):
			rel = str(value.get("stance", value.get("relation", value.get("type", value.get("kind", value.get("rel", rel))))))
			note = str(value.get("note", note))
		for key: String in value:
			if field.is_empty() and key in ["id", "body"]:
				continue
			var child: String = key if field.is_empty() else field + "." + key
			add_ref(entry, key, child, str(value[key]) if field.begins_with("relations") and value[key] is String else rel, note)
			scan(entry, value[key], child, rel, note, ancestors)
	ancestors.pop_back()

static func text(value: Variant) -> String:
	return value if value is String else ""

static func strings(value: Variant) -> Array:
	var source: Array = [value] if value is String else (value if value is Array else [])
	var output: Array = []
	for item: Variant in source:
		if item is String and not item.is_empty() and item not in output: output.append(item)
	return output

