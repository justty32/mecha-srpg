extends RefCounted

static func violations(source: String) -> Array[String]:
	var out: Array[String] = []
	var matcher := RegEx.create_from_string("(?:preload|load)\\s*\\(\\s*[\"']([^\"']+)[\"']")
	for found: RegExMatch in matcher.search_all(source):
		var path: String = found.get_string(1)
		if path.begins_with("res://game/rules/") or path.begins_with("res://game/ai/"): out.append(path)
	return out

static func scripts(directory: String) -> Array[String]:
	var out: Array[String] = []
	for file: String in DirAccess.get_files_at(directory):
		if file.ends_with(".gd"): out.append(directory.path_join(file))
	for child: String in DirAccess.get_directories_at(directory): out.append_array(scripts(directory.path_join(child)))
	return out

static func run(t: Variant, _db: Variant) -> void:
	t.begin("boundary/negative-positive")
	for source: String in ["const A = preload(\"res://game/" + "rules/index.gd\")", "var b = load(\"res://game/" + "ai/index.gd\")", "const C = preload(\n 'res://game/" + "rules/flow.gd'\n)"]:
		t.eq(violations(source).size(), 1, "forbidden rule/AI direct dependency is detected")
	t.eq(violations("const S = preload('res://game/sim/session.gd')"), [], "formal session dependency allowed")
	t.eq(violations("const C = preload('res://game/core/ids.gd')"), [], "core dependency allowed")
	t.end()
	t.begin("boundary/all-native-ui")
	var files: Array[String] = scripts("res://game/ui")
	t.ok(files.size() > 10, "gate scans actual native UI tree")
	for path: String in files: t.eq(violations(FileAccess.get_file_as_string(path)), [], "no direct rules/AI dependency " + path)
	t.end()
