extends RefCounted
const Clone = preload("res://game/core/clone_state.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Patches = preload("res://game/ops/world/patches.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Places = preload("res://game/ops/world/places.gd")
const Rifts = preload("res://game/ops/world/rifts.gd")
const Pressure = preload("res://game/ops/world/pressure.gd")

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var initial := Clone.clone_value(base.s)
	if not initial.ok: t.ok(false, "blight initial clone"); return false
	var s: Dictionary = initial.value; var ctx: Dictionary = load("res://game/ops/content/start.gd").create_ops_ctx(s, loaded.db, loaded.world)
	var added := Fixture.add_rift(s, ctx, {"phase": "anchored"})
	t.ok(added.ok, "test rift initializes")
	if not added.ok: return false
	var r: Dictionary = added.value
	for n in 12:
		var grown := Patches.grow_patch(s, ctx, r); t.ok(grown.ok, "patch grows")
		if not grown.ok: return false
	var map := Grid.grid_of(ctx.world, r.at.map)
	t.ok(map.ok, "rift map loaded")
	for id in r.patches.slice(1):
		var p: Dictionary = s.patches[id]; t.ok(p.cells.size() > 0 and p.cells.size() <= 12, "patch size constrained")
		var owned: Dictionary = {}
		for c in p.cells:
			owned[Grid.cell_key(c)] = true
			var terrain := Grid.terrain_at(map.value, c)
			t.ok(terrain.ok and terrain.value.id.get_slice("/", terrain.value.id.get_slice_count("/") - 1) not in ["tidesea", "cloudwall"], "patch passable terrain")
		var seen := {Grid.cell_key(p.cells[0]): true}; var queue: Array = [p.cells[0]]; var i := 0
		while i < queue.size():
			for c in Grid.neighbors(map.value, queue[i]):
				var key := Grid.cell_key(c)
				if owned.has(key) and not seen.has(key): seen[key] = true; queue.append(c)
			i += 1
		t.eq(seen.size(), p.cells.size(), "patch connected")
	t.ok(r.patches.size() > 1, "growth produced patches")
	var core: Dictionary = s.patches[r.patches[0]]; t.eq(Blight.patch_depth(s, ctx, core).value, "core", "first patch always core")
	var young: Dictionary = s.patches[r.patches[1]]; t.eq(Blight.patch_depth(s, ctx, young).value, "shallow", "new patch shallow")
	t.ok(Fixture.day(s, ctx, 56).ok, "advance depth age")
	t.eq(Blight.patch_depth(s, ctx, young).value, "deep", "old patch deep")
	var order: Array = r.patches.duplicate()
	t.eq(Patches.remove_patch(s, ctx, order.back()).value, true, "remove youngest patch")
	t.eq(r.patches, order.slice(0, order.size() - 1), "LIFO preserves ordered prefix")
	var index_copy := Clone.clone_value(s.maps[r.at.map].blight)
	if not index_copy.ok: t.ok(false, "blight index clone"); return false
	var index: Dictionary = index_copy.value
	t.eq(Blight.rebuild_blight_index(s).ok, true, "rebuild index")
	t.eq(Compare.first_difference(s.maps[r.at.map].blight, index), "", "rebuilt index matches")
	var core_copy := Clone.clone_value(core)
	if not core_copy.ok: t.ok(false, "blight overlap clone"); return false
	var duplicate: Dictionary = core_copy.value; duplicate["id"] = "overlap"; s.patches["overlap"] = duplicate
	t.eq(Blight.rebuild_blight_index(s).ok, false, "overlap index rejected")
	s.patches.erase("overlap")
	t.eq(Blight.rebuild_blight_index(s).ok, true, "index repairs")
	var rng: Dictionary = s.rng.duplicate(); t.eq(Pressure.poisson(s.rng, 0).value, 0, "poisson zero"); t.eq(s.rng, rng, "zero Poisson keeps RNG")
	t.eq(Pressure.poisson(s.rng, -1).ok, false, "Poisson negative rejected")
	for outcome in ["anchor-killed", "anchor-captured"]:
		var state_copy := Clone.clone_value(base.s)
		if not state_copy.ok: t.ok(false, "blight battle fixture clone"); return false
		var state: Dictionary = state_copy.value; var context: Dictionary = load("res://game/ops/content/start.gd").create_ops_ctx(state, loaded.db, loaded.world)
		var rr := Fixture.add_rift(state, context, {"phase": "anchored", "anchorAge": 3})
		t.ok(rr.ok, "battle rift init")
		if not rr.ok: return false
		Fixture.day(state, context, 3); t.ok(Rifts.on_battle_rift(state, context, rr.value.id, outcome).ok, "anchor removed")
		t.eq(rr.value.phase, "unanchored", "battle changes phase")
		Fixture.day(state, context, 14); t.ok(Rifts.rifts_daily2(state, context).ok, "unattended rift reanchors"); t.ok(Rifts.rifts_daily2(state, context).ok, "same tide repeat")
		t.eq(rr.value.phase, "anchored", "reanchored"); t.eq(rr.value.fedCount, 1, "fed once"); t.eq(rr.value.anchorAge, 3, "anchor age retained")
	return true
