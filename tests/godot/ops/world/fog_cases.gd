extends RefCounted
const Start = preload("res://game/ops/content/start.gd")
const Fog = preload("res://game/ops/world/fog.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Effects = preload("res://game/ops/content/opseffect.gd")
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Loc = preload("res://game/ops/war/loc.gd")

static func _known(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var initial := Clone.clone_value(base.s)
	if not initial.ok: t.ok(false, "fog initial clone"); return false
	var s: Dictionary = initial.value; var ctx := Start.create_ops_ctx(s, loaded.db, loaded.world)
	var rift := Fixture.add_rift(s, ctx)
	if not rift.ok: t.ok(false, "fog original rift fixture"); return false
	var near_copy := Clone.clone_value(s.ship.pos)
	if not near_copy.ok: t.ok(false, "fog near clone"); return false
	var near: Dictionary = near_copy.value
	var far_copy := Clone.clone_value(rift.value.at)
	if not far_copy.ok: t.ok(false, "fog far clone"); return false
	var far: Dictionary = far_copy.value; far["cell"] = {"x": 20, "y": 20}
	s.actors["seen"] = {"id": "seen", "kind": "patrol", "faction": "base:faction/migrant-crew", "pos": near, "mp": 60, "goal": {"type": "idle"}, "str": 10, "stance": "neutral", "born": 0, "flags": []}
	var hidden_copy := Clone.clone_value(s.actors.seen)
	if not hidden_copy.ok: t.ok(false, "fog hidden actor clone"); return false
	s.actors["hidden"] = hidden_copy.value; s.actors.hidden["id"] = "hidden"; s.actors.hidden["pos"] = far
	t.ok(Fog.refresh_fog(s, ctx).ok, "fog refresh real world")
	for map_id in s.maps:
		var visible := Fog.visible_cells(s, ctx, map_id)
		t.ok(visible.ok, "visible cells")
		for key in s.maps[map_id].known:
			var known: Dictionary = s.maps[map_id].known[key]
			t.eq(known.day, s.clock.day, "known timestamp"); t.ok(visible.value.has(key), "known observed subset")
			for actor in known.get("actorSnapshots", []):
				t.eq(actor.pos.map, map_id, "snapshot map"); t.eq(Grid.cell_key(actor.pos.cell), key, "snapshot cell"); t.eq(Compare.first_difference(actor, s.actors[actor.id]), "", "snapshot observed truth")
			var parsed := Grid.parse_cell_key(key)
			if not parsed.ok: t.ok(false, "known fog key parses"); return false
			var blight := Blight.blight_at(s, ctx, {"map": map_id, "cell": parsed.value, "region": ""})
			if not blight.ok: t.ok(false, "known fog original blight query"); return false
			# blight_at 的 nullable Result 是來源 undefined 接縫；快照 own null 仍須失敗。
			var expected: Variant = Undefined.value() if blight.value == null else blight.value
			t.eq(Compare.first_difference(known.get("blight", Undefined.value()), expected), "", "known blight equals observed current truth")
	t.eq(Fog.known_actors(s).any(func(a: Dictionary) -> bool: return a.actor.id == "hidden"), false, "far actor hidden")
	s.actors.seen["pos"] = far
	var sightings: Array = Fog.known_actors(s).filter(func(a: Dictionary) -> bool: return a.actor.id == "seen")
	t.eq(sightings[0].actor.pos, near, "old sighting does not leak current position")
	t.eq(Fog.reveal(s, ctx, {"cell": far, "radius": 0, "days": 1}).value, true, "reveal far cell")
	t.ok(Fog.known_actors(s).any(func(a: Dictionary) -> bool: return a.actor.id == "hidden"), "revealed far actor")
	var revealed: Array = Fog.known_actors(s).filter(func(a: Dictionary) -> bool: return a.actor.id == "seen")
	t.ok(not revealed.is_empty(), "moved actor revealed at new position")
	if revealed.is_empty(): return false
	t.eq(Compare.first_difference(revealed[0].actor.pos, far), "", "revealed seen actor uses new true position")
	t.eq(s.maps[near.map].known[Grid.cell_key(near.cell)].actors.has("seen"), false, "new sighting removes prior shadow")
	Fixture.day(s, ctx, 1); t.eq(Fog.visible_cells(s, ctx, far.map).value.has(Grid.cell_key(far.cell)), false, "reveal expires")
	return true

static func _effects(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var copied := Clone.clone_value(base.s)
	if not copied.ok: t.ok(false, "actor effects independent original fixture"); return false
	var s: Dictionary = copied.value; var ctx := Start.create_ops_ctx(s, loaded.db, loaded.world)
	var at := Loc.place_loc(s, ctx, "place/dhaka")
	if not at.ok: t.ok(false, "actor effect original Dhaka location"); return false
	var spawned := Effects.apply_ops_effect(s, ctx, {"spawnActor": {"kind": "patrol", "at": at.value, "faction": "base:faction/migrant-crew"}})
	t.ok(spawned.ok and spawned.value == true, "actor effect spawnActor accepts loaded data")
	if not spawned.ok or spawned.value != true: return false
	var actor: Dictionary = s.actors.values().back()
	var changed := Effects.apply_ops_effect(s, ctx, {"setGoal": {"actor": actor.id, "goal": {"type": "goto", "target": at.value}}})
	t.ok(changed.ok and changed.value == true, "actor effect setGoal accepts actual spawned actor")
	if not changed.ok or changed.value != true: return false
	t.eq(actor.goal.type, "goto", "actor effect mutates original actor goal")
	var before_copy := Clone.clone_value(s)
	if not before_copy.ok: t.ok(false, "fog before-state clone"); return false
	var before: Dictionary = before_copy.value
	t.eq(Effects.apply_ops_effect(s, ctx, {"setGoal": {"actor": "missing", "goal": {"type": "idle"}}}).value, false, "missing actor effect rejected")
	t.eq(Compare.first_difference(s, before), "", "rejected actor effect unchanged")
	var reveal := Effects.apply_ops_effect(s, ctx, {"reveal": {"cell": at.value, "radius": 1, "days": 2}})
	t.ok(reveal.ok and reveal.value == true, "actor effect reveal accepts loaded data")
	if not reveal.ok or reveal.value != true: return false
	t.eq(Effects.apply_ops_effect(s, ctx, {"reveal": {"cell": at.value, "radius": 1, "days": 0}}).value, false, "invalid reveal rejected")
	return true

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	return _known(t, base, loaded) and _effects(t, base, loaded)
