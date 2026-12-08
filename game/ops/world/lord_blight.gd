extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Patches = preload("res://game/ops/world/patches.gd")
const Blight = preload("res://game/ops/world/blight.gd")

static func _chunks(map: Dictionary, cells: Array) -> Array:
	var remaining: Dictionary = {}; var chunks: Array = []
	for c in cells: remaining[Grid.cell_key(c)] = c
	for c in cells:
		if not remaining.erase(Grid.cell_key(c)): continue
		var chunk: Array = [c]; var i := 0
		while i < chunk.size():
			for next in Grid.neighbors(map, chunk[i]):
				if remaining.erase(Grid.cell_key(next)): chunk.append(next)
			i += 1
		chunk.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.y < b.y or a.y == b.y and a.x < b.x); chunks.append(chunk)
	chunks.sort_custom(func(a: Array, b: Array) -> bool: return a.size() > b.size() or a.size() == b.size() and (a[0].y < b[0].y or a[0].y == b[0].y and a[0].x < b[0].x))
	return chunks

static func shift(s: Dictionary, ctx: Dictionary, effect: Dictionary) -> Dictionary:
	var script: Variant = null
	for c in load("res://game/ops/world/lords.gd").lord_scripts(ctx):
		if c.blight.area == effect.area: script = c; break
	if script == null or effect.to != "shallow": return Result.success(false)
	var flag: String = "blightShift:%s" % effect.area
	if s.flags.get(flag): return Result.success(true)
	var keys: Dictionary = {}
	for c in effect.cells: keys[Grid.cell_key(c)] = true
	if keys.size() != effect.cells.size() or effect.cells.size() != script.blight.cells.size() or not script.blight.cells.all(func(c: Dictionary) -> bool: return keys.has(Grid.cell_key(c))): return Result.success(false)
	var map := Grid.grid_of(ctx.world, script.blight.map)
	if not Result.is_ok(map): return map
	for c in effect.cells:
		var passable := Patches.blight_passable(map.value, c)
		if not Result.is_ok(passable): return passable
		if not passable.value: return Result.success(false)
	var cities: Dictionary = {}
	for p in Places.all_places(s, ctx):
		if p.map != map.value.id or p.kind != "city": continue
		var cells := Grid.footprint_of(p)
		if not Result.is_ok(cells): return cells
		for c in cells.value: cities[Grid.cell_key(c)] = true
	var index: Dictionary = s.maps[map.value.id].blight; var available: Array = []
	for c in effect.cells:
		var key := Grid.cell_key(c)
		if cities.has(key): continue
		var ref: Variant = index.get(key); var patch: Variant = s.patches.get(ref.patch) if ref != null else null
		var list: Array = s.rifts.get(patch.rift, {}).get("patches", []) if patch != null else []
		if ref == null or patch != null and patch.get("depthOverride") != "shallow" and (list.is_empty() or list[0] != patch.id): available.append(c)
	var chunks := _chunks(map.value, available); var cells: Array = chunks[0] if not chunks.is_empty() else []
	s.flags[flag] = 1
	if cells.is_empty():
		var e: Dictionary = ctx.emit.call("WanchaoBlightSkipped", {"area": effect.area, "cells": 0})
		return Result.success(true) if Result.is_ok(e) else e
	var id: String = "event:%s" % effect.area
	if s.patches.has(id): return Result.failure("event patch collision: %s" % id)
	var changed: Dictionary = {}; var sources: Dictionary = {}
	for c in cells:
		var key := Grid.cell_key(c); changed[key] = true
		if index.has(key): sources[index[key].patch] = true
	for source in sources:
		var patch: Dictionary = s.patches[source]; var rift: Dictionary = s.rifts[patch.rift]
		var replacements: Array = []; var parts := _chunks(map.value, patch.cells.filter(func(c: Dictionary) -> bool: return not changed.has(Grid.cell_key(c))))
		for i in parts.size():
			var part: Dictionary = patch if i == 0 else patch.duplicate()
			if i != 0:
				var pid := Ids.next_id(s, "patch")
				if not Result.is_ok(pid): return pid
				part["id"] = pid.value
			part["cells"] = parts[i]; s.patches[part.id] = part; replacements.append(part.id)
		var at: int = rift.patches.find(source); rift.patches.remove_at(at)
		for i in replacements.size(): rift.patches.insert(at + i, replacements[i])
		if parts.is_empty(): s.patches.erase(source)
	var cloned := Clone.clone_value(cells)
	if not Result.is_ok(cloned): return cloned
	s.patches[id] = {"id": id, "rift": "", "map": map.value.id, "cells": cloned.value, "sinceDay": s.clock.day, "origin": "event", "depthOverride": "shallow"}
	var rebuilt := Blight.rebuild_blight_index(s)
	if not Result.is_ok(rebuilt): return rebuilt
	var e: Dictionary = ctx.emit.call("WanchaoBlightShift", {"area": effect.area, "patch": id, "cells": cells.size()})
	return Result.success(true) if Result.is_ok(e) else e
