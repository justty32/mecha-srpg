extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")

static func glyphs(map: Dictionary) -> Array:
	var out: Array=[]
	if map.cells is String:
		for glyph: String in map.cells: out.append(glyph)
	else:
		var text: String=RegEx.create_from_string("\\s+").sub(map.cells.rle,"",true)
		for found: RegExMatch in RegEx.create_from_string("([1-9][0-9]*)([^0-9])").search_all(text):
			for i in int(found.get_string(1)): out.append(found.get_string(2))
	return out

static func reachable_hold_zone(ctx: Dictionary,map: Dictionary,player: Array) -> Dictionary:
	var terrain: Array=[]
	for glyph: String in glyphs(map):
		var definition: Dictionary=ctx.db.require_def("terrain",map.legend[glyph])
		if not Result.is_ok(definition): return definition
		terrain.append(definition.value)
	for feature: Dictionary in map.get("features",[]):
		var definition: Dictionary=ctx.db.require_def("terrain",feature.terrain)
		if not Result.is_ok(definition): return definition
		terrain[int(feature.at.y*map.width+feature.at.x)]=definition.value
	var enemy: Dictionary={}
	for cell: Dictionary in map.deployZones.enemy: enemy[int(cell.y*map.width+cell.x)]=true
	var classes: Dictionary={}
	for spawn: Dictionary in player:
		var tags: Array
		if spawn.get("mech"):
			var frame: Dictionary=ctx.db.require_def("frame",spawn.mech)
			if not Result.is_ok(frame): return frame
			tags=frame.value.tags
		else:
			var monster: Dictionary=ctx.db.require_def("monster",spawn.monster)
			if not Result.is_ok(monster): return monster
			var species: Dictionary=ctx.db.require_def("species",monster.value.species)
			if not Result.is_ok(species): return species
			tags=species.value.tags
		var movement: String="leg"
		for tag: String in tags:
			if ctx.db.registries.locomotion.has(tag): movement=tag; break
		classes[movement]=true
	var reachable: Dictionary={}
	for movement: String in classes:
		var queue: Array=map.deployZones.player.duplicate()
		var visited: Dictionary={}
		for cell: Dictionary in queue: visited[int(cell.y*map.width+cell.x)]=true
		var i:=0
		while i<queue.size():
			var at: Dictionary=queue[i]; i+=1
			var key: int=at.y*map.width+at.x
			if terrain[key].moveCost.get(movement)!=null and not enemy.has(key): reachable[key]=at
			for dx in range(-1,2):
				for dy in range(-1,2):
					var cell: Dictionary={"x":at.x+dx,"y":at.y+dy}
					var index: int=cell.y*map.width+cell.x
					if cell.x<0 or cell.x>=map.width or cell.y<0 or cell.y>=map.height or visited.has(index) or enemy.has(index): continue
					if terrain[index].moveCost.get(movement)==null: continue
					visited[index]=true; queue.append(cell)
	var cells: Array=reachable.values()
	var distance: Callable=func(c: Dictionary) -> int: return absi(c.x-int(floorf(map.width/2.0)))+absi(c.y-int(floorf(map.height/2.0)))
	cells.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return distance.call(a)<distance.call(b) if distance.call(a)!=distance.call(b) else a.y<b.y if a.y!=b.y else a.x<b.x)
	if cells.is_empty(): return Result.failure("hold zone has no reachable terrain")
	var center: Dictionary=cells[0]
	cells=cells.filter(func(c: Dictionary) -> bool: return maxi(absi(c.x-center.x),absi(c.y-center.y))<=2)
	cells.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.y<b.y if a.y!=b.y else a.x<b.x)
	return Result.success(cells)

static func add_battlefield(ctx: Dictionary,map: Dictionary,objectives: Array) -> Dictionary:
	var battlefield: Variant=ctx.db.get_def("map","map/playable-battlefield")
	if battlefield==null: return Result.success(null)
	var reserved: Dictionary={}
	for cells: Array in map.deployZones.values()+[map.exits]+map.get("exitsBySlot",{}).values():
		for c: Dictionary in cells: reserved["%d,%d"%[c.x,c.y]]=true
	for objective: Dictionary in objectives:
		if objective.params.get("zone") is Array:
			for c: Variant in objective.params.zone:
				if c is Dictionary and c.has("x") and c.has("y"): reserved["%d,%d"%[c.x,c.y]]=true
	var available: Array=[]
	for i in int(map.width*map.height):
		var c: Dictionary={"x":i%int(map.width),"y":int(floorf(i/float(map.width)))}
		if not reserved.has("%d,%d"%[c.x,c.y]): available.append(c)
	for object: Dictionary in battlefield.get("objects",[]):
		if not object.kind in ["pickup","debris"]: continue
		if available.is_empty(): break
		var cloned_added: Dictionary=Clone.clone_value(object)
		if not cloned_added.ok: return cloned_added
		var added: Dictionary=cloned_added.value; added["id"]="ops:"+object.id; added["at"]=available.pop_front()
		if not map.has("objects"): map["objects"]=[]
		map.objects.append(added)
	var features: Array=battlefield.get("features",[]).duplicate()
	if battlefield.cells is String:
		for i in battlefield.cells.length():
			var x: int=i%int(battlefield.width)
			var y: int=int(floorf(i/float(battlefield.width)))
			if features.any(func(f: Dictionary) -> bool: return f.at.x==x and f.at.y==y): continue
			var id: Variant=battlefield.legend.get(battlefield.cells[i])
			if not id: continue
			var terrain: Dictionary=ctx.db.require_def("terrain",id)
			if not Result.is_ok(terrain): return terrain
			if terrain.value.get("destructible") or "ruin" in terrain.value.tags: features.append({"at":{"x":x,"y":y},"terrain":terrain.value.id})
	for feature: Dictionary in features:
		if available.is_empty(): break
		var cloned_added: Dictionary=Clone.clone_value(feature)
		if not cloned_added.ok: return cloned_added
		var added: Dictionary=cloned_added.value; added["at"]=available.pop_front()
		if not map.has("features"): map["features"]=[]
		map.features.append(added)
	return Result.success(null)
