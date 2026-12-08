extends RefCounted
const BattleLoader = preload("res://game/platform/content_files.gd")
const WorldLoader = preload("res://game/ops/content/load.gd")
var root: String = ProjectSettings.globalize_path("res://").trim_suffix("/")
var packs: Array = ["content/base"]
var battle: Variant = null
var world_data: Variant = null

func battle_db() -> Dictionary:
	if battle != null: return {"ok": true, "value": battle}
	var paths: Array = []
	for pack: String in packs: paths.append("res://" + pack)
	var loaded: Dictionary = BattleLoader.load_content_dirs(paths)
	if not loaded.errors.is_empty(): return {"ok": false, "error": "內容載入失敗：" + JSON.stringify(loaded.errors.slice(0, 3))}
	battle = loaded.db
	return {"ok": true, "value": battle}

func world() -> Dictionary:
	if world_data != null: return {"ok": true, "value": world_data}
	var paths: Array = []
	for pack: String in packs: paths.append("res://" + pack)
	var loaded: Dictionary = WorldLoader.load_world_dirs(paths)
	if not loaded.errors.is_empty(): return {"ok": false, "error": "世界內容載入失敗：" + JSON.stringify(loaded.errors.slice(0, 3))}
	world_data = {"db": loaded.db, "world": loaded.world}
	return {"ok": true, "value": world_data}

func local_path(value: String) -> Dictionary:
	return preload("res://game/tools/paths.gd").local_path(value, root)
