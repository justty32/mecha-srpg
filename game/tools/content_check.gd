extends RefCounted
const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/content/loader.gd")
const Lint = preload("res://game/content/lint.gd")
const Ids = preload("res://game/core/ids.gd")
const Definitions = preload("res://game/core/definitions.gd")

static func main(args: Array) -> int:
	var dirs: Array = args if not args.is_empty() else ["content/base"]
	var packs: Array = []
	var schema := Files.read_schema_defs()
	var read_errors: Array = schema.errors.duplicate()
	for dir: String in dirs:
		var pack := Files.read_pack_dir(dir)
		packs.append(pack)
		read_errors.append_array(pack.errors)
	var result := Loader.load_packs(packs, schema.defs)
	if result.db != null: Lint.lint_content(result.db, packs, schema.defs, result.errors, result.warnings)
	var errors: Array = read_errors + result.errors
	if result.db != null:
		for pack: Dictionary in result.db.packs: print("pack %s %s" % [pack.id, pack.version])
		var counts: Dictionary = result.db.counts()
		for kind: String in Ids.CONTENT_KINDS:
			if counts.get(kind, 0) == 0: continue
			var detail := ""
			if kind == "person":
				var people: Array = result.db.all("person")
				detail = " (human %s, soul %s)" % [people.filter(func(p: Dictionary) -> bool: return p.kind == "human").size(), people.filter(func(p: Dictionary) -> bool: return p.kind == "soul").size()]
			print("%s: %s%s" % [kind, counts[kind], detail])
		var registries := 0
		for kind: String in Definitions.REGISTRY_KINDS:
			if not result.db.registries.get(kind, {}).is_empty(): registries += 1
		var rules := 0
		for rule: String in Definitions.RULE_FILES:
			if packs.any(func(pack: Dictionary) -> bool: return pack.files.has("rules/%s.json" % rule)): rules += 1
		print("registries: %s/7" % registries)
		print("rules: %s/%s" % [rules, Definitions.RULE_FILES.size()])
	for warning: Dictionary in result.warnings: print("WARNING [%s] %s %s %s" % [warning.get("ruleId", "content-load"), warning.file, warning.path, warning.message])
	for error: Dictionary in errors: print("ERROR [%s] %s %s %s" % [error.get("ruleId", "content-load"), error.file, error.path, error.message])
	print("FAIL %s errors" % errors.size() if not errors.is_empty() else "OK 0 errors, %s warnings" % result.warnings.size())
	return 1 if not errors.is_empty() else 0
