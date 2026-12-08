extends RefCounted

const Native = preload("res://game/sim/session.gd")
const Run = preload("res://game/sim/run.gd")
const Controller = preload("res://game/ui/battle/controller.gd")
const Page = preload("res://scenes/battle/page.tscn")

static func run(t: Variant, db: Variant, tree: SceneTree) -> void:
	print("BATTLE_UI BEGIN presence public marker / confirmation / auto")
	var built: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1)
	if not built.ok:
		t.ok(false, "presence setup")
		return
	var setup: Dictionary = built.value.setup
	var player: Dictionary = setup.units.filter(func(u: Dictionary) -> bool: return u.id == "player-2")[0].duplicate(true)
	player.id = "p"
	player.pos = {"x": 1, "y": 1}
	setup.id = "wanchao-presence-test"
	setup.maxRounds = 3
	setup.map = {"width": 6, "height": 4, "fill": "terrain/plain", "exits": []}
	setup.units = [player, {"id": "e", "owner": "enemy", "pos": {"x": 5, "y": 3}, "monster": {"species": "species/hound", "grade": "D"}}, {"id": "lord", "owner": "enemy", "pos": {"x": 2, "y": 1}, "monster": {"species": "species/tidespine", "grade": "S", "def": "monster/tidespine-chittagong"}, "presence": {"aura": "effect/kx-tidal-dread", "engageable": true}}]
	setup.objectives = [{"kind": "survive", "params": {"rounds": 3}, "for": "player", "onComplete": "win"}, {"kind": "eliminate", "params": {"slots": ["player"]}, "for": "enemy", "onComplete": "win"}]
	var sim := {"scenario": "wanchao-test", "setup": setup, "slotProfiles": {}, "unitPolicies": {}}
	var created: Dictionary = Native.create_session({"db": db, "sim": sim, "seed": 1, "human": ["player"]})
	t.ok(created.ok, "presence formal session")
	if not created.ok: return
	var c_reply: Dictionary = Controller.create({"session": created.value})
	if not c_reply.ok:
		t.ok(false, "presence UI controller")
		return
	var c: Variant = c_reply.value
	var first: Dictionary = c.snapshot()
	var markers: Array = first.cells.filter(func(cell: Dictionary) -> bool: return cell.get("unit", {}).get("id") == "lord")
	t.eq(markers.size(), 1, "presence publicly marked without scouting")
	if not markers.is_empty():
		t.eq(markers[0].unit.status, "presence", "presence badge status")
		t.eq(markers[0].unit.selectable, false, "presence badge unselectable")
		var selected: String = first.selected.id
		t.eq(c.dispatch({"type": "clickCell", "x": markers[0].x, "y": markers[0].y}).selected.id, selected, "presence click does not select")
		t.ok(c.dispatch({"type": "nextUnit"}).selected.id != "lord", "presence excluded from cycle selection")
	var count: int = created.value.commands.size()
	var pending: Dictionary = c.dispatch({"type": "engagePresence", "target": "lord"})
	t.eq(pending.confirm.action, "engagePresence", "engage requires confirmation")
	t.eq(created.value.commands.size(), count, "engage prompt sends no command")
	t.eq(created.value.state.rt.unitStatus.lord, "presence", "prompt leaves presence state")
	c.dispatch({"type": "cancel"})
	t.eq(created.value.commands.size(), count, "cancel does not engage")
	c.close()
	var page: Variant = Page.instantiate()
	page.configure({"session": created.value, "title": "在場者測試"})
	tree.root.add_child(page)
	await tree.process_frame
	page._timer.stop()
	var engage: Button = page.buttons["engagePresence:lord"]
	t.ok(not engage.disabled, "real presence engage button enabled")
	engage.pressed.emit()
	t.eq(created.value.commands.size(), count, "real engage button opens confirmation only")
	page.confirm_row.get_child(0).pressed.emit()
	t.eq(created.value.state.rt.unitStatus.lord, "active", "real confirm button activates lord")
	t.eq(created.value.commands[count].kind, "engagePresence", "real confirm submits engage command")
	t.eq(created.value.state.log.events.filter(func(e: Dictionary) -> bool: return e.type == "PresenceEngaged").size(), 1, "exactly one engagement")
	page.dispose()
	page.dispose()
	page.queue_free()
	await tree.process_frame
	var auto: Dictionary = Native.create_session({"db": db, "sim": sim, "seed": 1, "human": [], "maxSteps": 10000})
	t.ok(auto.ok, "presence spectator session")
	if auto.ok:
		var advanced: Variant = auto.value.run_ai_until_human()
		t.ok(not (advanced is Dictionary and advanced.has("error")), "presence auto runs formal session")
		t.ok(not auto.value.commands.any(func(command: Dictionary) -> bool: return command.kind == "engagePresence"), "auto never engages presence")
		t.ok(not auto.value.state.rt.presences.lord.get("engaged", false), "auto presence remains unengaged")
	print("BATTLE_UI END presence public marker / confirmation / auto")
