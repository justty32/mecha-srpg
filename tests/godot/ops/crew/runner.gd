extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")

func _initialize() -> void:
	var t: RefCounted = Support.new()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var areas: Array = []
	var retained_scripts: Array = []
	for area: String in args:
		if ["crew", "contracts", "war"].has(area): areas.append(area)
	if areas.is_empty(): areas = ["crew", "contracts", "war"]
	for path: String in ["crew/source_assertions", "crew/debt_assertions", "crew/beast_assertions", "crew/cockpit_assertions", "contracts/source_assertions", "war/source_assertions", "war/rnd_assertions", "war/merc_assertions"]:
		print("SERVICES_LOAD ", path)
		var assertions: Variant = load("res://tests/godot/ops/" + path + ".gd")
		retained_scripts.append(assertions)
		t.ok(assertions != null and assertions.can_instantiate(), "source assertion script compiles " + path)
	for area: String in areas:
		print("SERVICES_RUN ", area)
		var script: Variant = load("res://tests/godot/ops/" + area + ("/native_cases.gd" if args.has("--native-only") else "/suite.gd"))
		retained_scripts.append(script)
		if script == null or not script.can_instantiate() or not script.has_method("run"):
			t.ok(false, area + " suite loads with run method")
			continue
		if script.run(t) != true: t.ok(false, area + " suite completed")
	print("RESULT services passed=%s failed=%s" % [t.passed, t.failed])
	quit(1 if t.failed > 0 else 0)
