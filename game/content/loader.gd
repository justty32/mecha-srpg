extends RefCounted

const Definitions = preload("res://game/core/definitions.gd")
const Ids = preload("res://game/core/ids.gd")
const ContentDB = preload("res://game/content/content_db.gd")
const Registry = preload("res://game/content/registry.gd")
const Result = preload("res://game/core/result.gd")
const Schema = preload("res://game/content/schema.gd")
const Values = preload("res://game/content/value.gd")
const Merged = preload("res://game/content/merged_checks.gd")

const RULE_TABLES = {
	"damage-modifiers": "damageModifiers", "morale-events": "moraleEvents", "injuries": "injuries",
}


static func _normalize(value: Variant, pack_id: String) -> Variant:
	if value is String:
		var parsed: Variant = Ids.parse_id(value)
		if parsed != null and Ids.is_content_kind(parsed.kind) and parsed.pack == null:
			return "%s:%s" % [pack_id, value]
	elif value is Array:
		var result: Array = []
		for item in value:
			result.append(_normalize(item, pack_id))
		return result
	elif value is Dictionary:
		var result: Dictionary = {}
		for key in Values.keys(value):
			result[_normalize(key, pack_id)] = _normalize(value[key], pack_id)
		return result
	return value


static func _valid(name: String, value: Variant, file: String, schema_defs: Dictionary, errors: Array) -> bool:
	var issues := Schema.validate_against(name, value, schema_defs)
	for issue in issues:
		Values.issue(errors, file, issue.path, issue.message)
	return issues.is_empty()


static func _sorted_packs(packs: Array, schema_defs: Dictionary, errors: Array) -> Array:
	var by_id: Dictionary = {}
	for source in packs:
		var file := "%s/pack.json" % source.root
		if not source.files.has("pack.json"):
			Values.issue(errors, file, "$", "missing pack.json")
			continue
		var def: Variant = source.files["pack.json"]
		if not _valid("pack", def, file, schema_defs, errors):
			continue
		var parsed: Variant = Ids.parse_id("%s:frame/probe" % def.id)
		if parsed == null or parsed.pack != def.id:
			Values.issue(errors, file, "$.id", "invalid pack id " + def.id)
			continue
		if by_id.has(def.id):
			Values.issue(errors, file, "$.id", "duplicate pack " + def.id)
		else:
			by_id[def.id] = {"source": source, "def": def}
	for entry in by_id.values():
		for i in entry.def.depends.size():
			var dependency: String = entry.def.depends[i]
			if not by_id.has(dependency):
				Values.issue(errors, "%s/pack.json" % entry.source.root, "$.depends[%d]" % i, "missing dependency " + dependency)
	var pending := by_id.keys()
	pending.sort()
	var loaded: Dictionary = {}
	var result: Array = []
	while not pending.is_empty():
		var index := pending.find_custom(func(id: String) -> bool:
			return by_id[id].def.depends.all(func(dep: String) -> bool: return loaded.has(dep) or not by_id.has(dep)))
		if index == -1:
			for id in pending:
				Values.issue(errors, "%s/pack.json" % by_id[id].source.root, "$.depends", "cyclic dependency prevents loading")
			break
		var id: String = pending.pop_at(index)
		loaded[id] = true
		result.append(by_id[id])
	return result


static func load_packs(packs: Array, schema_defs: Dictionary) -> Dictionary:
	var errors: Array = []
	var warnings: Array = []
	var sorted := _sorted_packs(packs, schema_defs, errors)
	var pack_defs: Array = []
	var registries := Registry.empty_registries()
	var rules := {"constants": {}, "damageModifiers": [], "moraleEvents": [], "injuries": []}
	var defs: Dictionary = {}
	var definitions: Dictionary = {}
	var rule_sources: Array = []
	var folders: Dictionary = {}
	for kind in Ids.KIND_FOLDERS:
		folders[Ids.KIND_FOLDERS[kind]] = kind
	for entry in sorted:
		pack_defs.append(entry.def)
		var source: Dictionary = entry.source
		var pack_id: String = entry.def.id
		var relatives: Array = source.files.keys()
		relatives.sort()
		for relative in relatives:
			if relative == "pack.json" or relative.begins_with("world/"):
				continue
			var file := "%s/%s" % [source.root, relative]
			var value: Variant = source.files[relative]
			var segments: PackedStringArray = relative.split("/")
			if segments.size() != 2 or segments[0].is_empty() or segments[1].length() <= 5 or not relative.ends_with(".json"):
				Values.issue(errors, file, "$", "invalid content file path")
				continue
			var folder := segments[0]
			var name := segments[1].trim_suffix(".json")
			if folder == "registries":
				if not _valid("registry", value, file, schema_defs, errors):
					continue
				if value.kind != name:
					Values.issue(errors, file, "$.kind", "registry kind differs from filename")
					continue
				var merged := Registry.merge_registry(registries, value)
				if not Result.is_ok(merged):
					Values.issue(errors, file, "$.entries", merged.error)
					return {"db": null, "errors": errors, "warnings": warnings}
			elif folder == "rules":
				if name not in Definitions.RULE_FILES:
					Values.issue(errors, file, "$", "unknown rules file")
					continue
				if _valid("rules-" + name, value, file, schema_defs, errors):
					_add_rule(rules, rule_sources, name, file, _normalize(value, pack_id))
			else:
				var kind: String = folders.get(folder, "")
				if kind.is_empty():
					Values.issue(errors, file, "$", "unknown content folder")
					continue
				if not _valid(kind, value, file, schema_defs, errors):
					continue
				var parsed: Variant = Ids.parse_id(value.id)
				if parsed == null or parsed.kind != kind or parsed.name != name:
					Values.issue(errors, file, "$.id", "id kind or name differs from file path")
					continue
				var normalized: Dictionary = _normalize(value, pack_id)
				var table: Dictionary = defs.get_or_add(kind, {})
				if table.has(normalized.id):
					Values.issue(warnings, file, "$.id", "overrides " + normalized.id)
				table[normalized.id] = normalized
				definitions[normalized.id] = {"file": file, "path": "$", "value": normalized}
	var created := ContentDB.create_content_db(pack_defs, registries, rules, defs)
	if not Result.is_ok(created):
		Values.issue(errors, "<content-db>", "$", created.error)
		return {"db": null, "errors": errors, "warnings": warnings}
	var db: ContentDB = created.value
	Merged.check(db, definitions, rule_sources, errors, warnings)
	return {"db": db, "errors": errors, "warnings": warnings}


static func _add_rule(rules: Dictionary, sources: Array, name: String, file: String, value: Dictionary) -> void:
	# SPEC-GAP：沿用常數後到覆寫同鍵與列式表按載入順序追加。
	if name == "constants":
		rules.constants.merge(value.constants, true)
	elif name == "cockpit":
		rules["cockpit"] = value
		sources.append({"file": file, "value": value, "path": "$"})
	else:
		rules[RULE_TABLES[name]].append_array(value.rows)
		for i in value.rows.size():
			sources.append({"file": file, "value": value.rows[i], "path": "$.rows[%d]" % i})
