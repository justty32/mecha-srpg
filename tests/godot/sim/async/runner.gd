extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")


func _initialize() -> void:
	Engine.max_fps = 120
	print("SIM_ASYNC runner initialized ticks_us=", Time.get_ticks_usec())
	_run.call_deferred()


func _run() -> void:
	var t := Support.new()
	var local := OS.get_environment("MECHA_GODOT_RUNTIME").replace("\\", "/").simplify_path()
	var user_path := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	t.ok(not local.is_empty() and user_path.to_lower().begins_with(local.to_lower() + "/"), "repo-local user data")
	var began := Time.get_ticks_usec()
	print("SIM_ASYNC suite load begin ticks_us=", began)
	var suite: Variant = load("res://tests/godot/sim/async/suite.gd")
	if suite is GDScript and suite.can_instantiate():
		var instance: Variant = suite.new()
		print("SIM_ASYNC suite load end elapsed_us=", Time.get_ticks_usec() - began)
		if "compile" in OS.get_cmdline_user_args():
			t.ok(instance.has_method("run"), "async suite compiles")
		else:
			t.eq(await instance.run(self, t), true, "async suite returned after draining owned jobs")
	else:
		t.ok(false, "async suite loads")
	print("RESULT %d passed, %d failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
