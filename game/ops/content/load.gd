extends RefCounted
const Ids = preload("res://game/core/ids.gd")
const Loader = preload("res://game/content/loader.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const WORLD_FOLDERS := {"operations": "operation", "treaties": "treaty", "lineages": "lineage", "models": "model", "forces": "forces", "rifts": "rift", "encounters": "encounter", "factions-ops": "faction-ops", "actors": "actor", "maps": "map", "places": "place", "lanes": "lane", "regions": "regions", "wterrains": "wterrain", "contracts": "contract", "actions": "action", "markets": "market", "services": "service", "recruit-pools": "recruit", "backgrounds": "background", "beasts": "beasts", "omens": "omen", "research": "research", "jobs": "job", "names": "names", "events": "event", "dialogues": "dialogue", "rooms": "room", "templates": "templates", "campaign-start": "start"}
const WORLD_KINDS := ["calendar", "ship", "keymap", "affinity", "operation", "treaty", "lineage", "model", "forces", "rift", "encounter", "faction-ops", "actor", "map", "place", "lane", "regions", "wterrain", "contract", "action", "market", "service", "recruit", "background", "beasts", "omen", "research", "job", "names", "event", "dialogue", "room", "templates", "start"]

static func _normalize(value: Variant, pack: String, field: String = "") -> Variant:
	if field in ["text", "name", "title", "topic", "pattern", "flavor", "ref", "base", "lines", "names", "epithets"]:
		return value
	if value is String:
		var parsed: Variant = Ids.parse_id(value)
		if parsed != null and (Ids.is_content_kind(parsed.kind) or parsed.kind in WORLD_KINDS) and parsed.pack == null:
			return "%s:%s" % [pack, value]
	elif value is Array:
		return value.map(func(item: Variant) -> Variant: return _normalize(item, pack))
	elif value is Dictionary:
		var result: Dictionary = {}
		for key in value:
			result[_normalize(key, pack)] = _normalize(value[key], pack, key)
		return result
	return value

static func load_world_packs(packs: Array, schema_defs: Dictionary = {}) -> Dictionary:
	if schema_defs.is_empty():
		var schema: Dictionary = load("res://game/platform/content_files.gd").read_schema_defs()
		schema_defs = schema.defs
	var core := Loader.load_packs(packs, schema_defs)
	var errors: Array = core.errors.duplicate(); var warnings: Array = core.warnings.duplicate(); var tables: Dictionary = {}
	if core.db == null:
		return {"db": null, "world": null, "errors": errors, "warnings": warnings}
	var invalid_graph := false
	for pack in core.db.packs:
		var source: Dictionary = {}
		for p in packs:
			if p.files.get("pack.json", {}).get("id") == pack.id:
				source = p; break
		var keys: Array = source.files.keys(); keys.sort()
		for relative in keys:
			if not relative.begins_with("world/"):
				continue
			var file: String = "%s/%s" % [source.root, relative]
			var parts: PackedStringArray = relative.substr(6).split("/")
			var single: String = parts[0].trim_suffix(".json") if parts.size() == 1 else ""
			var kind: String = "keymap" if single == "keymap-ops" else single if single in ["calendar", "ship", "affinity"] else WORLD_FOLDERS.get(parts[0], "") if parts.size() == 2 else ""
			if kind == "":
				errors.append({"file": file, "path": "$", "message": "unknown world path"}); continue
			var value: Variant = source.files[relative]
			if not value is Dictionary:
				errors.append({"file": file, "path": "$", "message": "world definition must be an object"}); continue
			if WorldDB._has_cycle(value, []):
				errors.append({"file": file, "path": "$", "message": "WorldDB 定義不可包含循環"})
				invalid_graph = true
				continue
			var cloned := Clone.clone_value(value)
			if not Result.is_ok(cloned):
				errors.append({"file": file, "path": "$", "message": cloned.error})
				invalid_graph = true
				continue
			var raw: Dictionary = cloned.value
			if kind == "event":
				if raw.get("where") == "node":
					raw["where"] = "place"
				if raw.get("where") == "route":
					raw["where"] = "field"
			var basename: String = parts[-1].trim_suffix(".json")
			if kind == "templates" and not raw.get("entries"):
				var entries: Dictionary = raw.duplicate(); entries.erase("id")
				raw = {"entries": entries}
				if value.has("id"):
					raw["id"] = value.id
			if raw.get("id") == null:
				raw["id"] = "%s/%s" % [kind, basename]
			var parsed: Variant = Ids.parse_id(raw.id) if raw.id is String else null
			if parsed == null or parsed.kind != kind or single == "" and parsed.name != basename:
				errors.append({"file": file, "path": "$.id", "message": "id differs from world kind/filename"}); continue
			var normalized: Dictionary = _normalize(raw, pack.id)
			if kind == "keymap":
				for message in WorldDB.keymap_errors(normalized):
					errors.append({"file": file, "path": "$", "message": message})
			if not tables.has(kind):
				tables[kind] = {}
			if tables[kind].has(normalized.id):
				warnings.append({"file": file, "path": "$.id", "message": "overrides %s" % normalized.id})
			tables[kind][normalized.id] = normalized
	var world: Variant = null
	if not invalid_graph:
		var created := WorldDB.create_world_db(core.db.packs, tables)
		if Result.is_ok(created): world = created.value
		else: errors.append({"file": "<world>", "path": "$", "message": created.error})
	return {"db": core.db, "world": world, "errors": errors, "warnings": warnings}

static func load_world_dirs(dirs: Array) -> Dictionary:
	var files: GDScript = load("res://game/platform/content_files.gd")
	var packs: Array = []; var issues: Array = []
	for dir in dirs:
		var p: Dictionary = files.read_pack_dir(dir)
		packs.append(p); issues.append_array(p.get("errors", []))
	var schemas: Dictionary = files.read_schema_defs()
	var result := load_world_packs(packs, schemas.defs)
	issues.append_array(schemas.errors)
	result.errors = issues + result.errors
	return result
