extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const Mission = preload("res://game/ui/battle/mission.gd")

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = Fixture.controller(t, db, {"autoAdvance": true})
	if c == null: return
	var s: Dictionary = c.session.state
	var rt: Dictionary = s.rt
	var actor: String = c.session.actor()
	var target: String = "player-0" if actor != "player-0" else "player-2"
	var left := {"x": 0, "y": 2}
	var right := {"x": s.map.width - 1, "y": 2}
	t.begin("viewmodel/public-exits-and-command")
	for explicit: bool in [false, true]:
		for prohibited: bool in [false, true]:
			c.close()
			c = Fixture.controller(t, db, {"autoAdvance": true})
			if c == null: return
			s = c.session.state
			rt = s.rt
			actor = c.session.actor()
			rt.exitsBySlot = {}
			rt.exits = [left] if explicit else []
			rt.noRetreat = prohibited
			s.knowledge.player.visible = []
			var marker: Variant = c.map_view.cell(0, 2).get("exit")
			t.eq(marker, {"kind": "explicit" if explicit else "boundary", "retreatAllowed": not prohibited} if explicit or not prohibited else null, "public exit / boundary matrix")
			t.eq(c.map_view.cell(1, 1).get("exit"), null, "interior unmarked")
			t.eq(c.map_view.cell(0, 1).get("exit"), {"kind": "boundary", "retreatAllowed": true} if not explicit and not prohibited else null, "non-exit boundary matrix")
			for at: Dictionary in [left, {"x": 0, "y": 1}, {"x": 1, "y": 1}]:
				s.units[actor].pos = at
				var formal: Dictionary = c.session.preview({"kind": "retreat", "actor": actor})
				t.eq(Fixture.option(c, "retreat").enabled, formal.result.ok, "retreat button equals formal preview")
	t.end()
	t.begin("viewmodel/objective-exit-matrix")
	for kind: String in ["reachExit", "escort"]:
		for explicit: bool in [false, true]:
			for prohibited: bool in [false, true]:
				c.close()
				c = Fixture.controller(t, db, {"autoAdvance": true})
				if c == null: return
				s = c.session.state
				rt = s.rt
				actor = c.session.actor()
				target = s.units.values().filter(func(u: Dictionary) -> bool: return u.owner == "player" and u.id != actor)[0].id
				rt.exitsBySlot = {}
				rt.exits = [left] if explicit else []
				rt.noRetreat = prohibited
				rt.maxRounds = null
				rt.objectives = [{"kind": kind, "for": "player", "onComplete": "win", "params": {"unit": target}}]
				s.units[target].pos = left
				var text: String = Mission.build(c.session).objectives[0].text
				t.ok(text.contains("抵達明列出口格") == explicit, "mission only says explicit exit when present")
				if explicit:
					t.ok(text.contains("本場禁止撤離") if prohibited else text.contains("或使用「撤離」"), "explicit mission retreat/prohibition wording")
				else:
					t.ok(text.contains("無明列出口且禁止撤離") and text.contains("無法達成") if prohibited else text.contains("邊界撤離點使用「撤離」") and text.contains("僅抵達邊界不算完成"), "boundary active arrival is not mission completion")
				rt.acted = s.units.keys().filter(func(id: String) -> bool: return id != actor)
				for status: String in ["active", "retreated"]:
					rt.unitStatus[target] = status
					var preview: Dictionary = c.session.preview({"kind": "end", "actor": actor})
					t.ok(preview.result.ok, "end preview accepted")
					t.ok(preview.result.events.any(func(e: Dictionary) -> bool: return e.type == "RoundEnd"), "actual round-end objective evaluation")
					var outcome: Variant = preview.state.rt.outcome
					t.eq(outcome.get("reason") if outcome != null else null, kind if explicit or status == "retreated" else null, "active boundary vs explicit/retreated outcome")
					if outcome != null: t.eq(outcome.winner, "player", "objective winner")
				rt.unitStatus[target] = "active"
	t.end()
	c.close()
	c = Fixture.controller(t, db, {"autoAdvance": true})
	if c == null: return
	s = c.session.state
	rt = s.rt
	actor = c.session.actor()
	target = s.units.values().filter(func(u: Dictionary) -> bool: return u.owner == "player" and u.id != actor)[0].id
	t.begin("viewmodel/faction-exits")
	rt.exits = [left]
	rt.exitsBySlot = {"player": [right], "enemy": [left]}
	rt.noRetreat = false
	s.knowledge.player.visible = []
	var selected_before: Variant = c.selected
	c.selected = "enemy-0"
	var selected_snapshot: Dictionary = c.snapshot()
	t.eq(selected_snapshot.selected.id, "enemy-0", "native selected context equals source cell selected argument")
	t.eq(selected_snapshot.cells.filter(func(cell: Dictionary) -> bool: return cell.x == right.x and cell.y == right.y)[0].exit, {"kind": "explicit", "retreatAllowed": true}, "player-specific marker with enemy selected")
	t.eq(selected_snapshot.cells.filter(func(cell: Dictionary) -> bool: return cell.x == left.x and cell.y == left.y)[0].get("exit"), null, "enemy exit never marks player exit with enemy selected")
	c.selected = selected_before
	s.units[actor].pos = left
	t.eq(Fixture.option(c, "retreat").enabled, false, "enemy exit cannot retreat player")
	s.units[actor].pos = right
	t.eq(Fixture.option(c, "retreat").enabled, true, "player exit permits retreat")
	rt.noRetreat = true
	t.eq(c.map_view.cell(right.x, right.y).exit, {"kind": "explicit", "retreatAllowed": false}, "prohibited retreat preserves mission marker")
	t.eq(Fixture.option(c, "retreat").enabled, false, "prohibited retreat command disabled")
	for kind: String in ["reachExit", "escort"]:
		rt.exitsBySlot.player = [right]
		rt.noRetreat = true
		rt.objectives = [{"kind": kind, "for": "player", "onComplete": "win", "params": {"unit": target}}]
		rt.acted = s.units.keys().filter(func(id: String) -> bool: return id != actor)
		rt.maxRounds = null
		for position: Dictionary in [left, right]:
			s.units[target].pos = position
			t.eq(_completed(t, c, actor), kind if position == right else null, "only objective faction exit completes")
		t.ok(Mission.build(c.session).objectives[0].text.contains("抵達明列出口格") and Mission.build(c.session).objectives[0].text.contains("禁止撤離"), "prohibited exit remains valid objective")
		rt.exitsBySlot.player = []
		t.eq(_completed(t, c, actor), null, "explicit empty objective exits cannot use boundary")
		rt.unitStatus[target] = "retreated"
		t.eq(_completed(t, c, actor), kind, "retreated target still completes empty-exit objective")
		rt.unitStatus[target] = "active"
		t.eq(c.map_view.cell(right.x, right.y).get("exit"), null, "intentional empty slot right marker absent")
		t.ok(Mission.build(c.session).objectives[0].text.contains("尚未撤離") and Mission.build(c.session).objectives[0].text.contains("無法達成"), "prohibited empty objective cannot be achieved by active target")
		rt.noRetreat = false
		t.ok(Mission.build(c.session).objectives[0].text.contains("無出口且無可用撤離格"), "intentional empty slot wording")
		t.ok(not Mission.build(c.session).retreat.contains("地圖邊界"), "intentional empty slot never advertises boundary")
		t.eq(c.map_view.cell(left.x, left.y).get("exit"), null, "no marker fallback with explicit empty slot")
		t.eq(Fixture.option(c, "retreat").enabled, false, "explicit empty slot always disables retreat")
		rt.exitsBySlot.player = [right]
		rt.noRetreat = true
	t.end()
	c.close()

static func _completed(t: Variant, c: Variant, actor: String) -> Variant:
	var preview: Dictionary = c.session.preview({"kind": "end", "actor": actor})
	t.eq(preview.result.ok, true, "source completed preview accepted")
	t.ok(preview.result.ok and preview.result.events.any(func(event: Dictionary) -> bool: return event.type == "RoundEnd"), "source completed evaluates actual RoundEnd")
	var outcome: Variant = preview.state.rt.outcome
	return outcome.reason if outcome != null else null
