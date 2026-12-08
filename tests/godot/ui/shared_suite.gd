extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
const Grid = preload("res://game/ui/shared/grid.gd")
const Palette = preload("res://game/ui/shared/theme.gd")
const Shell = preload("res://game/ui/shell.gd")
const PreferencesSpec = preload("res://tests/godot/ui/preferences_spec.gd")
const GridInput = preload("res://tests/godot/ui/grid_input_spec.gd")

var t := Support.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	PreferencesSpec.run(t)
	var theme: Theme = Palette.create_theme()
	t.eq(theme.default_font_size, 18, "body text starts at 18")
	t.ok(theme.get_stylebox("focus", "Button") != null, "keyboard focus style")
	var grid := Grid.new()
	root.add_child(grid)
	grid.size = Vector2(480, 400)
	grid.set_map(Vector2i(160, 160), [{"x": 0, "y": 0, "terrain": {"name": "崎嶇岩地與長中文地形說明", "glyph": "岩"}}])
	await process_frame
	t.eq(grid.get_child_count(), 0, "large map never creates cell controls")
	t.ok(grid.visible_rect().size.x * grid.visible_rect().size.y < 200, "only visible cells drawn")
	grid.pan_to(Vector2i(999, 999))
	t.ok(grid.origin.x < 160 and grid.origin.y < 160, "pan clamps far edge")
	grid.pan_to(Vector2i(-99, -99))
	t.eq(grid.origin, Vector2i.ZERO, "pan clamps near edge")
	grid.zoom(999)
	t.eq(grid.tile_size, 96, "zoom upper bound")
	grid.zoom(-999)
	t.eq(grid.tile_size, 12, "zoom lower bound")
	grid.tile_size = 28
	var selected: Array = []
	grid.cell_pressed.connect(func(cell: Vector2i) -> void: selected.append(cell))
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.position = Vector2(30, 30)
	down.pressed = true
	grid._gui_input(down)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	grid._gui_input(up)
	t.eq(selected, [Vector2i(1, 1)], "actual mouse event routes cell")
	GridInput.run(t, grid)
	grid.queue_free()
	# 不載入正式page的shell契約測試，頁面各自另以正式內容驗。
	var shell := Shell.new()
	for name: String in ["battle", "ops", "wiki"]:
		var page := Control.new()
		shell.pages[name] = page
		shell.add_child(page)
	root.add_child(shell)
	await process_frame
	var font: Font = shell.get_theme_default_font()
	var missing: String = ""
	for character: String in "地月機甲戰爭艦隊營運百科選擇確認取消預覽部位損毀駕駛蝕域裂縫":
		if not font.has_char(character.unicode_at(0)):
			missing += character
	print("FONT_GLYPHS missing=", missing, " font=", font.get_font_name())
	t.eq(missing, "", "default fallback contains project Traditional Chinese glyphs")
	var shaped := TextLine.new()
	shaped.add_string("地月機甲戰爭艦隊營運百科", font, 18)
	var glyphs: Array = TextServerManager.get_primary_interface().shaped_text_get_glyphs(shaped.get_rid())
	t.ok(not glyphs.is_empty(), "Traditional Chinese text shapes glyphs")
	var missing_glyphs: int = 0
	for glyph: Dictionary in glyphs:
		if int(glyph.get("index", 0)) == 0:
			missing_glyphs += 1
	print("FONT_SHAPING glyphs=", glyphs.size(), " zero_indices=", missing_glyphs)
	t.eq(missing_glyphs, 0, "Traditional Chinese shaped glyph indices nonzero")
	var corpus: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/godot/oracles/ui/font-characters.json"))
	var missing_corpus: String = ""
	for character: String in str(corpus.characters):
		if not font.has_char(character.unicode_at(0)):
			missing_corpus += character
	print("FONT_CORPUS count=", str(corpus.characters).length(), " missing=", missing_corpus)
	t.eq(missing_corpus, "", "actual content CJK corpus has glyphs")
	for width: int in [1280, 960, 360]:
		shell.size = Vector2(width, 800)
		await process_frame
		t.ok(shell._host.size.x <= width, "shell layout width %s" % width)
	shell.navigate({"page": "ops"})
	var saved: Control = shell.pages.ops
	shell.navigate({"page": "wiki"})
	shell.go_back()
	t.eq(shell.pages.ops, saved, "navigation retains page identity")
	t.ok(saved.visible, "back restores page")
	t.eq(shell.pages.wiki.process_mode, Node.PROCESS_MODE_DISABLED, "hidden page processing disabled")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_F1
	t.ok(shell.route_key(key), "shell dispatches real F1 event")
	t.eq(shell.current_page, "wiki", "F1 opens wiki")
	shell.route_key(key)
	t.eq(shell.current_page, "battle", "F1 returns battle")
	var opened: Array = []
	shell.external_opener = func(url: String) -> bool:
		opened.append(url)
		return true
	shell.navigate({"page": "external", "url": "https://example.invalid/wiki"})
	t.eq(opened, ["https://example.invalid/wiki"], "user external link uses injected platform opener")
	t.eq(shell.current_page, "battle", "external link retains current page")
	t.eq(shell.open_external("javascript:alert(1)"), false, "non-web external URI rejected")
	t.eq(shell.open_external("https://example.invalid/\ncommand"), false, "control characters in URI rejected")
	shell.queue_free()
	await process_frame
	print("RESULT %s passed %s failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
