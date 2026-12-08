extends RefCounted
const Grid = preload("res://game/ops/world/grid.gd")
const Move = preload("res://game/ops/world/move.gd")
const Places = preload("res://game/ops/world/places.gd")

static func estimate(s: Dictionary, ctx: Dictionary, map_id: String, cells: Array, initial_carry: float = 0) -> Dictionary:
	var grid: Dictionary = Grid.grid_of(ctx.world,map_id)
	var mover: Dictionary = Move.ship_mover(s,ctx)
	var rules: Dictionary = Places.world_rules(ctx)
	if not grid.ok or not mover.ok or not rules.ok: return {"days":INF,"fuel":INF}
	if not is_finite(float(mover.value.mp)) or mover.value.mp <= 0: return {"days":INF,"fuel":INF}
	var days: int = 0; var fuel: float = 0; var carry: float = initial_carry; var index: int = 0
	var previous: Dictionary = s.ship.pos.cell
	while index < cells.size():
		days += 1
		var mp: float = mover.value.mp+carry; var moved: bool = false; var deep: bool = false
		while index < cells.size():
			var cell: Dictionary = cells[index]
			var depth: String = s.maps.get(map_id,{}).get("known",{}).get(Grid.cell_key(cell),{}).get("blight",{}).get("depth","")
			var cost: Dictionary = Grid.step_cost(grid.value,mover.value,previous,cell,func(_at: Dictionary,terrain: float) -> float: return maxf(terrain,rules.value.grid.blightCost[depth]) if not depth.is_empty() else terrain)
			if not cost.ok or cost.value == null: return {"days":INF,"fuel":INF}
			if cost.value > mp: break
			mp -= cost.value; moved = true; deep = deep or depth in ["deep","core"]
			previous = cell; index += 1
		if moved and s.ship.hull.cur > 0: fuel += rules.value.travel.fuelPerDay*(2 if deep else 1)
		carry = mp
	return {"days":days,"fuel":fuel}

static func remaining(s: Dictionary, ctx: Dictionary) -> Variant:
	var path: Dictionary = s.ship.get("path",{})
	if path.is_empty() or path.has("lane") or not path.get("via",[]).is_empty() or path.legs.size() != 1 or path.legs[0].has("lane") or path.legs[0].map != s.ship.pos.map or not path.to.has("place"): return null
	var place: Variant = Places.place_def(s,ctx,path.to.place)
	if place == null or place.map != s.ship.pos.map: return null
	var footprint: Dictionary = Grid.footprint_of(place)
	var grid: Dictionary = Grid.grid_of(ctx.world,place.map)
	if not footprint.ok or not grid.ok: return null
	if not footprint.value.any(func(cell: Dictionary) -> bool: return not grid.value.dark[Grid.idx(grid.value,cell)] or s.maps.get(place.map,{}).get("known",{}).has(Grid.cell_key(cell))): return null
	var keys: Array = footprint.value.map(func(cell: Dictionary) -> String: return Grid.cell_key(cell))
	if Grid.cell_key(s.ship.pos.cell) in keys: return 0
	for i: int in path.cells.size():
		if Grid.cell_key(path.cells[i]) in keys:
			var result: Dictionary = estimate(s,ctx,place.map,path.cells.slice(0,i+1),s.ship.mpCarry)
			return result.days if is_finite(float(result.days)) else null
	return null
