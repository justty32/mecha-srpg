extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/content/loader.gd")
const Ids = preload("res://game/core/ids.gd")
const Result = preload("res://game/core/result.gd")

const ROOT := "content/base"


# 用正式內容原檔和載入器組成小戰場的依賴閉包，省去無關內容的驗證和每工作複製。
static func load_boundary_content() -> Dictionary:
	var schema := Files.read_schema_defs()
	if not schema.errors.is_empty():
		return {"db": null, "errors": schema.errors}
	var todo: Array[String] = ["pack.json", "frames/hound-mk2.json", "terrains/plain.json"]
	for folder: String in ["registries", "rules"]:
		for name in DirAccess.get_files_at("res://%s/%s" % [ROOT, folder]):
			if name.ends_with(".json"):
				todo.append(folder + "/" + name)
	var queued: Dictionary = {}
	for path in todo:
		queued[path] = true
	var files: Dictionary = {}
	while not todo.is_empty():
		var path: String = todo.pop_back()
		var loaded := Files.read_json("res://" + ROOT + "/" + path)
		if not Result.is_ok(loaded):
			return {"db": null, "errors": [loaded.error]}
		files[path] = loaded.value
		_enqueue_refs(loaded.value, todo, queued)
	print("SIM_ASYNC boundary content files=", files.size(), " ticks_us=", Time.get_ticks_usec())
	return Loader.load_packs([{"root": ROOT, "files": files}], schema.defs)


static func _enqueue_refs(value: Variant, todo: Array[String], queued: Dictionary) -> void:
	if value is Dictionary:
		for key in value:
			_enqueue_refs(key, todo, queued)
			_enqueue_refs(value[key], todo, queued)
	elif value is Array:
		for entry in value:
			_enqueue_refs(entry, todo, queued)
	elif value is String:
		var parsed: Variant = Ids.parse_id(value)
		if parsed == null or (parsed.pack != null and parsed.pack != "base") or not Ids.KIND_FOLDERS.has(parsed.kind):
			return
		var relative: String = "%s/%s.json" % [Ids.KIND_FOLDERS[parsed.kind], parsed.name]
		if not queued.has(relative) and FileAccess.file_exists("res://" + ROOT + "/" + relative):
			queued[relative] = true
			todo.append(relative)
