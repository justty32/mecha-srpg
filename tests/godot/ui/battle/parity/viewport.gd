extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const Controller = preload("res://game/ui/battle/controller.gd")

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = Fixture.controller(t, db)
	if c == null: return
	t.begin("viewmodel/viewport-clamp")
	c.map_view.set_viewport(Rect2i(-10, -2, 1000, 1000))
	t.eq(c.map_view.viewport, Rect2i(0, 0, c.session.state.map.width, c.session.state.map.height), "normal map clamps origin and span")
	t.end()
	t.begin("viewmodel/terrain-content")
	var cell: Dictionary = c.map_view.cell(0, 0)
	var def: Dictionary = db.get_def("terrain", c.session.state.map.terrain[0])
	for key: String in ["id", "name", "glyph", "color"]: t.eq(cell.terrain[key], def[key], "terrain field from content: " + key)
	t.end()
	t.begin("viewmodel/move-dirty-start-end")
	var actor: String = c.session.actor()
	var before: Dictionary = c.session.state.units[actor].pos.duplicate()
	c.snapshot()
	var reachable: Dictionary = c.reachable()
	t.ok(not reachable.is_empty(), "formal reachable cells")
	if not reachable.is_empty():
		var coords: PackedStringArray = str(reachable.keys()[0]).split(",")
		var at := {"x": int(coords[0]), "y": int(coords[1])}
		var path: Array = c.session.query.path_to(c.session.state, actor, at)
		t.ok(c.session.submit({"kind": "move", "actor": actor, "path": path}).ok, "formal move submitted")
		var changed: Dictionary = c.snapshot()
		t.ok(changed.dirty is Array, "same viewport dirty list")
		if changed.dirty is Array:
			t.ok("%s,%s" % [before.x, before.y] in changed.dirty, "dirty start cell")
			t.ok("%s,%s" % [at.x, at.y] in changed.dirty, "dirty destination cell")
		t.eq(c.snapshot().dirty, [], "dirty consumed on next unchanged snapshot")
	t.end()
	c.close()
	print("PARITY BEGIN big-map formal controller")
	var reply: Dictionary = Controller.create({"db": db, "scenario": "debug-big", "size": 160, "seed": 1})
	t.ok(reply.ok, "formal 160 controller created")
	if not reply.ok: return
	var big: Variant = reply.value
	t.begin("viewmodel/viewport-160")
	big.map_view.set_viewport(Rect2i(999, 999, 40, 25))
	t.eq(big.map_view.viewport, Rect2i(120, 135, 40, 25), "160 viewport clamps exactly")
	var units: Array = big.session.state.units.values()
	t.eq(units.filter(func(u: Dictionary) -> bool: return u.owner == "player").size(), 2, "debug player count")
	t.ok(units.filter(func(u: Dictionary) -> bool: return u.owner != "player").size() >= 2, "debug enemy count")
	var own: Dictionary = units.filter(func(u: Dictionary) -> bool: return u.owner == "player")[0]
	var enemy: Dictionary = units.filter(func(u: Dictionary) -> bool: return u.owner != "player")[0]
	t.ok(big.session.query.distance(own.pos, enemy.pos) > 100, "debug forces long-distance battle")
	var debug: Variant = load("res://game/ui/battle/debug_map.gd")
	t.eq(debug.setup(db, 160, 1), debug.setup(db, 160, 1), "same seed produces identical full debug setup")
	t.end()
	t.begin("controller/cursor-scroll-160")
	big.map_view.set_viewport(Rect2i(0, 0, 40, 25))
	big.snapshot()
	var moved: Dictionary = big.dispatch({"type": "cursor", "dx": 80, "dy": 60})
	t.eq(moved.dirty, "all", "viewport move invalidates visible fingerprint set")
	t.ok(big.map_view.viewport.has_point(Vector2i(moved.cursor.x, moved.cursor.y)), "cursor remains in viewport")
	t.eq(moved.cells.size(), 40 * 25, "only 1000 visible cells materialized")
	t.end()
	big.close()
