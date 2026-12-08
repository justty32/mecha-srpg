extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const Controller = preload("res://game/ui/battle/controller.gd")
const Mission = preload("res://game/ui/battle/mission.gd")

static func run(t: Variant, db: Variant) -> void:
	t.begin("controller/mission-viewer-slot-fallback")
	var built: Dictionary = Controller.create({"db": db, "scenario": "scenario/skirmish-whitegloves", "seed": 1, "playerSlot": "enemy", "spectate": true, "autoAdvance": false})
	t.ok(built.ok, "original full scenario enemy viewer")
	if built.ok:
		var c: Variant = built.value
		var rt: Dictionary = c.session.state.rt
		rt.objectives = [{"kind": "survive", "params": {"rounds": 999}, "for": "player", "onComplete": "win"}, {"kind": "survive", "params": {"rounds": 4}, "for": "enemy", "onComplete": "win"}, {"kind": "hold", "params": {"rounds": 888}, "for": "ally", "onComplete": "win"}]
		t.eq(c.snapshot().mission.objectives, [{"effect": "win", "text": "存活至第 4 輪輪末"}], "only current viewer objective")
		rt.objectives = rt.objectives.filter(func(o: Dictionary) -> bool: return o["for"] != "enemy")
		var fallback: Array = c.snapshot().mission.objectives
		t.eq(fallback.size(), 1, "one fallback objective")
		t.ok(RegEx.create_from_string("其他目標尚未定局.*我方作戰單位存活.*擊退所有敵軍.*至少一個已撤離").search(fallback[0].text) != null, "exact fallback conditions")
		var own: Dictionary = c.session.state.units.values().filter(func(u: Dictionary) -> bool: return u.owner == "enemy")[0]
		rt.objectives = ["reachExit", "escort"].map(func(kind: String) -> Dictionary: return {"kind": kind, "params": {"unit": own.id}, "for": "enemy", "onComplete": "win"})
		rt.noRetreat = true
		rt.exits = [{"x": 0, "y": 1}]
		for objective: Dictionary in c.snapshot().mission.objectives:
			t.ok(objective.text.contains("抵達明列出口格（本場禁止撤離）"), "explicit exit remains objective")
			t.ok(not objective.text.contains("或使用「撤離」"), "forbidden retreat never advertised")
		rt.exits = []
		for objective: Dictionary in c.snapshot().mission.objectives:
			t.ok(RegEx.create_from_string("無明列出口且禁止撤離.*尚未撤離的單位無法達成").search(objective.text) != null, "empty forbidden objective precise")
		c.close()
	t.end()
	t.begin("viewmodel/cross-owner-escort-privacy")
	var c: Variant = Fixture.controller(t, db)
	if c != null:
		var s: Dictionary = c.session.state
		var rt: Dictionary = s.rt
		var actor: String = c.session.actor()
		var target: Dictionary = s.units.values().filter(func(u: Dictionary) -> bool: return u.owner == "enemy")[0]
		var left := {"x": 0, "y": 2}
		var right := {"x": s.map.width - 1, "y": 2}
		target.pos = right
		s.knowledge.player.visible = [target.id]
		rt.exits = []
		rt.exitsBySlot = {"player": [], "enemy": [right]}
		rt.noRetreat = false
		rt.objectives = [{"kind": "escort", "for": "player", "onComplete": "win", "params": {"unit": target.id}}]
		rt.acted = s.units.keys().filter(func(id: String) -> bool: return id != actor)
		rt.maxRounds = null
		var text: String = _text(c)
		t.ok(text.contains("本任務陣營無明列出口"), "mission faction has no exit")
		t.ok(text.contains("有可用撤離格"), "target faction can retreat")
		t.eq(RegEx.create_from_string("尚未撤離.*無法達成|地圖邊界").search(text), null, "no false impossibility or boundary")
		t.eq(_completed(t, c, actor), null, "target faction exit is not mission exit")
		rt.unitStatus[target.id] = "retreated"
		t.eq(_completed(t, c, actor), "escort", "target own retreat completes escort")
		t.ok(_text(c).contains("已撤離的目標仍視為達成"), "retreated target text")
		rt.unitStatus[target.id] = "active"
		rt.exitsBySlot = {"player": [left], "enemy": []}
		target.pos = left
		text = _text(c)
		for phrase: String in ["抵達任務陣營的明列出口格", "無可用撤離格", "任務出口不保證可撤離"]: t.ok(text.contains(phrase), phrase)
		t.eq(_completed(t, c, actor), "escort", "mission exit works despite target no retreat")
		s.knowledge.player.visible = []
		s.knowledge.player.lastSeen = {}
		var unknown: String = _text(c)
		t.ok(unknown.contains("指定目標"), "unknown target name hidden")
		t.ok(unknown.contains("未公開目標的撤離能力未知"), "unknown capability explicit")
		t.eq(RegEx.create_from_string("無可用撤離格|無法達成").search(unknown), null, "private capability not leaked")
		rt.exitsBySlot.enemy = [right]
		t.eq(_text(c), unknown, "private target exit cannot change public text")
		c.close()
	t.end()

static func _text(c: Variant) -> String:
	return Mission.build(c.session).objectives[0].text

static func _completed(t: Variant, c: Variant, actor: String) -> Variant:
	var preview: Dictionary = c.session.preview({"kind": "end", "actor": actor})
	t.eq(preview.result.ok, true, "formal objective end preview accepted")
	var outcome: Variant = preview.state.rt.outcome
	return outcome.reason if outcome != null else null
