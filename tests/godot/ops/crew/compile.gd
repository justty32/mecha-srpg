extends SceneTree

func _initialize() -> void:
	var failed: int = 0
	var passed: int = 0
	for area: String in ["crew", "contracts", "war"]:
		var directory: String = "res://game/ops/" + area
		for filename: String in DirAccess.get_files_at(directory):
			if not filename.ends_with(".gd"): continue
			var script: Variant = load(directory + "/" + filename)
			if script == null or not script.can_instantiate(): failed += 1
			else: passed += 1
	print("RESULT services compile passed=%s failed=%s" % [passed, failed])
	quit(1 if failed else 0)
