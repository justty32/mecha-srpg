extends RefCounted
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Lords = preload("res://game/ops/world/lords.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Invariants = preload("res://game/ops/sim/invariants.gd")

static func _new_event(t: RefCounted, loaded: Dictionary) -> bool:
	var created := F.create(loaded)
	if not F.ok(t, created, "lord E4 real start") or not F.ok(t, F.clear_coast(created.value), "clear original coast"): return false
	var f: Dictionary = created.value
	t.eq(f.s.patches.values().any(func(p: Dictionary) -> bool: return p.get("origin") == "event"), false, "開局不建事件塊，北岸新建永久淺蝕；去重、索引、pressure 排除；占格不覆寫、不連通取最大塊、無可用格記事件")
	var effect: Dictionary = f.script.blight.duplicate(); effect["cells"] = [{"x": 136, "y": 99}]
	t.eq(Lords.shift_blight(f.s, f.ctx, effect), {"ok": true, "value": false}, "invalid coast cell rejected")
	t.eq(Lords.shift_blight(f.s, f.ctx, f.script.blight), {"ok": true, "value": true}, "original coast shift")
	var id: String = "event:" + f.script.blight.area
	if not f.s.patches.has(id): t.ok(false, "event patch created"); return false
	var patch: Dictionary = f.s.patches[id]
	t.eq(patch.cells.size(), 9, "nine permanent event cells"); t.eq(patch.rift, "", "event patch has no rift"); t.eq(patch.origin, "event", "event origin retained")
	var since: Variant = patch.sinceDay; var count: int = f.s.log.size()
	t.eq(Lords.shift_blight(f.s, f.ctx, f.script.blight).value, true, "repeat shift succeeds without effect")
	t.eq(f.s.log.size(), count, "repeat shift has no event")
	if not F.ok(t, Blight.rebuild_blight_index(f.s), "rebuild event index"): return false
	var invariant := Invariants.check_invariants(f.s, loaded.world)
	if not F.ok(t, invariant, "event invariant query"): return false
	t.eq(invariant.value, [], "event patch preserves world invariants")
	if not F.ok(t, F.at_day(f, 1000), "event patch age"): return false
	t.eq(Blight.patch_depth(f.s, f.ctx, patch).value, "shallow", "event shallow depth does not age")
	t.eq(patch.sinceDay, since, "event since day unchanged")
	if not F.excluded_pressure(t, f, id): return false
	effect = f.script.blight.duplicate(); effect["area"] = "absent"
	t.eq(Lords.shift_blight(f.s, f.ctx, effect).value, false, "unknown event area rejected")
	effect = f.script.blight.duplicate(); effect["cells"] = [{"x": 129, "y": 97}]
	t.eq(Lords.shift_blight(f.s, f.ctx, effect).value, true, "already shifted valid cell remains idempotent")
	created = F.create(loaded)
	if not F.ok(t, created, "occupied coast fixture") or not F.ok(t, F.clear_coast(created.value), "occupied coast reset"): return false
	f = created.value
	f.s.patches["blocker"] = {"id": "blocker", "rift": "", "origin": "event", "depthOverride": "shallow", "map": f.script.blight.map, "cells": f.script.blight.cells.filter(func(c: Dictionary) -> bool: return c.x == 130), "sinceDay": 0}
	if not F.ok(t, Blight.rebuild_blight_index(f.s), "occupied coast index"): return false
	var before := Clone.clone_value(f.s.patches.blocker)
	if not F.ok(t, before, "blocker snapshot"): return false
	t.eq(Lords.shift_blight(f.s, f.ctx, f.script.blight).value, true, "occupied coast shifts free component")
	F.same(t, f.s.patches.blocker, before.value, "occupied event cells never overwritten")
	t.eq(f.s.patches[id].cells.size(), 3, "largest disconnected free component selected")
	created = F.create(loaded)
	if not F.ok(t, created, "fully occupied coast fixture") or not F.ok(t, F.clear_coast(created.value), "fully occupied reset"): return false
	f = created.value
	var cells := Clone.clone_value(f.script.blight.cells)
	if not F.ok(t, cells, "full coast cells clone"): return false
	f.s.patches["blocker"] = before.value.duplicate(); f.s.patches.blocker["cells"] = cells.value
	if not F.ok(t, Blight.rebuild_blight_index(f.s), "fully occupied index"): return false
	t.eq(Lords.shift_blight(f.s, f.ctx, f.script.blight).value, true, "no free cells is a recorded success")
	t.ok(not F.truthy(f.s.patches.get(id)), "no free cells creates no patch")
	t.ok(f.s.log.any(func(e: Dictionary) -> bool: return e.type == "WanchaoBlightSkipped"), "no free cells records skipped")
	count = f.s.log.size()
	t.eq(Lords.shift_blight(f.s, f.ctx, f.script.blight).value, true, "skipped retry succeeds")
	t.eq(f.s.log.size(), count, "skipped retry emits nothing")
	return true

static func _split_deep(t: RefCounted, loaded: Dictionary) -> bool:
	for outside: Array in [[{"x": 128, "y": 98}, {"x": 128, "y": 99}], [{"x": 128, "y": 97}, {"x": 132, "y": 97}], []]:
		var created := F.create(loaded)
		if not F.ok(t, created, "deep coast real fixture") or not F.ok(t, F.clear_coast(created.value), "deep coast clear") or not F.ok(t, F.at_day(created.value, 100), "deep coast old day"): return false
		var f: Dictionary = created.value
		var candidates: Array = f.s.rifts.values().filter(func(r: Dictionary) -> bool: return r.at.map == f.script.blight.map and not r.patches.is_empty())
		if candidates.is_empty(): t.ok(false, "original rift with core"); return false
		var rift: Dictionary = candidates[0]
		var core := Clone.clone_value(f.s.patches[rift.patches[0]])
		if not F.ok(t, core, "deep coast original core clone"): return false
		var prior: Array = rift.patches.duplicate()
		var copied := Clone.clone_value(f.script.blight.cells.slice(0, 7))
		if not F.ok(t, copied, "deep coast input cells clone"): return false
		var cells: Array = copied.value; cells.append_array(outside)
		f.s.patches["coast-deep"] = {"id": "coast-deep", "rift": rift.id, "map": f.script.blight.map, "cells": cells, "sinceDay": 0}
		rift.patches.append("coast-deep")
		if not F.ok(t, Blight.rebuild_blight_index(f.s), "deep coast rebuild") or not F.ok(t, load("res://game/ops/world/actors.gd").actors_daily3(f.s, f.ctx), "deep coast removes invalid ground actors"): return false
		var invariant := Invariants.check_invariants(f.s, loaded.world)
		if not F.ok(t, invariant, "deep coast invariant query"): return false
		t.eq(invariant.value, [], "deep coast before invariants")
		var before := F.coast_depths(f)
		if not F.ok(t, before, "deep coast before depths"): return false
		var total: int = Blight.blighted_cells(f.s)
		t.eq(F.depth_counts(before.value), {"clear": 2, "shallow": 0, "deep": 7, "core": 0}, "seven old deep coast cells")
		t.eq(Lords.shift_blight(f.s, f.ctx, f.script.blight).value, true, "北岸七格深蝕轉淺：保留殘格、刪空塊、拆斷塊，去重且 pressure 排除事件塊")
		var after := F.coast_depths(f)
		if not F.ok(t, after, "deep coast after depths"): return false
		t.eq(F.depth_counts(after.value), {"clear": 0, "shallow": 9, "deep": 0, "core": 0}, "nine new shallow coast cells")
		var event: Dictionary = f.s.patches["event:" + f.script.blight.area]
		t.eq(event.cells.size(), 9, "shift cell count"); t.eq(event.sinceDay, f.s.clock.day, "shift day recorded")
		t.eq(Blight.blighted_cells(f.s), total + 2, "shift adds two previously clear cells")
		var remainders: Array = rift.patches.filter(func(id: String) -> bool: return id not in prior).map(func(id: String) -> Dictionary: return f.s.patches[id])
		var rem_keys: Array = []; var rem_count := 0
		for patch: Dictionary in remainders:
			rem_count += patch.cells.size()
			for cell: Dictionary in patch.cells: rem_keys.append(Grid.cell_key(cell))
			t.ok(patch.sinceDay == 0 and Blight.patch_depth(f.s, f.ctx, patch).value == "deep", "remainder retains old deep age")
		var outside_keys: Array = outside.map(func(cell: Dictionary) -> String: return Grid.cell_key(cell)); outside_keys.sort(); rem_keys.sort()
		t.eq(rem_count, cells.size() - 7, "exact outside cell count retained"); t.eq(rem_keys, outside_keys, "exact outside cells retained")
		F.same(t, f.s.patches[core.value.id], core.value, "core unchanged"); t.eq(rift.patches[0], core.value.id, "core remains first")
		t.eq(rift.patches.filter(func(id: String) -> bool: return id in prior), prior, "all prior patch IDs retained")
		if outside.is_empty(): t.ok(F.undefined_field(f.s.patches, "coast-deep"), "empty old patch deleted"); t.eq("coast-deep" in rift.patches, false, "empty old patch link removed")
		invariant = Invariants.check_invariants(f.s, loaded.world)
		if not F.ok(t, invariant, "shifted coast invariant query"): return false
		t.eq(invariant.value, [], "shifted coast world invariants")
		var shifted := Clone.clone_value(f.s)
		if not F.ok(t, shifted, "shifted coast snapshot"): return false
		t.eq(Lords.shift_blight(f.s, f.ctx, f.script.blight).value, true, "deep shift retry succeeds")
		F.same(t, f.s, shifted.value, "deep shift retry preserves full graph")
		if not F.excluded_pressure(t, f, event.id): return false
	return true

static func run(t: RefCounted, _base: Dictionary, loaded: Dictionary) -> bool:
	return _new_event(t, loaded) and _split_deep(t, loaded)
