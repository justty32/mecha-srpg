extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")


func _initialize() -> void:
	var t := Support.new()
	var suite: Variant = load("res://tests/godot/sim/suite.gd")
	var complete: Variant = false
	if suite is GDScript and suite.can_instantiate():
		complete = suite.run(t, Array(OS.get_cmdline_user_args()))
	t.eq(complete, true, "sim suite completed")
	print("RESULT sim %d passed %d failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
