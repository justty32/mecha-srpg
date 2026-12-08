extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const World = preload("res://game/ops/content/load.gd")

var _battle: Dictionary = {}
var _operations: Dictionary = {}

func prepare(page: String, initial: Dictionary) -> Dictionary:
	var value: Dictionary = initial.duplicate()
	if page == "wiki":
		return {"ok": true, "value": value}
	if page == "ops":
		if not value.has("db") or not value.has("world"):
			if _operations.is_empty():
				var loaded: Dictionary = World.load_world_dirs(["res://content/base"])
				if loaded.get("db") == null or loaded.get("world") == null or not loaded.get("errors", []).is_empty():
					return {"ok": false, "error": "營運內容驗證失敗：" + str(loaded.get("errors", []))}
				_operations = loaded
			value["db"] = _operations.db
			value["world"] = _operations.world
			value["warnings"] = _operations.get("warnings", [])
	elif not value.has("session") and not value.has("db"):
		if _battle.is_empty():
			var loaded: Dictionary = Files.load_content_dirs(["res://content/base"])
			if loaded.get("db") == null or not loaded.get("errors", []).is_empty():
				return {"ok": false, "error": "戰鬥內容驗證失敗：" + str(loaded.get("errors", []))}
			_battle = loaded
		value["db"] = _battle.db
		value["warnings"] = _battle.get("warnings", [])
	return {"ok": true, "value": value}
