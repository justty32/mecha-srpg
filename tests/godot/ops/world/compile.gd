extends SceneTree
const Support = preload("res://tests/godot/test_support.gd")
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const Undefined = preload("res://game/core/undefined.gd")

func _initialize() -> void:
	var t := Support.new()
	var scripts: Array = []
	t.ok(F.undefined_field({}, "x"), "source undefined accepts missing field")
	t.ok(F.undefined_field({"x": Undefined.value()}, "x"), "source undefined accepts own undefined")
	t.eq(F.undefined_field({"x": null}, "x"), false, "source undefined rejects null")
	for value: Variant in [false, 0, 0.0, NAN, "", null, Undefined.value()]:
		t.eq(F.truthy(value), false, "source falsey primitive " + str(typeof(value)))
	for value: Variant in [true, 1, -1.5, INF, "0", [], {}]:
		t.eq(F.truthy(value), true, "source truthy primitive or container " + str(typeof(value)))
	var bits := PackedByteArray(); bits.resize(8); bits.encode_u32(4, 0x80000000)
	var negative_zero: float = bits.decode_double(0)
	bits.encode_double(0, negative_zero)
	t.eq(bits.decode_u32(4), 0x80000000, "truthiness negative zero fixture preserves sign")
	t.eq(F.truthy(negative_zero), false, "source negative zero is falsey")
	var root: String = "res://tests/godot/ops/world"
	var directory := DirAccess.open(root)
	t.ok(directory != null, "world tests directory exists")
	if directory != null:
		var names: PackedStringArray = directory.get_files(); names.sort()
		for name: String in names:
			if not name.ends_with(".gd") or name == "compile.gd": continue
			var path: String = root.path_join(name)
			print("OPS_WORLD_TEST_COMPILE ", path)
			var script: Variant = load(path)
			t.ok(script is GDScript and script.can_instantiate(), "world test compiles " + path)
			scripts.append(script)
	print("RESULT world test compile passed=%s failed=%s" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
