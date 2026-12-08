extends RefCounted

const FileBoundaries = preload("res://tests/godot/content/file_boundaries.gd")
const NumberParsing = preload("res://tests/godot/content/number_parsing_suite.gd")
const ContentClone = preload("res://tests/godot/content/content_clone_spec.gd")
const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/content/loader.gd")
const Schema = preload("res://game/content/schema.gd")
const Lint = preload("res://game/content/lint.gd")
const Registry = preload("res://game/content/registry.gd")
const ContentDB = preload("res://game/content/content_db.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Ids = preload("res://game/core/ids.gd")


static func run(t) -> bool:
	print("CONTENT_SUITE reading schema and base")
	var schema := Files.read_schema_defs()
	t.eq(schema.errors, [], "schema file parses")
	if not schema.errors.is_empty():
		return false
	var base := Files.read_pack_dir("res://content/base")
	t.eq(base.errors, [], "base directory reads and parses")
	if not base.errors.is_empty():
		return false
	base.root = "content/base"
	var vectors := Files.read_json("res://tests/godot/content/vectors.json")
	t.ok(vectors.ok, "content oracle parsed")
	if not vectors.ok:
		return false
	var args := Array(OS.get_cmdline_user_args())
	if not "--content-skip-base" in args:
		print("CONTENT_SUITE comparing complete base")
		t.ok(_check_base(t, base, schema.defs, vectors.value.base), "complete base comparison finished")
		print("CONTENT_SUITE complete base compared")
	t.ok(vectors.value.cases.size() > 64, "legacy oracle covers parameterized positive and negative inputs")
	var bounds := _case_bounds(args, vectors.value.cases.size())
	t.ok(not bounds.is_empty(), "valid content case slice")
	if bounds.is_empty():
		return false
	print("CONTENT_SELECTION start=", bounds[0], " stop=", bounds[1], " total=", vectors.value.cases.size())
	for index in range(bounds[0], bounds[1]):
		var entry: Dictionary = vectors.value.cases[index]
		var started := Time.get_ticks_usec()
		var failures: int = t.failed
		print("CONTENT_CASE BEGIN index=", index, " ", entry.label)
		t.ok(_check_case(t, entry, base, schema.defs), "case completed: " + entry.label)
		print("CONTENT_CASE END index=", index, " failed=", t.failed - failures, " elapsed_us=", Time.get_ticks_usec() - started)
	print("CONTENT_FOOTER begin")
	t.ok(_check_immutable(t, schema.defs), "immutable DB checks completed")
	t.ok(not Files.read_json("res://tests/godot/content/trailing-comma.txt").ok, "malformed JSON is rejected")
	t.ok(not Files.read_json("res://tests/godot/content/nonexistent.json").ok, "missing JSON is reported")
	t.ok(FileBoundaries.run(t), "JSON file boundary checks completed")
	t.ok(NumberParsing.run(t), "exact JSON number parsing checks completed")
	t.ok(ContentClone.run(t), "ContentDB and registry clone checks completed")
	print("CONTENT_FOOTER end")
	return true


static func _case_bounds(args: Array, total: int) -> Array:
	for arg: String in args:
		if arg.begins_with("--content-cases="):
			var limits := arg.trim_prefix("--content-cases=").split(":")
			if limits.size() != 2 or not limits[0].is_valid_int() or not limits[1].is_valid_int():
				return []
			var first := int(limits[0])
			var stop := int(limits[1])
			return [first, stop] if first >= 0 and first <= stop and stop <= total else []
	return [0, total]


static func _view(db: ContentDB) -> Dictionary:
	var defs: Dictionary = {}
	for kind in Ids.CONTENT_KINDS:
		defs[kind] = db.all(kind)
	return {"packs": db.packs, "registries": db.registries, "rules": db.rules, "defs": defs}


static func _check_hash(t, data: Variant, expected: String, label: String) -> void:
	var canonical := Canonical.canonical_json(data)
	t.ok(canonical.ok, label + " canonical" + (": " + canonical.error if not canonical.ok else ""))
	if canonical.ok:
		t.eq(Canonical.fnv1a64(canonical.value), expected, label + " hash")


static func _check_base(t, base: Dictionary, schema_defs: Dictionary, vectors: Dictionary) -> bool:
	t.eq(base.files.size(), int(vectors.fileCount), "complete base JSON inventory")
	var result := Loader.load_packs([base], schema_defs)
	t.eq(result.errors, [], "complete base loads")
	var db: ContentDB = result.db
	var counts := db.counts()
	t.eq(counts.keys(), vectors.counts.keys(), "all count keys")
	var view := _view(db)
	for section in view:
		_check_hash(t, view[section], vectors.hashes[section], "base " + section)
	for kind in Ids.CONTENT_KINDS:
		t.eq(counts[kind], int(vectors.counts[kind]), "base %s count" % kind)
		t.eq(db.ids(kind), vectors.ids[kind], "base %s ids" % kind)
		_check_hash(t, view.defs[kind], vectors.kindHashes[kind], "base " + kind)
	t.eq(db.get_def("frame", "base:frame/hound-mk2").bodyPlan, "base:bodyplan/biped-light", "normalized base reference")
	_check_hash(t, result.warnings, vectors.warningHash, "base load warnings")
	var lint := Lint.lint_content(db, [base], schema_defs, [], result.warnings.duplicate())
	t.eq(lint.errors, vectors.lintErrors, "base lint errors")
	_check_hash(t, lint.warnings, vectors.lintWarningHash, "base lint warnings")
	var from_dirs := Files.load_content_dirs(["content/base"])
	t.eq(from_dirs.errors, [], "public directory loading")
	t.eq(from_dirs.db.counts(), db.counts(), "public directory counts")
	return true


static func _materialize(packs: Array, base: Dictionary) -> Array:
	var result: Array = []
	for pack in packs:
		if not pack.get("fromBase", false):
			result.append(pack)
			continue
		var files: Dictionary = base.files.duplicate()
		files.merge(pack.changed, true)
		for name in pack.removed:
			files.erase(name)
		result.append({"root": pack.root, "files": files})
	return result


static func _check_case(t, entry: Dictionary, base: Dictionary, schema_defs: Dictionary) -> bool:
	var label: String = entry.label
	if entry.op == "schema":
		t.eq(Schema.validate_against(entry.name, entry.value, schema_defs), entry.errors, label)
		return true
	var packs := _materialize(entry.packs, base)
	var result := Loader.load_packs(packs, schema_defs)
	if entry.op == "lint":
		Lint.lint_content(result.db, packs, schema_defs, result.errors, result.warnings)
		t.eq(result.warnings, entry.warnings, label + " warnings")
	else:
		_check_hash(t, result.warnings, entry.warningHash, label + " warnings")
		if entry.dbHash != null:
			_check_hash(t, _view(result.db), entry.dbHash, label + " DB")
	t.eq(result.errors, entry.errors, label + " errors")
	return true


static func _check_immutable(t, schema_defs: Dictionary) -> bool:
	var base := {"root": "base", "files": {
		"pack.json": {"id": "base", "version": "1", "depends": []},
		"curves/test.json": {"id": "curve/test", "name": "original", "points": [10]},
		"registries/attrs.json": {"kind": "attrs", "entries": [{"id": "ev", "name": "Evasion", "role": "evasion"}]},
		"rules/constants.json": {"constants": {"start": 1}},
	}}
	var mod := {"root": "mod", "files": {
		"pack.json": {"id": "mod", "version": "1", "depends": ["base"]},
		"curves/test.json": {"id": "curve/test", "name": "modded", "points": [20]},
	}}
	var result := Loader.load_packs([mod, base], schema_defs)
	t.eq(result.errors, [], "base and mod load")
	var db: ContentDB = result.db
	t.eq(db.get_def("curve", "curve/test").name, "modded", "unqualified lookup prefers later packs")
	t.eq(db.get_def("curve", "base:curve/test").name, "original", "qualified lookup exact")
	t.eq(db.get_def("frame", "curve/test"), null, "mismatched kind is absent")
	t.eq(db.get_def("curve", "bad@"), null, "malformed ID is absent")
	t.eq(db.require_def("curve", "curve/test").value.name, "modded", "require successful result")
	var errors: Array = []
	var missing := db.require_def("curve", "curve/missing", errors)
	t.eq(missing, {"ok": false, "error": "missing curve: curve/missing"}, "require missing result")
	t.eq(errors, ["missing curve: curve/missing"], "optional require error collection")
	var original: Variant = db.get_def("curve", "base:curve/test")
	t.ok(is_same(original, db.get_def("curve", "base:curve/test")), "queries reuse immutable definitions")
	t.ok(original.is_read_only() and original.points.is_read_only(), "definitions recursively frozen")
	t.ok(db.packs.is_read_only() and db.packs[1].depends.is_read_only(), "pack metadata recursively frozen")
	t.ok(db.registries.is_read_only() and db.registries.attrs.ev.is_read_only(), "registries recursively frozen")
	t.ok(db.rules.is_read_only() and db.rules.constants.is_read_only(), "rules recursively frozen")
	t.eq(Registry.attr_by_role(db.registries, "evasion"), "ev", "registry find by role")
	t.eq(Registry.attr_by_role(db.registries, "initiative"), null, "absent attribute role")
	base.files["curves/test.json"].points[0] = 100
	base.files["pack.json"].version = "changed"
	base.files["registries/attrs.json"].entries[0].name = "changed"
	base.files["rules/constants.json"].constants.start = 5
	t.eq(original.points, [10], "caller input remains mutable and detached")
	t.eq(db.packs[0].version, "1", "pack metadata detached")
	t.eq(db.registries.attrs.ev.name, "Evasion", "registry input detached")
	t.eq(db.rules.constants.start, 1, "rules input detached")
	var output := db.all("curve")
	output.clear()
	t.eq(db.ids("curve"), ["base:curve/test", "mod:curve/test"], "mutating result list leaves DB intact")
	return true
