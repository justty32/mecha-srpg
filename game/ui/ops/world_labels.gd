extends RefCounted

static func anchors(grid: Dictionary) -> Array:
	var visited: Dictionary = {}; var largest: Dictionary = {}; var width: int = int(grid.width)
	for start: int in grid.region.size():
		var region: int = int(grid.region[start])
		if region == 0 or visited.has(start): continue
		var cells: Array = [start]; visited[start] = true; var head: int = 0
		while head < cells.size():
			var cell: int = int(cells[head]); head += 1
			var x: int = cell % width; var y: int = cell / width
			for at: Vector2i in [Vector2i(x-1,y),Vector2i(x+1,y),Vector2i(x,y-1),Vector2i(x,y+1)]:
				if at.x < 0 or at.y < 0 or at.x >= width or at.y >= int(grid.height): continue
				var next: int = at.y*width+at.x
				if not visited.has(next) and int(grid.region[next]) == region: visited[next] = true; cells.append(next)
		if cells.size() > largest.get(region,[]).size(): largest[region] = cells
	var out: Array = []; var ids: Array = largest.keys(); ids.sort()
	for region: int in ids:
		var cells: Array = largest[region]; var center := Vector2.ZERO
		for cell: int in cells: center += Vector2(cell % width,cell / width)
		center /= cells.size()
		var best: int = int(cells[0]); var score: float = INF
		for cell: int in cells:
			var distance: float = center.distance_squared_to(Vector2(cell % width,cell / width))
			if distance < score or distance == score and cell < best: best = cell; score = distance
		out.append({"id":grid.regionKeys[region],"at":{"x":best % width,"y":best / width}})
	return out
