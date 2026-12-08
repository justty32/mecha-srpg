extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
const Keys = preload("res://game/ui/battle/keys.gd")
const KeySpec = preload("res://tests/godot/ui/battle/key_spec.gd")
const TextSpec = preload("res://tests/godot/ui/battle/text_spec.gd")
var Files: Variant
var Loader: Variant
var Controller: Variant
var Page: Variant
var Contracts: Variant
var PresenceSpec: Variant

var t := Support.new()

func _initialize() -> void:
	print("BATTLE_UI BEGIN initialize")
	call_deferred("_run")

func _run() -> void:
	KeySpec.run(t)
	print("BATTLE_UI BEGIN dynamic content graph load")
	Files = load("res://game/platform/content_files.gd")
	Loader = load("res://game/content/loader.gd")
	print("BATTLE_UI END content graph BEGIN controller graph load")
	Controller = load("res://game/ui/battle/controller.gd")
	if Controller == null or not Controller.can_instantiate():
		t.ok(false, "controller graph compiles")
		_finish()
		return
	print("BATTLE_UI END controller graph BEGIN page graph load")
	Page = load("res://scenes/battle/page.tscn")
	Contracts = load("res://tests/godot/ui/battle/contracts.gd")
	PresenceSpec = load("res://tests/godot/ui/battle/presence_spec.gd")
	print("BATTLE_UI END all graph load")
	if Page == null or Contracts == null or PresenceSpec == null or not Contracts.can_instantiate() or not PresenceSpec.can_instantiate():
		t.ok(false, "scene and contract graph compile")
		_finish()
		return
	print("BATTLE_UI BEGIN content")
	var schemas: Dictionary = Files.read_schema_defs()
	var pack: Dictionary = Files.read_pack_dir("content/base")
	t.eq(schemas.errors + pack.errors, [], "battle UI content files")
	var loaded: Dictionary = Loader.load_packs([pack], schemas.defs)
	print("BATTLE_UI END content")
	t.eq(loaded.errors, [], "battle UI content validation")
	if loaded.db == null or not loaded.errors.is_empty():
		_finish()
		return
	if "presence" in OS.get_cmdline_user_args():
		await PresenceSpec.run(t, loaded.db, self)
		_finish()
		return
	var reply: Dictionary = Controller.create({"db": loaded.db, "scenario": "scenario/playable-battlefield", "seed": 1})
	print("BATTLE_UI END controller create")
	t.ok(reply.ok, "formal session controller created")
	if not reply.ok:
		_finish()
		return
	var c: Variant = reply.value
	TextSpec.run(t, loaded.db, c.session.state)
	var initial: Dictionary = c.snapshot()
	t.eq(initial.error, "", "snapshot has no internal error")
	t.ok(initial.cells.size() <= 1000, "only viewport cells")
	t.ok(initial.commands.any(func(o: Dictionary) -> bool: return o.id == "move"), "fixed command catalog")
	t.ok(not initial.mission.objectives.is_empty(), "runtime mission")
	var before: String = str(c.session.state)
	var rng_before: Dictionary = c.session.state.rng.duplicate(true)
	c.snapshot()
	t.eq(str(c.session.state), before, "snapshot pure state")
	t.eq(c.session.state.rng, rng_before, "preview does not consume RNG")
	if c.busy(): c.dispatch({"type": "skip"})
	var human: Dictionary = c.snapshot()
	t.ok(human.playerTurn, "skip reaches human")
	var reach: Dictionary = c.reachable()
	t.ok(not reach.is_empty(), "formal reachable")
	if not reach.is_empty():
		var key: String = reach.keys()[0]
		var point: PackedStringArray = key.split(",")
		var actor: String = c.session.actor()
		var moved: Dictionary = c.dispatch({"type": "clickCell", "x": int(point[0]), "y": int(point[1])})
		t.eq(c.session.state.units[actor].pos, {"x": int(point[0]), "y": int(point[1])}, "idle click submits formal move")
		t.ok(moved.quickMenu != null or not moved.playerTurn, "after action menu or exhausted turn")
		c.dispatch({"type": "beginMove"})
		c.dispatch({"type": "cancel"})
		t.eq(c.mode.kind, "idle", "cancel exits move")
	var e := InputEventKey.new()
	e.keycode = KEY_E
	e.pressed = true
	t.eq(Keys.resolve(e), {"type": "endTurn"}, "E mapping")
	var unknown := InputEventKey.new()
	unknown.keycode = KEY_F12
	unknown.pressed = true
	t.eq(Keys.resolve(unknown), {}, "unbound key rejected")
	c.close()
	Contracts.run(t, loaded.db)
	await PresenceSpec.run(t, loaded.db, self)
	print("BATTLE_UI END contracts")
	var page: Variant = Page.instantiate()
	print("BATTLE_UI BEGIN scene")
	page.configure({"db": loaded.db, "scenario": "scenario/playable-battlefield", "seed": 1})
	root.add_child(page)
	page.size = Vector2(1280, 800)
	await process_frame
	print("BATTLE_UI END first scene frame")
	page._timer.stop()
	page.refresh()
	t.ok(page.buttons.has("move"), "real scene command buttons")
	var move_button: Button = page.buttons.move
	t.ok(move_button.custom_minimum_size.y >= 44, "44px command hit area")
	move_button.grab_focus()
	var focus_before: Control = root.gui_get_focus_owner()
	page.refresh()
	t.eq(root.gui_get_focus_owner(), focus_before, "refresh preserves focus")
	var identity: Button = page.buttons.move
	page.refresh()
	t.eq(page.buttons.move, identity, "refresh reuses button")
	page.size = Vector2(960, 800)
	page._responsive()
	t.ok(page.detail_toggle.visible and not page.detail_scroll.visible, "960 detail drawer")
	page.size = Vector2(360, 800)
	page._toggle_details()
	t.ok(page.detail_scroll.visible and not page.board_column.visible, "narrow detail tab")
	page._toggle_details()
	var before_mode: String = page.controller.mode.kind
	if not move_button.disabled:
		move_button.pressed.emit()
		t.eq(page.controller.mode.kind, "move", "real Button signal routes")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	t.ok(page.handle_key(escape), "real InputEvent consumed")
	t.eq(page.controller.mode.kind, "idle", "InputEvent cancels")
	page.hide()
	t.eq(page.handle_key(e), false, "hidden page ignores input")
	t.ok(page._timer.is_stopped(), "hidden page stops animation timer")
	page.queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	print("RESULT ", t.passed, " passed, ", t.failed, " failed")
	quit(1 if t.failed > 0 else 0)
