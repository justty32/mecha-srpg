extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const Mission = preload("res://game/ui/battle/mission.gd")
const Text = preload("res://game/ui/battle/text.gd")

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = Fixture.controller(t, db)
	if c == null: return
	t.begin("viewmodel/mission-pilot-disclosure")
	var state: Dictionary = c.session.state
	state.rt.objectives = [{"kind": "killTarget", "for": "player", "onComplete": "win", "params": {"units": ["player-0", "enemy-0"]}}]
	state.knowledge.player.visible = ["enemy-0"]
	var own_name: String = Text.unit_name(db, state, "player-0")
	var enemy_frame: String = db.get_def("frame", state.units["enemy-0"].frame).name
	var enemy_full: String = Text.unit_name(db, state, "enemy-0")
	var text: String = Mission.build(c.session).objectives[0].text
	t.ok(text.contains(own_name), "own pilot and body name retained")
	t.ok(text.contains(enemy_frame), "visible enemy exposes only public frame")
	if enemy_full != enemy_frame: t.ok(not text.contains(enemy_full), "visible enemy pilot name not disclosed")
	state.knowledge.player.visible = []
	state.knowledge.player.lastSeen["enemy-0"] = {"cell": state.units["enemy-0"].pos.duplicate(), "round": state.round}
	var before: String = str(state.knowledge)
	text = Mission.build(c.session).objectives[0].text
	t.ok(text.contains("指定目標") and not text.contains(enemy_frame), "lastSeen never unlocks hidden target identity")
	t.eq(str(state.knowledge), before, "mission lookup does not write knowledge")
	state.rt["presences"] = {"enemy-0": {"aura": "effect/kx-tidal-dread", "engageable": false}}
	text = Mission.build(c.session).objectives[0].text
	t.ok(text.contains(enemy_frame), "public presence frame known")
	if enemy_full != enemy_frame: t.ok(not text.contains(enemy_full), "public enemy mech still hides pilot")
	t.end()
	c.close()
	c = Fixture.controller(t, db, {"monster": "monster/tidespine-chittagong"})
	if c == null: return
	t.begin("viewmodel/named-monster-visibility")
	state = c.session.state
	var unit: Dictionary = state.units.named
	state.knowledge.player.visible = []
	state.knowledge.player.lastSeen = {}
	c.units.seen.clear()
	t.eq(c.units.unit("named").name, db.get_def("species", db.get_def("monster", "monster/tidespine-chittagong").species).name, "never-seen named monster shows species only")
	t.eq(c.map_view.cell(unit.pos.x, unit.pos.y).get("unit"), null, "hidden monster has no badge")
	state.knowledge.player.visible = ["named"]
	t.eq(c.units.unit("named").name, "吉大港的那隻「萬潮葬王」", "visible individual name and epithet")
	t.eq(c.map_view.cell(unit.pos.x, unit.pos.y).unit.label, "吉大", "named monster badge takes individual name prefix")
	t.eq(c.map_view.cell(unit.pos.x, unit.pos.y).unit.name, c.units.unit("named").name, "badge and unit name agree")
	t.end()
	t.begin("viewmodel/mission-monster-disclosure")
	state.rt.objectives = [{"kind": "killTarget", "for": "player", "onComplete": "win", "params": {"unit": "named"}}]
	t.ok(Mission.build(c.session).objectives[0].text.contains("吉大港的那隻「萬潮葬王」"), "visible mission monster retains identity")
	state.knowledge.player.visible = []
	state.rt["presences"] = {"named": {"aura": "effect/kx-tidal-dread", "engageable": false}}
	t.ok(Mission.build(c.session).objectives[0].text.contains("吉大港的那隻「萬潮葬王」"), "public presence monster identity retained")
	state.rt.presences = {}
	t.ok(Mission.build(c.session).objectives[0].text.contains("指定目標"), "hidden nonpublic mission monster masked")
	t.end()
	c.close()
	_families(t, db)

static func _families(t: Variant, db: Variant) -> void:
	t.begin("viewmodel/family-and-behavior-visibility")
	var families := {"alien": "異形", "beast": "野獸", "insect": "蟲類", "mycelium": "菌絲"}
	for family: String in families:
		var matches: Array = db.all("monster").filter(func(m: Dictionary) -> bool: return db.get_def("species", m.species).family == family)
		t.ok(not matches.is_empty(), "formal monster family fixture " + family)
		if matches.is_empty(): continue
		var c: Variant = Fixture.controller(t, db, {"monster": matches[0].id})
		if c == null: continue
		c.session.state.knowledge.player.visible = ["named"]
		t.eq(c.units.unit("named").get("familyName"), families[family], "visible Chinese family " + family)
		c.session.state.knowledge.player.visible = []
		t.eq(c.units.unit("named").get("familyName"), null, "hidden family absent " + family)
		t.eq(c.units.unit("named").get("ecologyNotes"), null, "hidden ecology absent " + family)
		c.close()
	for entry: Array in [["molt", "蛻皮"], ["spawner", "育幼"], ["telegraph", "預告"]]:
		var monsters: Array = db.all("monster").filter(func(m: Dictionary) -> bool: return db.get_def("species", m.species).get("behaviors", {}).has(entry[0]))
		t.ok(not monsters.is_empty(), "formal behavior fixture " + entry[0])
		if monsters.is_empty(): continue
		var c: Variant = Fixture.controller(t, db, {"monster": monsters[0].id})
		if c == null: continue
		c.session.state.knowledge.player.visible = ["named"]
		var text: String = " ".join(c.units.unit("named").get("ecologyNotes", []))
		t.ok(text.contains(entry[1]), "visible behavior note " + entry[0])
		if entry[0] == "telegraph": t.ok(text.contains("並非當下攻擊意圖"), "telegraph is species trait, not current intent")
		c.close()
	t.end()
