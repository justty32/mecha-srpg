extends RefCounted

static func local_path(value: String, base: String = "") -> Dictionary:
	var root: String = (ProjectSettings.globalize_path("res://") if base.is_empty() else base).trim_suffix("/")
	var path := root.path_join(value).simplify_path() if not value.is_absolute_path() else value.simplify_path()
	if value.strip_edges().is_empty() or not path.replace("\\", "/").begins_with(root.replace("\\", "/") + "/"):
		return {"ok": false, "error": "path 必須位於專案內。"}
	return {"ok": true, "value": path}
