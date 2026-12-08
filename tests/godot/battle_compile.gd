extends RefCounted
## 純腳本載入驗證，不使用 editor import 或全域 class cache。

static func run(t) -> bool:
	var files: Array[String] = []
	for directory: String in ["res://game/rules", "res://game/ai", "res://game/sim"]:
		_collect(directory, files)
	if "--battle-test-scripts" in OS.get_cmdline_user_args():
		for directory: String in ["res://tests/godot/rules", "res://tests/godot/ai", "res://tests/godot/sim"]:
			_collect(directory, files)
	t.ok(files.size() >= 3, "battle production scripts were discovered")
	files.sort()
	var loaded: Array = []
	for path: String in files:
		print("BATTLE_COMPILE ", path)
		var script: Variant = load(path)
		loaded.append(script)
		t.ok(script is GDScript and script.can_instantiate(), "battle script compiles: " + path)
	return true


static func _collect(path: String, files: Array[String]) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for name: String in directory.get_files():
		if name.ends_with(".gd"):
			files.append(path.path_join(name))
	for name: String in directory.get_directories():
		_collect(path.path_join(name), files)
