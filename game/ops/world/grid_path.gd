extends RefCounted
const Result = preload("res://game/core/result.gd")
const Grid = preload("res://game/ops/world/grid.gd")

static func _before(a: Dictionary, b: Dictionary) -> bool:
	return a.f < b.f or a.f == b.f and a.i < b.i

static func _push(items: Array, item: Dictionary) -> void:
	var i := items.size()
	items.append(item)
	while i > 0:
		var parent := (i - 1) >> 1
		if not _before(item, items[parent]):
			break
		items[i] = items[parent]; i = parent
	items[i] = item

static func _pop(items: Array) -> Dictionary:
	var result: Dictionary = items[0]
	var last: Dictionary = items.pop_back()
	if not items.is_empty():
		var i := 0
		while 2 * i + 1 < items.size():
			var child := 2 * i + 1
			if child + 1 < items.size() and _before(items[child + 1], items[child]):
				child += 1
			if not _before(items[child], last):
				break
			items[i] = items[child]; i = child
		items[i] = last
	return result

static func find_path(map: Dictionary, from: Dictionary, to: Dictionary, mover: Dictionary, cost: Callable) -> Dictionary:
	if not Grid.in_bounds(map, from) or not Grid.in_bounds(map, to):
		return Result.success(null)
	var mp: Variant = mover.get("mp")
	if not (mp is int or mp is float) or not mp > 0 or not is_finite(float(mp)):
		return Result.failure("mp must be positive and finite")
	var length: int = map.base.size(); var costs: Array = []; var minimum := INF
	for i in length:
		var value := Grid.entry_cost(map, mover, {"x": i % int(map.width), "y": int(floor(float(i) / map.width))}, cost)
		if not Result.is_ok(value):
			return value
		costs.append(INF if value.value == null else value.value)
		if value.value != null:
			minimum = minf(minimum, minf(value.value, floor(float(value.value) * 1.4 + 0.5) / 1.4))
	var start := Grid.idx(map, from); var goal := Grid.idx(map, to)
	if not is_finite(float(costs[start])) or not is_finite(float(costs[goal])):
		return Result.success(null)
	if start == goal:
		return Result.success({"cells": [], "cost": 0, "days": 0})
	var distance: Array = []; distance.resize(length); distance.fill(INF)
	var parent: Array = []; parent.resize(length); parent.fill(-1)
	var open: Array = []; var scale := minimum / 10.0
	distance[start] = 0
	_push(open, {"i": start, "g": 0, "f": Grid.octile(from, to) * scale})
	while not open.is_empty():
		var current := _pop(open)
		if current.g != distance[current.i]:
			continue
		if current.i == goal:
			var cells: Array = []; var i := goal
			while i != start:
				cells.append({"x": i % int(map.width), "y": int(floor(float(i) / map.width))})
				i = parent[i]
			cells.reverse()
			return Result.success({"cells": cells, "cost": current.g, "days": ceil(float(current.g) / mover.mp)})
		var cx: int = int(current.i) % int(map.width); var cy: int = int(floor(float(current.i) / map.width))
		for y in range(maxi(0, cy - 1), mini(int(map.height) - 1, cy + 1) + 1):
			for x in range(maxi(0, cx - 1), mini(int(map.width) - 1, cx + 1) + 1):
				if x == cx and y == cy:
					continue
				var i: int = y * int(map.width) + x; var base: float = costs[i]
				var g: float = float(current.g) + (floor(base * 1.4 + 0.5) if x != cx and y != cy else base)
				if g >= distance[i]:
					continue
				distance[i] = g; parent[i] = current.i
				_push(open, {"i": i, "g": g, "f": g + Grid.octile({"x": x, "y": y}, to) * scale})
	return Result.success(null)
