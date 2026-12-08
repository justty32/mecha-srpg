extends RefCounted

const Controller = preload("res://game/ui/battle/controller.gd")

static func _controller(t: Variant, db: Variant) -> Variant:
	var built: Dictionary = Controller.create({"db": db, "scenario": "scenario/skirmish-whitegloves", "seed": 1})
	t.ok(built.ok, "original controllerForScenario full setup")
	return built.value if built.ok else null

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = _controller(t, db)
	if c == null: return
	t.begin("controller/move")
	var actor: String = c.session.actor()
	var moving: Dictionary = c.dispatch({"type": "beginMove"})
	t.eq(moving.mode.kind, "move", "begin move mode")
	var choices: Array = moving.cells.filter(func(cell: Dictionary) -> bool: return cell.get("highlight") == "reach")
	t.ok(not choices.is_empty(), "reachable highlight exists")
	if not choices.is_empty():
		var cell: Dictionary = choices[0]
		var moved: Dictionary = c.dispatch({"type": "clickCell", "x": cell.x, "y": cell.y})
		t.eq(c.session.state.units[actor].pos, {"x": cell.x, "y": cell.y}, "formal position after click")
		t.eq(moved.mode.kind, "idle", "move completes idle")
		t.eq(moved.message, "", "successful move has no rejection (String empty adapter)")
	t.end()
	c.close()
	c = _controller(t, db)
	if c == null: return
	t.begin("controller/rejection-retains-mode")
	c.dispatch({"type": "beginMove"})
	var at: Dictionary = c.session.state.units[c.session.actor()].pos
	var state_before: String = str(c.session.state)
	var rejected: Dictionary = c.dispatch({"type": "clickCell", "x": at.x, "y": at.y})
	t.ok(not rejected.message.is_empty(), "same-cell path rejected visibly")
	t.eq(rejected.mode.kind, "move", "rejection preserves move mode")
	t.eq(str(c.session.state), state_before, "rejection does not mutate formal state")
	t.end()
	c.close()
	t.begin("controller/e-key-equals-action")
	var a: Variant = _controller(t, db)
	var b: Variant = _controller(t, db)
	if a != null and b != null:
		t.eq(a.key({"key": "e"}), b.dispatch({"type": "endTurn"}), "E and endTurn full snapshots equal")
		t.eq(a.session.inner.hash(), b.session.inner.hash(), "E and endTurn event hash equal")
		t.eq(a.key({"key": "F12"}), null, "unbound controller key returns null")
	if a != null: a.close()
	if b != null: b.close()
	t.end()
	t.begin("controller/scenario-title")
	for id: String in ["scenario/skirmish-whitegloves", "scenario/playable-battlefield"]:
		var reply: Dictionary = Controller.create({"db": db, "scenario": id, "seed": 1})
		t.ok(reply.ok, "official scenario controller created")
		if not reply.ok: continue
		var def: Dictionary = db.get_def("scenario", id)
		var expected: String = def.name + (" · 正面交戰・不可撤離" if def.get("rules", {}).get("noRetreat", false) else "")
		t.eq(reply.value.title, expected, "scenario name and noRetreat suffix")
		reply.value.close()
	t.eq(db.get_def("scenario", "scenario/skirmish-whitegloves").name, "白手套的索債戰書", "formal title unchanged")
	t.end()
	_mission(t, db)

static func _mission(t: Variant, db: Variant) -> void:
	var c: Variant = _controller(t, db)
	if c == null: return
	var s: Dictionary = c.session.state
	var rt: Dictionary = s.rt
	s.knowledge.player.visible = []
	t.begin("controller/runtime-mission-private-target")
	rt.objectives = [{"kind": "survive", "params": {"rounds": 3}, "for": "player", "onComplete": "win"}, {"kind": "killTarget", "params": {"unit": "enemy-0"}, "for": "player", "onComplete": "continue"}, {"kind": "hold", "params": {"rounds": 2, "zone": [{"x": 1, "y": 2}]}, "for": "player", "onComplete": "lose"}, {"kind": "survive", "params": {"rounds": 987}, "for": "enemy", "onComplete": "win"}]
	rt.maxRounds = 12
	rt.noRetreat = true
	var mission: Dictionary = c.snapshot().mission
	t.eq(mission.objectives.map(func(o: Dictionary) -> String: return o.effect), ["win", "continue", "lose"], "own objective effects preserved")
	t.eq(mission.objectives[0].text, "存活至第 3 輪輪末", "actual round number")
	t.ok(mission.objectives[1].text.contains("指定目標"), "hidden target name masked")
	t.ok(not str(mission).contains("enemy-0") and not str(mission).contains(s.units["enemy-0"].frame), "hidden target identifiers absent")
	t.ok(mission.objectives[2].text.contains("1,2") and mission.objectives[2].text.contains("2 輪"), "hold zone and duration preserved")
	t.ok(not str(mission).contains("987"), "enemy private objective not exposed")
	t.eq(mission.retreat, "本場禁止撤離。", "prohibition explanation")
	t.ok(mission.timeout.contains("12") and mission.timeout.contains("平局"), "actual timeout rule")
	rt.objectives = [{"kind": "eliminate", "params": {}, "for": "player", "onComplete": "win"}]
	t.ok(c.snapshot().mission.objectives[0].text.contains("擊敗或擊退所有敵軍"), "eliminate explanation")
	t.end()
	t.begin("controller/empty-objective-fallback")
	rt.objectives = []
	rt.exits = []
	rt.exitsBySlot = {}
	rt.noRetreat = false
	rt.maxRounds = null
	mission = c.snapshot().mission
	t.eq(mission.objectives.size(), 1, "default own eliminate objective")
	t.ok(mission.objectives.all(func(o: Dictionary) -> bool: return o.effect == "win" and o.text.contains("擊敗或擊退所有敵軍")), "fallback eliminate effect/text")
	t.ok(mission.retreat.contains("每台") and mission.retreat.contains("地圖邊界撤離點") and mission.retreat.contains("使用「撤離」") and mission.retreat.contains("完成任務依本場目標判定"), "boundary requires explicit retreat command")
	t.eq(mission.timeout, "", "no timeout represented by empty String adapter")
	rt.exits = [{"x": 0, "y": 1}]
	t.ok(c.snapshot().mission.retreat.contains("明列出口格") and c.snapshot().mission.retreat.contains("使用「撤離」"), "explicit exit retreat rule")
	t.end()
	c.close()
