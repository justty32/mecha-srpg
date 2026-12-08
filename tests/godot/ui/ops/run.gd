extends SceneTree
var passed: int = 0
var failed: int = 0

func check(value: bool, message: String) -> void:
	if value: passed += 1
	else: failed += 1; printerr("FAIL "+message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var basic: bool = "basic" in OS.get_cmdline_user_args()
	print("OPS_STAGE compile")
	var files: PackedStringArray = DirAccess.get_files_at("res://game/ui/ops")
	for file: String in files:
		if file.ends_with(".gd"):
			var script: GDScript = load("res://game/ui/ops/"+file)
			check(script != null and script.can_instantiate(),"compile "+file)
	if failed > 0: finish(); return
	for name: String in ["ownership","campaign_cases","view_cases"]:
		var script: GDScript = load("res://tests/godot/ui/ops/"+name+".gd")
		check(script != null and script.can_instantiate(),"compile test "+name)
	if failed > 0: finish(); return
	print("OPS_STAGE view-units")
	await load("res://tests/godot/ui/ops/view_cases.gd").run(self)
	var keys: GDScript = load("res://game/ui/ops/keymap.gd")
	var binding: Dictionary = {"action":"tab:ship","keys":["h"],"context":"room"}
	check(keys.validate([binding]).is_empty(),"binding accepts valid map")
	check(not keys.validate([binding,binding]).is_empty(),"binding rejects duplicate")
	var labels: GDScript = load("res://game/ui/ops/world_labels.gd")
	var regions: Array = []; regions.resize(35); regions.fill(0)
	for at: Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(2,0),Vector2i(0,1),Vector2i(0,2),Vector2i(1,2),Vector2i(2,2),Vector2i(6,4)]: regions[at.y*7+at.x] = 1
	regions[4] = 2; regions[12] = 2
	check(labels.anchors({"width":7,"height":5,"region":regions,"regionKeys":["","c-shaped","diagonal"]}) == [{"id":"c-shaped","at":{"x":0,"y":1}},{"id":"diagonal","at":{"x":4,"y":0}}],"region anchors use largest four-connected component")
	print("OPS_STAGE content")
	var loaded: Dictionary = load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	check(loaded.get("errors",[]).is_empty(),"raw world errors")
	if not loaded.get("errors",[]).is_empty(): finish(); return
	if not basic: load("res://tests/godot/ui/ops/crew_formation.gd").run(self,loaded)
	print("OPS_STAGE campaign")
	var created: Dictionary = load("res://game/ui/ops/controller.gd").create({"db":loaded.db,"world":loaded.world,"seed":3,"spectate":true})
	check(created.ok,"formal begin_campaign")
	if not created.ok: printerr("CREATE_ERROR "+str(created)); finish(); return
	print("OPS_STAGE campaign-created")
	var c: RefCounted = created.value
	if basic:
		await basic_page(c)
		finish()
		return
	check(not c.state().pendingChoices.is_empty(),"opening pending story retained")
	var opening: Dictionary = c.snapshot()
	check(not opening.prompt.is_empty(),"opening prompt visible")
	var opening_day: Variant = c.state().clock.day
	c.dispatch({"type":"advance","until":"event"})
	check(c.state().clock.day == opening_day,"pending choice blocks time")
	var guard: int = 0
	while not c.state().pendingChoices.is_empty() and guard < 12:
		var prompt: Dictionary = c.snapshot().prompt
		var chosen: int = 0
		for choice: Dictionary in prompt.choices:
			if not choice.has("disabled"): chosen = int(choice.n); break
		if chosen == 0: break
		c.dispatch({"type":"cmd","cmd":{"v":"choose","choice":chosen}}); guard += 1
	check(c.state().pendingChoices.is_empty(),"opening choices resolve")
	print("OPS_STAGE opening-resolved")
	if not basic:
		var saved: Dictionary = c.serialize(); check(saved.ok,"formal serialize")
		if saved.ok:
			check(c.import_save(saved.value).ok,"formal replay import")
			check(not c.import_save("{}").ok,"invalid import rejected")
	var clone: Dictionary = c.state(); clone.ledger.balances.cash = -999
	check(c.state().ledger.balances.cash != -999,"state ownership isolated")
	print("OPS_STAGE scene")
	var scene: PackedScene = load("res://scenes/ops/page.tscn")
	check(scene != null,"real ops scene")
	var page: Control = scene.instantiate(); page.configure({"controller":c}); root.add_child(page)
	await process_frame
	for width: int in [1280,960,360]:
		page.size = Vector2(width,800); await process_frame
		check(page._title.get_theme_font_size("font_size") >= 26,"title font "+str(width))
		check(page._tabs.get_child_count() == 8,"eight tabs "+str(width))
	for tab: String in ["contracts","roster","mechs","ledger","market","calendar","ship","world"]:
		var b: Button = page._tabs.get_node("Tab_"+tab); b.pressed.emit(); await process_frame
		check(c.ui.tab == tab,"Button tab "+tab)
	check(page._grid.get_child_count() == 0,"world draw has no per-cell controls")
	check(page._grid.cells.size() <= 2000,"visible world data bounded")
	var event := InputEventKey.new(); event.pressed = true; event.keycode = KEY_K
	check(page.handle_key(event) and c.ui.tab == "mechs","InputEvent routed")
	page.hide(); event.keycode = KEY_H
	check(not page.handle_key(event),"hidden page does not consume keys")
	page.show(); page.send({"type":"sortieOpen"}); check(not c.ui.draft.is_empty(),"formation opens")
	page.send({"type":"sortieCancel"}); check(c.ui.draft.is_empty(),"formation cancels")
	if not basic:
		c.custom_named = true; check(not c.serialize().ok,"custom name save prohibited"); c.custom_named = false
		load("res://tests/godot/ui/ops/ownership.gd").run(self,c)
	page.dispose(); page.queue_free(); await process_frame
	check(c._state.is_empty(),"dispose releases owner")
	finish()

func basic_page(c: RefCounted) -> void:
	print("OPS_STAGE first-page-before-add ticks=",Time.get_ticks_msec())
	var scene: PackedScene = load("res://scenes/ops/page.tscn")
	check(scene != null,"basic actual ops scene")
	if scene == null: c.close(); return
	var page: Control = scene.instantiate()
	page.configure({"controller":c})
	root.add_child(page)
	print("OPS_STAGE first-page-added ticks=",Time.get_ticks_msec())
	await process_frame
	check(not c.state().pendingChoices.is_empty(),"basic preserves real opening pending choice")
	check(page._overlay.visible,"basic real opening overlay visible")
	check(not page._title.text.is_empty(),"basic real header visible")
	check(page._tabs.get_child_count() == 8,"basic actual tab buttons exist")
	for button: Button in page._tabs.get_children(): check(button.disabled,"basic opening blocks tab "+str(button.name))
	var choices: Array = page._overlay.get_children().filter(func(node: Node) -> bool: return node is Button and not node.disabled)
	check(not choices.is_empty(),"basic real choice button enabled")
	if not choices.is_empty():
		var prompt: Dictionary = c.snapshot().prompt
		var first: int = 0
		for choice: Dictionary in prompt.choices:
			if not choice.has("disabled"): first = int(choice.n); break
		var key := InputEventKey.new(); key.pressed = true; key.keycode = OS.find_keycode_from_string(str(first))
		var mapped: Dictionary = c.key(key)
		check(mapped.get("cmd",{}).get("choice") == first,"basic InputEvent maps actual pending choice")
		var before: int = c.commands.size()
		var log_before: int = c._state.log.size()
		print("OPS_STAGE one-choice-before ticks=",Time.get_ticks_msec())
		choices[0].pressed.emit()
		print("OPS_STAGE one-choice-after ticks=",Time.get_ticks_msec())
		check(c.commands.size() == before+1 and c.commands[-1].v == "choose","basic true button dispatches exactly one choice")
		check(c._state.log.slice(log_before).any(func(event: Dictionary) -> bool: return event.type == "Chosen"),"basic choice actually accepted by backend")
		await process_frame
	page.hide()
	var hidden_key := InputEventKey.new(); hidden_key.pressed = true; hidden_key.keycode = KEY_H
	check(not page.handle_key(hidden_key),"basic hidden page does not consume input")
	page.dispose(); page.queue_free(); await process_frame
	check(c._state.is_empty(),"basic dispose releases real campaign owner")
	print("OPS_STAGE basic-disposed ticks=",Time.get_ticks_msec())

func finish() -> void:
	print("RESULT ops-ui passed=%d failed=%d" % [passed,failed])
	quit(1 if failed else 0)
