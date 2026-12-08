extends RefCounted

const State = preload("res://game/rules/state.gd")
const Ids = preload("res://game/core/ids.gd")
const Movement = preload("res://game/rules/movement.gd")

static func reachable(ctx: Dictionary, unit_id: String) -> Variant:
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	var start: Dictionary = u.pos
	var result := {Ids.cell_key(start.x, start.y): 0}
	var movable: Variant = Movement.can_move(ctx, unit_id)
	if State.failed(movable):
		return movable
	if not movable:
		return result
	var budget: Variant = Movement.movement_budget(ctx, unit_id)
	if State.failed(budget):
		return budget
	var loco: Variant = Movement.locomotion_of(ctx, unit_id)
	if State.failed(loco):
		return loco
	var occupied := {}
	for id: String in State.sorted_keys(ctx.s.units):
		if ctx.s.rt.unitStatus.get(id) in ["active", "derelict"]:
			var pos: Dictionary = ctx.s.units[id].pos
			var key := Ids.cell_key(pos.x, pos.y)
			if not occupied.has(key):
				occupied[key] = id
	var terrains := {}
	var queue := [{"cell": start, "cost": 0}]
	while not queue.is_empty():
		var current := _pop(queue)
		var cell: Dictionary = current.cell
		if current.cost != result[Ids.cell_key(cell.x, cell.y)]:
			continue
		for y: int in range(-1, 2):
			for x: int in range(-1, 2):
				if x == 0 and y == 0:
					continue
				var next := {"x": float(cell.x) + x, "y": float(cell.y) + y}
				if not State.in_bounds(ctx.s, next):
					continue
				var key := Ids.cell_key(next.x, next.y)
				if occupied.get(key, unit_id) != unit_id:
					continue
				var from := _terrain(ctx, cell, terrains)
				if State.failed(from):
					return from
				var dest := _terrain(ctx, next, terrains)
				if State.failed(dest):
					return dest
				var cost: Variant = Movement.terrain_cost(ctx, loco, from, dest)
				if State.failed(cost):
					return cost
				if cost == null:
					continue
				var total := float(current.cost) + float(cost)
				if total > budget.reachableBudget or total >= result.get(key, INF):
					continue
				result[key] = total
				_push(queue, {"cell": next, "cost": total})
	return result

static func _terrain(ctx: Dictionary, cell: Dictionary, terrains: Dictionary) -> Dictionary:
	var index := int(cell.y * ctx.s.map.width + cell.x)
	if not terrains.has(index):
		terrains[index] = State.terrain_at(ctx, cell)
	return terrains[index]

static func _less(a: Dictionary, b: Dictionary) -> bool:
	if a.cost != b.cost:
		return a.cost < b.cost
	if a.cell.y != b.cell.y:
		return a.cell.y < b.cell.y
	return a.cell.x < b.cell.x

static func _push(queue: Array, entry: Dictionary) -> void:
	var index := queue.size()
	queue.append(entry)
	while index > 0:
		var parent := (index - 1) >> 1
		if not _less(entry, queue[parent]):
			break
		queue[index] = queue[parent]
		index = parent
	queue[index] = entry

static func _pop(queue: Array) -> Dictionary:
	var first: Dictionary = queue[0]
	var last: Dictionary = queue.pop_back()
	if not queue.is_empty():
		var index := 0
		while index * 2 + 1 < queue.size():
			var child := index * 2 + 1
			if child + 1 < queue.size() and _less(queue[child + 1], queue[child]):
				child += 1
			if not _less(queue[child], last):
				break
			queue[index] = queue[child]
			index = child
		queue[index] = last
	return first
