extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
const Suite = preload("res://tests/godot/ops/collation/suite.gd")

func _initialize() -> void:
	var t: RefCounted = Support.new()
	if Suite.run(t) != true: t.ok(false, "ops collation suite completed")
	if OS.get_cmdline_user_args().has("--force-failure"): t.eq(1, 2, "intentional collation runner failure")
	print("RESULT ops collation passed=%s failed=%s" % [t.passed, t.failed])
	quit(1 if t.failed > 0 else 0)
