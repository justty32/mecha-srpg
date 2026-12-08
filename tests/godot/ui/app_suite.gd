extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
var t := Support.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	t.ok(packed != null, "real application scene loads")
	if packed == null:
		_finish()
		return
	var shell: Variant = packed.instantiate()
	shell.context = {"seed": 3, "spectate": false, "scenario": "scenario/playable-battlefield"}
	root.add_child(shell)
	shell.size = Vector2(1280, 800)
	await process_frame
	var battle: Variant = shell.pages.get("battle")
	t.ok(battle != null and battle.get("controller") != null, "main scene has formal battle controller")
	if battle == null or battle.get("controller") == null:
		shell.queue_free()
		await process_frame
		_finish()
		return
	var session: Variant = battle.controller.session.inner
	var round_before: Variant = session.state.round
	shell._nav.wiki.pressed.emit()
	await process_frame
	t.eq(shell.current_page, "wiki", "real navigation Button opens wiki")
	var wiki: Variant = shell.pages.get("wiki")
	t.ok(wiki != null and wiki.get("index") != null, "formal wiki mounted")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_F1
	shell.route_key(key)
	await process_frame
	t.eq(shell.pages.battle.controller.session.inner, session, "F1 returns same battle session")
	t.eq(session.state.round, round_before, "navigation does not advance hidden battle")
	shell._nav.ops.pressed.emit()
	await process_frame
	var ops: Variant = shell.pages.get("ops")
	t.ok(ops != null and ops.get("controller") != null, "real navigation mounts formal campaign")
	if ops != null and ops.get("controller") != null:
		var campaign: Variant = ops.controller
		var before: Dictionary = campaign.state()
		shell._nav.battle.pressed.emit()
		shell._nav.ops.pressed.emit()
		await process_frame
		t.eq(shell.pages.ops.controller, campaign, "campaign controller retained across navigation")
		t.eq(campaign.state(), before, "navigation preserves complete campaign state")
	for width: int in [1280, 960, 360]:
		shell.size = Vector2(width, 800)
		for page: String in ["battle", "ops", "wiki"]:
			shell.navigate({"page": page})
			await process_frame
			await process_frame
			var current: Control = shell.pages[page]
			t.ok(current.size.x <= width, "%s layout at %s" % [page, width])
			var overflowing: Array = []
			_bounds(current, current.get_global_rect(), overflowing)
			t.eq(overflowing, [], "%s interactive controls fit width %s" % [page, width])
	shell.queue_free()
	await process_frame
	_finish()

func _bounds(node: Node, page: Rect2, errors: Array) -> void:
	if node is Button and node.is_visible_in_tree():
		var rect: Rect2 = node.get_global_rect()
		if rect.end.y > page.position.y and rect.position.y < page.end.y and (rect.position.x < page.position.x - 1 or rect.end.x > page.end.x + 1):
			errors.append(str(node.name) + ":" + str(rect))
	for child: Node in node.get_children():
		_bounds(child, page, errors)

func _finish() -> void:
	print("RESULT %s passed %s failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
