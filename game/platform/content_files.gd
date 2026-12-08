extends RefCounted

const Loader = preload("res://game/content/loader.gd")
const Values = preload("res://game/content/value.gd")
const JsonNumbers = preload("res://game/content/json_numbers.gd")

const SCHEMA_PATH := "res://schemas/content.schema.json"
# 先驗 JSON 文法，維持 Node 拒收尾逗號與未跳脫控制字元的行為。
const STRICT_JSON := r"""(?x) \A (?&ws) (?&value) (?&ws) \z
(?(DEFINE)
	(?<ws> [\x20\x09\x0a\x0d]*+ )
	(?<string> " (?: [^"\\\x00-\x1f]++ | \\ (?: ["\\/bfnrt] | u(?&unicode) ) )*+ " )
	(?<unicode> (?![dD][89a-fA-F])[0-9a-fA-F]{4} | [dD][89abAB][0-9a-fA-F]{2} \\u[dD][c-fC-F][0-9a-fA-F]{2} )
	(?<number> -? (?: 0 | [1-9][0-9]*+ ) (?: \.[0-9]++ )? (?: [eE][+-]?[0-9]++ )? )
	(?<array> \[ (?&ws) (?: (?&value) (?&ws) (?: , (?&ws) (?&value) (?&ws) )*+ )? \] )
	(?<pair> (?&string) (?&ws) : (?&ws) (?&value) (?&ws) )
	(?<object> \{ (?&ws) (?: (?&pair) (?: , (?&ws) (?&pair) )*+ )? \} )
	(?<value> (?&string) | (?&number) | (?&array) | (?&object) | true | false | null )
)
"""


static func _grammar() -> RegEx:
	return RegEx.create_from_string(STRICT_JSON)


static func read_json(path: String) -> Dictionary:
	return _read_json(path, _grammar())


static func parse_json(source: String) -> Dictionary:
	return _parse_json(source, _grammar())


static func _read_json(path: String, grammar: RegEx) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": error_string(FileAccess.get_open_error())}
	var source := file.get_as_text()
	file.close()
	return _parse_json(source, grammar)


static func _parse_json(source: String, grammar: RegEx) -> Dictionary:
	if grammar.search(source) == null:
		return {"ok": false, "error": "SyntaxError: invalid JSON"}
	# Godot String 無法保留 U+0000，不能讓合法 JSON 靜默換成 U+FFFD。
	# 先走過完整跳脫單位；\\u0000 的字面反斜線不會被誤判。
	var cursor := 0
	while cursor < source.length():
		cursor = source.find("\\", cursor)
		if cursor < 0:
			break
		if source.substr(cursor, 6) == "\\u0000":
			return {"ok": false, "error": "Unsupported Unicode: U+0000 cannot be represented by Godot String"}
		cursor += 6 if source[cursor + 1] == "u" else 2
	var parser := JSON.new()
	if parser.parse(source) != OK:
		return {"ok": false, "error": "SyntaxError: %s (line %d)" % [parser.get_error_message(), parser.get_error_line()]}
	return JsonNumbers.restore(source, parser)


static func read_schema_defs() -> Dictionary:
	var result := read_json(SCHEMA_PATH)
	if result.ok:
		if result.value is Dictionary and result.value.get("$defs") is Dictionary:
			return {"defs": result.value["$defs"], "errors": []}
		result = {"error": "schema must contain a $defs dictionary"}
	return {"defs": {}, "errors": [{"file": SCHEMA_PATH, "path": "$", "message": result.error}]}


static func read_pack_dir(root: String) -> Dictionary:
	var pack := {"root": root, "files": {}, "errors": []}
	_read_dir(pack, "", _grammar())
	return pack


static func _read_dir(pack: Dictionary, relative: String, grammar: RegEx) -> void:
	var absolute: String = pack.root if relative.is_empty() else pack.root.path_join(relative)
	var dir := DirAccess.open(absolute)
	if dir == null:
		Values.issue(pack.errors, absolute, "$", error_string(DirAccess.get_open_error()))
		return
	dir.include_hidden = true
	dir.include_navigational = false
	var directories := dir.get_directories()
	var files := dir.get_files()
	var entries := directories + files
	entries.sort()
	for entry in entries:
		if dir.is_link(entry):
			continue
		var name := entry if relative.is_empty() else relative.path_join(entry)
		if entry in directories:
			_read_dir(pack, name, grammar)
		elif entry.ends_with(".json"):
			var result := _read_json(pack.root.path_join(name), grammar)
			if result.ok:
				pack.files[name] = result.value
			else:
				Values.issue(pack.errors, "%s/%s" % [pack.root, name], "$", result.error)


static func load_content_dirs(dirs: Array) -> Dictionary:
	var packs: Array = []
	var read_errors: Array = []
	var schema := read_schema_defs()
	for root in dirs:
		var pack := read_pack_dir(root)
		packs.append(pack)
		read_errors.append_array(pack.errors)
	var result := Loader.load_packs(packs if schema.errors.is_empty() else [], schema.defs)
	result.errors = schema.errors + read_errors + result.errors
	return result
