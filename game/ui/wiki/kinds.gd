extends RefCounted

static var _config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/ui/wiki-kinds.json"))
const GROUP_LABELS := {"lore": "世界觀", "game": "戰鬥內容", "ops": "營運資料", "other": "其他資料"}

static func label(kind: String) -> String:
	return _config.labels.get(kind, kind)

static func group_id(pack: String, path: String) -> String:
	if pack == "lore": return "lore"
	if pack == "base": return "ops" if path.begins_with("world/") else "game"
	return "other"

static func group_rank(group: String) -> int:
	return _config.groups.find(group)

static func rank(group: String, kind: String) -> int:
	var order: Array = _config.order.get(group, [])
	var position: int = order.find(kind)
	return position if position >= 0 else order.size() + (0 if _config.labels.has(kind) else 1)
