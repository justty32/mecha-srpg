extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
const SUITES: Array[String] = [
	"res://tests/godot/core/basic/suite.gd",
	"res://tests/godot/core/canonical/suite.gd",
	"res://tests/godot/core/js_json/suite.gd",
	"res://tests/godot/core/number_text.gd",
	"res://tests/godot/core/js_value.gd",
	"res://tests/godot/core/collation/suite.gd",
	"res://tests/godot/content/suite.gd",
]

func _initialize() -> void:
	var t = Support.new()
	var local: String = OS.get_environment("MECHA_GODOT_RUNTIME")
	var user_path: String = OS.get_user_data_dir().replace("\\", "/").simplify_path()
	t.ok(not local.is_empty() and user_path.to_lower().begins_with(local.to_lower() + "/"), "repo-local user data")
	print("USER_DATA ", user_path)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if "--self-test-fail" in args:
		t.eq(1, 2, "intentional runner failure")
	elif "--self-test" in args:
		t.eq(2 + 2, 4, "runner self test")
	else:
		var paths: Array[String] = []
		for arg: String in args:
			if arg.begins_with("res://"):
				paths.append(arg)
		if paths.is_empty():
			paths = SUITES.duplicate()
		for path: String in paths:
			print("SUITE ", path)
			var suite: Variant = load(path)
			if not suite is GDScript or not suite.can_instantiate() or not suite.has_method("run"):
				t.ok(false, "suite loads: " + path)
				continue
			t.eq(suite.run(t), true, "suite completed: " + path)
	print("RESULT %d passed, %d failed" % [t.passed, t.failed])
	quit(1 if t.failed > 0 else 0)
