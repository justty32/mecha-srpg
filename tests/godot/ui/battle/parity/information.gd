extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const UnknownLayers = preload("res://tests/godot/ui/battle/parity/unknown_layers.gd")
const Feedback = preload("res://tests/godot/ui/battle/parity/feedback.gd")

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = Fixture.controller(t, db, {"autoAdvance": true})
	if c == null: return
	var s: Dictionary = c.session.state
	var enemy: Dictionary = s.units["enemy-0"]
	var knowledge: Dictionary = s.knowledge.player
	knowledge.visible = []
	t.begin("viewmodel/unseen-cell")
	t.eq(c.map_view.cell(enemy.pos.x, enemy.pos.y).get("unit"), null, "never-seen enemy has no badge")
	knowledge.visible = [enemy.id]
	t.eq(c.map_view.cell(enemy.pos.x, enemy.pos.y).unit.id, enemy.id, "visible enemy returns actual badge id")
	t.end()
	c.close()
	c = Fixture.controller(t, db, {"autoAdvance": true})
	if c == null: return
	s = c.session.state
	enemy = s.units["enemy-0"]
	knowledge = s.knowledge.player
	knowledge.visible = []
	knowledge.revealed = {}
	t.begin("viewmodel/unknown-layers")
	var unseen: Dictionary = c.units.unit(enemy.id)
	t.ok(not unseen.parts.is_empty(), "unknown enemy body structure remains")
	for part: Dictionary in unseen.parts:
		for layer: Dictionary in part.layers: t.eq(layer.hp, null, "unscouted layer HP unknown")
	t.eq(unseen.pools, [], "enemy pools hidden")
	t.eq(unseen.persons, [], "enemy persons hidden")
	t.eq(unseen.effects, [], "enemy effects hidden")
	var part_id: String = unseen.parts[0].id
	knowledge.revealed[enemy.id] = {part_id: [{"type": "armor", "max": 90, "hp": 7}]}
	t.eq(c.units.unit(enemy.id).parts[0].layers[0].hp, 7, "explicit revealed HP used")
	t.end()
	c.close()
	c = Feedback._controller(t, db)
	if c == null: return
	s = c.session.state
	enemy = s.units["enemy-0"]
	knowledge = s.knowledge.player
	t.begin("feedback/12-visible-stale")
	knowledge.visible = [enemy.id]
	var visible: Dictionary = c.units.unit(enemy.id)
	t.eq(visible.stale, false, "visible is current")
	for part: Dictionary in visible.parts:
		for layer: Dictionary in part.layers: t.ok(layer.hp != null, "all visible layer HP known")
	knowledge.lastSeen[enemy.id] = {"cell": enemy.pos.duplicate(), "round": s.round}
	knowledge.visible = []
	for part: Dictionary in enemy.parts.values():
		for layer: Dictionary in part.layers: layer.hp = 0
	var stale: Dictionary = c.units.unit(enemy.id)
	t.eq(stale.parts, visible.parts, "stale uses exact last protection snapshot")
	t.eq(stale.seenRound, visible.seenRound, "stale preserves seen round")
	t.eq(stale.stale, true, "stale marked")
	t.eq(c.map_view.cell(enemy.pos.x, enemy.pos.y).unit.stale, true, "last-position ghost badge")
	t.end()
	c.close()
	c = Fixture.controller(t, db, {"autoAdvance": true})
	if c == null: return
	s = c.session.state
	enemy = s.units["enemy-0"]
	knowledge = s.knowledge.player
	t.begin("viewmodel/enemy-structure-privacy")
	knowledge.visible = [enemy.id]
	knowledge.lastSeen[enemy.id] = {"cell": enemy.pos.duplicate(), "round": s.round}
	c.units.capture_visible()
	var visible_cell: Dictionary = c.map_view.cell(enemy.pos.x, enemy.pos.y)
	t.ok(visible_cell.has("unit"), "source non-null visible badge must exist")
	var badge_before: Dictionary = visible_cell.get("unit", {})
	knowledge.visible = []
	enemy.pools.blood = {"cur": 1, "max": 100, "regen": -12, "band": 0}
	for part: Dictionary in enemy.parts.values():
		for layer: Dictionary in part.layers: layer.hp = 0
	var ghost_cell: Dictionary = c.map_view.cell(enemy.pos.x, enemy.pos.y)
	t.ok(ghost_cell.has("unit"), "source non-null last-seen ghost must exist")
	if ghost_cell.has("unit"):
		var ghost: Dictionary = ghost_cell.unit
		t.eq(ghost.stale, true, "enemy ghost is stale")
		if visible_cell.has("unit"): t.eq(ghost.hpRatio, badge_before.hpRatio, "ghost ratio ignores live enemy damage")
		t.eq(ghost.get("blood"), null, "ghost does not read enemy blood pool")
	t.end()
	c.close()
	c = Fixture.controller(t, db, {"autoAdvance": true})
	if c == null: return
	s = c.session.state
	enemy = s.units["enemy-0"]
	knowledge = s.knowledge.player
	t.begin("viewmodel/component-privacy")
	var installed_units: Array = s.units.values().filter(func(u: Dictionary) -> bool: return u.owner == c.session.player_slot and u.parts.values().any(func(p: Dictionary) -> bool: return p.components.values().any(func(id: Variant) -> bool: return id != null)))
	t.ok(not installed_units.is_empty(), "original fixture has own unit with installed component")
	if installed_units.is_empty():
		c.close()
		t.end()
		return
	var own: Dictionary = c.units.unit(installed_units[0].id)
	for part: Dictionary in own.parts:
		var expected: Array = []
		for id: Variant in s.units[own.id].parts[part.id].components.values():
			if id != null: expected.append(db.get_def("component", id).name)
		t.eq(part.components.map(func(v: Dictionary) -> String: return v.name), expected, "installed component names")
		for component: Dictionary in part.components:
			t.ok(component.has("functions") and not component.get("functions", []).is_empty(), "component exposes declared function descriptions")
			t.eq(RegEx.create_from_string("locomotion|weaponMount|cockpit").search(" ".join(component.get("functions", []))), null, "component functions translated to Chinese")
	knowledge.visible = [enemy.id]
	for part: Dictionary in c.units.unit(enemy.id).parts:
		t.eq(part.get("components"), null, "visible enemy components absent")
		t.eq(part.get("functions"), null, "visible enemy functions absent")
	knowledge.visible = []
	for part: Dictionary in c.units.unit(enemy.id).parts: t.eq(part.get("components"), null, "unseen enemy components absent")
	t.end()
	c.close()
	c = Fixture.controller(t, db, {"autoAdvance": true})
	if c == null: return
	s = c.session.state
	t.begin("viewmodel/structural-ratio")
	var actor: Dictionary = s.units["player-0"]
	var at: Dictionary = actor.pos
	t.eq(c.map_view.cell(at.x, at.y).unit.hpRatio, 1, "initial structural ratio")
	for id: String in actor.parts:
		var defs: Array = c.session.query.layer_defs(s, actor.id, id)
		for index: int in range(actor.parts[id].layers.size()):
			if not defs[index].structural:
				actor.parts[id].layers[index].hp = 0
				actor.parts[id].layers[index].broken = true
	t.eq(c.map_view.cell(at.x, at.y).unit.hpRatio, 1, "armor/shield loss excluded")
	var overlay := UnknownLayers.new(c.session)
	c.map_view.units = overlay
	t.eq(c.map_view.cell(at.x, at.y).unit.hpRatio, null, "no structural layers has unknown ratio")
	overlay.mode = "unknown"
	t.eq(c.map_view.cell(at.x, at.y).unit.hpRatio, null, "any unknown structural layer has unknown ratio")
	c.map_view.units = c.units
	t.end()
	c.close()
