extends RefCounted
const Result=preload("res://game/core/result.gd")

static func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func check(s: Dictionary,world: Variant,errors: Array) -> Dictionary:
	var indexed: Dictionary={}
	var grid: Script=load("res://game/ops/world/grid.gd")
	for rift: Dictionary in s.rifts.values():
		var core: Variant=s.patches.get(rift.patches[0] if not rift.patches.is_empty() else "")
		if rift.phase!="closed" and (core==null or core.map!=rift.at.map or not core.cells.any(func(c: Dictionary) -> bool: return grid.cell_key(c)==grid.cell_key(rift.at.cell))): errors.append("rift core missing at: "+rift.id)
		if rift.phase=="closed" and not rift.patches.is_empty(): errors.append("closed rift has patches: "+rift.id)
		var since: float=-INF
		for id: String in rift.patches:
			var patch: Variant=s.patches.get(id)
			if patch==null or patch.rift!=rift.id: errors.append("rift patch missing: %s/%s"%[rift.id,id])
			elif patch.sinceDay<since: errors.append("patch order: "+rift.id)
			else: since=patch.sinceDay
	for patch: Dictionary in s.patches.values():
		var rift: Variant=s.rifts.get(patch.rift)
		if patch.get("origin")=="event":
			if patch.rift!="" or patch.get("depthOverride")!="shallow": errors.append("invalid event patch: "+patch.id)
		elif rift==null or not patch.id in rift.patches: errors.append("orphan patch: "+patch.id)
		if patch.cells.is_empty() or not _finite_number(patch.sinceDay) or patch.sinceDay>s.clock.day: errors.append("invalid patch: "+patch.id)
		var map: Variant=null
		if world!=null and world.get_def("map",patch.map)!=null:
			var found: Dictionary=grid.grid_of(world,patch.map)
			if not Result.is_ok(found): return found
			map=found.value
		var keys: Dictionary={}
		for cell: Dictionary in patch.cells: keys[grid.cell_key(cell)]=true
		if keys.size()!=patch.cells.size(): errors.append("duplicate patch cells: "+patch.id)
		if (rift==null or rift.patches.is_empty() or rift.patches[0]!=patch.id) and patch.cells.size()>12: errors.append("oversize patch: "+patch.id)
		for cell: Dictionary in patch.cells:
			var key: String=grid.cell_key(cell)
			var full: String=patch.map+"/"+key
			var ref: Variant=s.maps.get(patch.map,{}).get("blight",{}).get(key)
			if indexed.has(full): errors.append("overlapping patches: "+full)
			indexed[full]=patch.id
			if ref==null or ref.patch!=patch.id or ref.rift!=patch.rift: errors.append("blight index mismatch: "+full)
			if map!=null:
				var passable: Dictionary=load("res://game/ops/world/patches.gd").blight_passable(map,cell)
				if not Result.is_ok(passable): return passable
				if not passable.value: errors.append("impassable patch cell: "+full)
		if map!=null and not patch.cells.is_empty():
			var seen: Dictionary={grid.cell_key(patch.cells[0]):true}
			var queue: Array=[patch.cells[0]]
			var i:=0
			while i<queue.size():
				var adjacent: Array=grid.neighbors(map,queue[i]); i+=1
				for cell: Dictionary in adjacent:
					var key: String=grid.cell_key(cell)
					if keys.has(key) and not seen.has(key): seen[key]=true; queue.append(cell)
			if seen.size()!=keys.size(): errors.append("disconnected patch: "+patch.id)
	for map: String in s.maps:
		for key: String in s.maps[map].blight:
			if indexed.get(map+"/"+key)!=s.maps[map].blight[key].patch: errors.append("orphan blight index: %s/%s"%[map,key])
	if world==null: return Result.success(null)
	if s.actors.size()>200: errors.append("actor population above 200")
	for id: String in s.actors:
		var actor: Dictionary=s.actors[id]
		if actor.id!=id or not _finite_number(actor.str) or actor.str<0 or not _finite_number(actor.mp) or actor.mp<=0: errors.append("invalid actor: "+id)
		if world.get_def("map",actor.pos.map)==null: errors.append("missing actor map: "+id)
		else:
			var passable: Dictionary=load("res://game/ops/world/actors.gd").actor_passable(s,{"world":world},actor,actor.pos.cell)
			if not Result.is_ok(passable): return passable
			if not passable.value: errors.append("actor impassable: "+id)
		if actor.get("lastPlanDay",0)>s.clock.day or actor.born>s.clock.day: errors.append("actor future: "+id)
	for map: String in s.maps:
		for key: String in s.maps[map].known:
			var known: Dictionary=s.maps[map].known[key]
			if known.day>s.clock.day: errors.append("known future: %s/%s"%[map,key])
			for actor: Dictionary in known.get("actorSnapshots",[]):
				if not actor.id in known.actors or actor.pos.map!=map or grid.cell_key(actor.pos.cell)!=key or actor.born>known.day: errors.append("known actor mismatch: %s/%s/%s"%[map,key,actor.id])
	if s.get("pendingEncounter") and (s.ship.pos.map!=s.pendingEncounter.loc.map or grid.cell_key(s.ship.pos.cell)!=grid.cell_key(s.pendingEncounter.loc.cell)): errors.append("ship moved during encounter")
	if world.get_def("map",s.ship.pos.map)==null: errors.append("missing ship map: "+s.ship.pos.map)
	else:
		var found: Dictionary=grid.grid_of(world,s.ship.pos.map)
		if not Result.is_ok(found): return found
		if not grid.in_bounds(found.value,s.ship.pos.cell): errors.append("ship outside map")
		else:
			var terrain: Dictionary=grid.terrain_at(found.value,s.ship.pos.cell)
			if not Result.is_ok(terrain): return terrain
			if (terrain.value.airCost if s.ship.hull.cur>0 else terrain.value.groundCost)==null: errors.append("ship on impassable cell")
	return Result.success(null)
