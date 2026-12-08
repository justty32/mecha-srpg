extends SceneTree

const Support = preload("res://tests/godot/ui/battle/parity/support.gd")
var t := Support.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var selected: PackedStringArray = OS.get_cmdline_user_args()
	if "self-red" in selected or "self-green" in selected:
		t.begin("runner/self")
		t.eq(1, 2 if "self-red" in selected else 1, "runner deliberately discriminates")
		t.end()
		_finish()
		return
	if selected.size() == 1 and selected[0] in ["boundary", "preferences"]:
		load("res://tests/godot/ui/battle/parity/" + selected[0] + ".gd").run(t, null)
		_finish()
		return
	print("PARITY BEGIN content")
	var files: Variant = load("res://game/platform/content_files.gd")
	var loaded: Dictionary = files.load_content_dirs(["res://content/base"])
	t.eq(loaded.get("errors", []), [], "formal base content load")
	var db: Variant = loaded.get("db")
	if db == null:
		_finish()
		return
	print("PARITY END content")
	for group: String in selected:
		var path: String = "res://tests/godot/ui/battle/parity/" + group + ".gd"
		if not FileAccess.file_exists(path):
			t.ok(false, "unknown group " + group)
			continue
		var suite: Variant = load(path)
		if suite == null or not suite.can_instantiate():
			t.ok(false, "group compiles: " + group)
			continue
		print("PARITY BEGIN ", group)
		if group in ["scene", "grid", "settings", "render_controls"]: await suite.run(t, db, self)
		else: suite.run(t, db)
		print("PARITY END ", group)
	_finish()

func _finish() -> void:
	print("RESULT ", t.passed, " passed, ", t.failed, " failed")
	quit(1 if t.failed > 0 else 0)
