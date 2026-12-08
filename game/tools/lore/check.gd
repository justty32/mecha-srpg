extends RefCounted
const Context = preload("res://game/tools/lore/context.gd")
const References = preload("res://game/tools/lore/references.gd")
const Timeline = preload("res://game/tools/lore/timeline.gd")
const Paths = preload("res://game/tools/paths.gd")
const Json = preload("res://game/core/js_json.gd")
const Files = preload("res://game/platform/content_files.gd")

static func load_json(c: Variant, root: String, file: String) -> Variant:
	var source := FileAccess.open(root.path_join(file), FileAccess.READ)
	if source == null: c.errors.append(file + ": JSON 解析失敗：" + error_string(FileAccess.get_open_error())); return null
	var parsed := Files.parse_json(source.get_as_text())
	if not parsed.ok: c.errors.append(file + ": JSON 解析失敗：" + parsed.error); return null
	if not parsed.value is Dictionary: c.errors.append(file + ": 不是 JSON 物件"); return null
	return parsed.value

static func validate(root: String) -> Dictionary:
	var c := Context.new()
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://game/tools/lore/specs.json"))
	for spec: Dictionary in table.rows:
		var directory := DirAccess.open(root.path_join(spec.dir))
		if directory == null: continue
		var files := Array(directory.get_files()).filter(func(f: String) -> bool: return f.ends_with(".json"))
		files.sort()
		for filename: String in files:
			var file: String = spec.dir.path_join(filename)
			var rec: Variant = load_json(c, root, file)
			if rec == null: continue
			var base := filename.trim_suffix(".json")
			var expected: String = spec.kind + "/" + base
			if not c.same(c.value(rec, "id"), expected): c.errors.append("%s: id %s 應為 %s" % [file, c.quoted(c.value(rec, "id")), expected])
			if not c.matches("^[a-z0-9][a-z0-9-]*$", base): c.errors.append(file + ": 檔名須為 kebab-case")
			for key: String in spec.required:
				if not rec.has(key): c.errors.append(file + ": 缺必填欄 " + key)
			for key: String in rec:
				if not key in spec.required and not key in spec.optional and not key in ["visibility", "fieldVisibility", "secrets"]: c.warns.append(file + ": 未登記欄位 " + key)
			for key: String in ["name", "summary", "body"]:
				if rec.has(key) and not rec[key] is String: c.errors.append(file + "." + key + ": 應為字串")
			for key: String in ["aka", "tags"]:
				if rec.has(key) and not c.string_array(rec[key]): c.errors.append(file + "." + key + ": 應為字串陣列")
			if rec.has("gameRefs"):
				if not c.string_array(rec.gameRefs): c.errors.append(file + ".gameRefs: 應為字串陣列")
				else:
					for id: String in rec.gameRefs:
						if not c.game_ref(id): c.errors.append("%s.gameRefs: %s 格式應為 base:<kind>/<name>" % [file, id])
			if rec.get("id") is String:
				if c.ids.has(rec.id): c.errors.append(file + ": id 重複")
				c.ids[rec.id] = true
			c.docs.append({"file": file, "kind": spec.kind, "rec": rec})
	for doc: Dictionary in c.docs:
		References.check(c, doc.rec, doc.kind, doc.file)
		c.check_visibility(doc.rec, doc.file)
		c.check_body(doc.rec, doc.file)
	var timeline: Variant = null
	if FileAccess.file_exists(root.path_join("timeline.json")): timeline = load_json(c, root, "timeline.json")
	else: c.errors.append("timeline.json: 不存在")
	var timeline_count := Timeline.check(c, timeline)
	var continents: Dictionary = {}
	var counts: Dictionary = {}
	for doc: Dictionary in c.docs:
		counts[doc.kind] = counts.get(doc.kind, 0) + 1
		if doc.kind == "place":
			var key := c.text(c.value(doc.rec, "continent"))
			continents[key] = continents.get(key, 0) + 1
	for continent: String in Context.CONTINENTS:
		if continents.get(continent, 0) < 3: c.warns.append("places: 大洲「%s」只有 %s 個地點（目標 ≥ 3）" % [continent, continents.get(continent, 0)])
	return {"errors": c.errors, "warnings": c.warns, "continents": continents, "counts": counts, "timeline": timeline_count}

static func main(args: Array) -> int:
	if args.size() > 1: printerr("check-lore accepts one lore directory"); return 1
	var checked := Paths.local_path(args[0] if not args.is_empty() else "content/lore")
	if not checked.ok: printerr(checked.error); return 1
	var result := validate(checked.value)
	print("places per continent: " + Json.stringify(result.continents).value)
	print("counts: %s timeline=%s" % [Json.stringify(result.counts).value, result.timeline])
	for warning: String in result.warnings: print("WARN " + warning)
	for error: String in result.errors: print("ERROR " + error)
	print("errors=%s warnings=%s" % [result.errors.size(), result.warnings.size()])
	return 0 if result.errors.is_empty() else 1
