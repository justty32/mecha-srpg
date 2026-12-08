extends SceneTree

const DOMAINS: Array[String] = [
	"state", "content", "world", "crew", "contracts", "war", "time", "sortie", "sim", "text",
]

func _initialize() -> void:
	var failed: int = 0
	var passed: int = 0
	var loaded: Array = []
	for domain: String in DOMAINS:
		var directory: String = "res://game/ops/" + domain
		print("OPS_COMPILE ", domain)
		for filename: String in DirAccess.get_files_at(directory):
			if not filename.ends_with(".gd"):
				continue
			var path: String = directory + "/" + filename
			print("OPS_COMPILE_FILE ", path)
			var script: Variant = load(path)
			loaded.append(script)
			if script == null or not script.can_instantiate():
				failed += 1
				print("FAIL compile ", path)
			else:
				passed += 1
	print("RESULT ops compile passed=%s failed=%s" % [passed, failed])
	quit(1 if failed else 0)
