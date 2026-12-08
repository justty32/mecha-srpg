extends RefCounted
const Result = preload("res://game/core/result.gd")
const Files = preload("res://game/platform/content_files.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Generator = preload("res://game/ops/content/worldgen.gd")

static func _read_text(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return Result.failure("%s: %s" % [path, error_string(FileAccess.get_open_error())])
	var text := file.get_as_text(); file.close(); return Result.success(text)

static func generate_file(config_path: String, out: String) -> Dictionary:
	var loaded := Files.read_json(config_path)
	if not loaded.ok: return loaded
	var config: Dictionary = loaded.value; var root := config_path.get_base_dir()
	var terrain := _read_text(root.path_join(config.sketch).simplify_path())
	if not terrain.ok: return terrain
	var region: Variant = null
	if config.get("regionSketch"):
		var read := _read_text(root.path_join(config.regionSketch).simplify_path())
		if not read.ok: return read
		region = read.value
	var map := Generator.generate_map(config, terrain.value, region)
	if not map.ok: return map
	var pattern := RegEx.create_from_string("^map/[a-z0-9-]+$")
	if pattern.search(map.value.id) == null: return Result.failure("invalid map id")
	var encoded := JsJson.stringify(map.value, 2)
	if not encoded.ok: return encoded
	var text: String = encoded.value + "\n"
	if text.to_utf8_buffer().size() > 40 * 1024: return Result.failure("map exceeds 40 KB gate")
	var err := DirAccess.make_dir_recursive_absolute(out)
	if err != OK: return Result.failure(error_string(err))
	var path: String = out.path_join(map.value.id.substr(4) + ".json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return Result.failure(error_string(FileAccess.get_open_error()))
	file.store_string(text); file.close(); return Result.success(path)

static func main(args: Array) -> int:
	if args.size() == 2 and args[0] == "--check":
		if not DirAccess.dir_exists_absolute(args[1]): printerr("world directory does not exist"); return 1
		var errors: Array = Generator.check_world(args[1])
		for e in errors: printerr(e)
		print("worldgen --check: %s errors" % errors.size())
		return 0 if errors.is_empty() else 1
	if args.size() != 3 or args[1] != "--out": printerr("usage: worldgen.ts CONFIG --out MAPS | --check WORLD"); return 1
	var result := generate_file(args[0], args[2])
	if not result.ok: printerr(result.error); return 1
	print(result.value); return 0
