extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const Page = preload("res://scenes/battle/page.tscn")
const Reaper = preload("res://game/ui/shared/job_reaper.gd")

static func run(t: Variant, db: Variant, tree: SceneTree) -> void:
	var fixture: Variant = Fixture.controller(t, db)
	if fixture == null: return
	var session: Variant = fixture.session.inner
	fixture.close()
	fixture = null
	var page: Variant = Page.instantiate()
	page.configure({"session": session, "title": "原斷言接縫"})
	tree.root.add_child(page)
	await tree.process_frame
	await tree.process_frame
	page._timer.stop()
	t.begin("scene/load-fixed-commands")
	t.ok(page.grid.is_visible_in_tree(), "actual grid is visible")
	t.ok(page.grid.cells.size() > 0, "actual grid has viewport data")
	t.eq(page.last_snapshot.round, 1, "initial round displayed")
	for id: String in ["move", "standby", "defer", "end", "eject", "retreat", "skip"]:
		t.ok(page.buttons.has(id) and page.buttons[id].is_visible_in_tree(), "fixed native command " + id)
	t.ok(page.buttons.end.text.contains("E"), "end button displays E binding")
	t.ok(not page.inspect.text.is_empty(), "actual cursor inspect text")
	t.end()
	t.begin("scene/button-and-input-route")
	page.buttons.move.pressed.emit()
	t.eq(page.controller.mode.kind, "move", "real Button routes beginMove")
	t.ok(page.handle_key(key(KEY_ESCAPE)), "Escape InputEvent consumed")
	t.eq(page.controller.mode.kind, "idle", "Escape InputEvent cancels")
	t.ok(page.handle_key(key(KEY_M)), "M InputEvent consumed")
	t.eq(page.controller.mode.kind, "move", "keymap routes M to controller")
	page.handle_key(key(KEY_ESCAPE))
	t.eq(page.handle_key(key(KEY_F12)), false, "unbound InputEvent not consumed")
	var input := LineEdit.new()
	page.add_child(input)
	input.grab_focus()
	var before: int = session.commands.size()
	t.eq(page.handle_key(key(KEY_E)), false, "input focus suppresses battle shortcuts")
	t.eq(session.commands.size(), before, "input E sends no command")
	input.release_focus()
	input.queue_free()
	t.end()
	t.begin("scene/confirm-cancel-real-buttons")
	var round_before: int = session.state.round
	var commands_before: int = session.commands.size()
	t.ok(page.handle_key(key(KEY_E)), "first E consumed")
	t.ok(page.last_snapshot.confirm != null, "first E creates unacted confirmation")
	t.eq(session.commands.size(), commands_before, "first E sends no end commands")
	t.ok(page.confirm_label.text.contains("未行動"), "confirmation text explains remaining units")
	t.ok(page.confirm_row.visible, "real confirmation buttons displayed")
	page.confirm_row.get_child(1).pressed.emit()
	t.eq(page.controller.confirmation, null, "real cancel button clears prompt")
	t.eq(session.commands.size(), commands_before, "cancel does not advance battle")
	page.handle_key(key(KEY_E))
	page.confirm_row.get_child(0).pressed.emit()
	t.eq(page.controller.confirmation, null, "real accept button clears prompt")
	t.ok(session.commands.size() > commands_before, "real accept submits formal end commands")
	page.handle_key(key(KEY_K))
	var deadline: int = Time.get_ticks_msec() + 20000
	while page.controller.busy() and Time.get_ticks_msec() < deadline:
		await tree.create_timer(0.01).timeout
	t.eq(page.controller.busy(), false, "K naturally settles asynchronous UI to human/outcome")
	t.eq(page.controller.error, "", "natural settle reports no internal error")
	t.ok(session.state.round > round_before or session.outcome() != null, "confirmed round advances naturally")
	t.ok(page.controller.presentation.log.size() > 0, "real event log advances")
	t.end()
	t.begin("scene/focus-scroll-and-hidden-input")
	page._show_details = true
	page._responsive()
	var target: Button = page.buttons.move
	if not target.disabled: target.grab_focus()
	var focused: Control = tree.root.gui_get_focus_owner()
	page.detail_scroll.scroll_vertical = 37
	var scroll_before: int = page.detail_scroll.scroll_vertical
	page.refresh()
	t.eq(tree.root.gui_get_focus_owner(), focused, "refresh preserves same native focus")
	t.eq(page.buttons.move, target, "refresh reuses command button")
	t.eq(page.detail_scroll.scroll_vertical, scroll_before, "refresh preserves sidebar scroll")
	page.hide()
	t.eq(page.handle_key(key(KEY_E)), false, "hidden battle never consumes keys")
	t.ok(page._timer.is_stopped(), "hidden battle stops timers")
	t.end()
	page.dispose()
	page.queue_free()
	await tree.process_frame
	await Reaper.ensure(tree).wait_until_drained()

static func key(code: int, shift: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.shift_pressed = shift
	event.pressed = true
	return event
