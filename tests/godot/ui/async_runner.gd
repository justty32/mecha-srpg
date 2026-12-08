extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
const Content = preload("res://tests/godot/sim/async/fixture_content.gd")
const Native = preload("res://game/sim/session.gd")
const Page = preload("res://game/ui/battle/page.gd")
const Shell = preload("res://game/ui/shell.gd")
const Reaper = preload("res://game/ui/shared/job_reaper.gd")
var t := Support.new()
var drained_callback: bool = false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var loaded: Dictionary = Content.load_boundary_content()
	t.eq(loaded.errors, [], "UI async uses official content loader")
	if loaded.db == null:
		_finish()
		return
	var setup := {"id": "ui-async-fixture", "map": {"width": 3, "height": 2, "fill": "terrain/plain", "exits": []}, "units": [
		{"id": "p", "owner": "player", "frame": "frame/hound-mk2", "crew": "remote", "pos": {"x": 0, "y": 0}},
		{"id": "e", "owner": "enemy", "frame": "frame/hound-mk2", "crew": "remote", "pos": {"x": 2, "y": 1}}], "objectives": [], "maxRounds": 2}
	var created: Dictionary = Native.create_session({"db": loaded.db, "sim": {"setup": setup, "slotProfiles": {"player": {"policy": "tactical"}, "enemy": {"policy": "tactical"}}, "unitPolicies": {}}, "seed": 1, "human": []})
	t.ok(created.ok, "UI native session created")
	if not created.ok:
		_finish()
		return
	var native: Variant = created.value
	var page := Page.new()
	page.configure({"session": native, "db": loaded.db, "spectate": true})
	root.add_child(page)
	await process_frame
	page._timer.stop()
	page._action({"type": "step"})
	page._action({"type": "step"})
	t.ok(page.ai_flow.job != null, "real page starts background planning")
	var skip := InputEventKey.new()
	skip.pressed = true
	skip.keycode = KEY_ESCAPE
	t.ok(page.handle_key(skip), "planning page routes native Escape event")
	t.eq(page.ai_flow.skip_requests, 1, "planning skip remains responsive without synchronous loop")
	var frames: int = 0
	while page.ai_flow.job != null and frames < 1800:
		frames += 1
		await process_frame
	t.ok(frames > 0, "UI frames advance during native planning")
	t.ok(page.ai_flow.last_metrics.get("accepted", false), "real page accepts completed plan")
	t.ok(native.commands.size() > 0, "real controller replays accepted command")
	page._timer.stop()
	page.dispose()
	t.ok(not native._async.closed, "borrowed native session survives view dispose")
	page.queue_free()
	await process_frame
	await Reaper.ensure(self).wait_until_drained()
	native.close()
	t.eq(Reaper.ensure(self).pending_count(), 0, "UI canceled jobs safely joined")
	await _cancel_on_hide(loaded.db, setup)
	_finish()

func _cancel_on_hide(db: Variant, setup: Dictionary) -> void:
	var made: Dictionary = Native.create_session({"db": db, "sim": {"setup": setup, "slotProfiles": {"player": {"policy": "tactical"}, "enemy": {"policy": "tactical"}}, "unitPolicies": {}}, "seed": 2, "human": []})
	t.ok(made.ok, "cancellation native session created")
	if not made.ok: return
	var native: Variant = made.value
	var page := Page.new()
	page.configure({"session": native, "db": db, "spectate": true})
	root.add_child(page)
	await process_frame
	page._timer.stop()
	page._action({"type": "step"})
	page._action({"type": "step"})
	var job: Variant = page.ai_flow.job
	t.ok(job != null, "second page has real job before hide")
	var before: Array = native.commands.duplicate(true)
	page.hide()
	page.process_mode = Node.PROCESS_MODE_DISABLED
	t.eq(page.ai_flow.job, null, "hide releases page ownership to reaper")
	page.dispose()
	page.queue_free()
	var reaper: Variant = Reaper.ensure(self)
	reaper.request_shutdown(func() -> void: drained_callback = true)
	await reaper.wait_until_drained()
	await process_frame
	t.ok(job != null and job.is_done(), "hidden page job finishes and joins safely")
	t.ok(drained_callback, "shutdown callback waits for reaper drain")
	t.eq(native.commands, before, "cancelled worker does not mutate host commands")
	t.ok(not native._async.closed, "hidden borrowed session remains usable")
	native.close()

func _finish() -> void:
	print("RESULT %s passed %s failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
