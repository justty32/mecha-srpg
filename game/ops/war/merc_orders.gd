extends RefCounted

static func order_done(order: Dictionary, result: Dictionary) -> bool:
	var p: Dictionary = order.params
	var target: Variant = p.get("unit", p.get("target"))
	var targets: Array = result.units.filter(func(u: Dictionary) -> bool: return u.id == target or u.state.frame == target or (p.get("units") is Array and p.units.has(u.id)))
	if order.kind == "killTarget": return not targets.is_empty() and targets.all(func(u: Dictionary) -> bool: return u.status == "dead")
	if order.kind == "capture": return targets.any(func(u: Dictionary) -> bool: return u.status == "captured" and u.state.owner == "player")
	if ["reachExit", "escort"].has(order.kind): return not targets.is_empty() and targets.all(func(u: Dictionary) -> bool: return u.status == "retreated")
	if order.kind == "eliminate": return result.units.filter(func(u: Dictionary) -> bool: return u.state.owner == "enemy").all(func(u: Dictionary) -> bool: return ["dead", "captured", "retreated", "derelict-lost"].has(u.status))
	if order.kind == "survive": return result.rounds >= float(p.rounds) and result.units.any(func(u: Dictionary) -> bool: return u.state.owner == "player" and u.status != "dead")
	var positions: Dictionary = {}
	for u: Dictionary in result.units: positions[u.id] = u.state.pos.duplicate()
	var moved: Array = []
	for e: Dictionary in result.get("events", []):
		if e.type == "Moved" and e.payload.get("unit") is String and e.payload.get("from") is Array and not moved.has(e.payload.unit):
			moved.append(e.payload.unit); positions[e.payload.unit] = {"x": float(e.payload.from[0]), "y": float(e.payload.from[1])}
	var enemy_x: float = -INF
	for u: Dictionary in result.units:
		if u.state.owner == "enemy": enemy_x = max(enemy_x, positions[u.id].x)
	var zone: Variant = p.get("zone") if p.get("zone") is Array else null
	var removed: Array = []
	var held: int = 0
	for e: Dictionary in result.get("events", []):
		if e.type == "Moved" and e.payload.get("unit") is String and e.payload.get("to") is Array: positions[e.payload.unit] = {"x": float(e.payload.to[0]), "y": float(e.payload.to[1])}
		if ["UnitDied", "Retreated", "UnitRetreated", "Captured", "UnitCaptured", "MechLost"].has(e.type) and e.payload.get("unit") is String: removed.append(e.payload.unit)
		if e.type != "RoundEnd": continue
		var player: bool = false
		var enemy: bool = false
		for u: Dictionary in result.units:
			var pos: Variant = positions.get(u.id)
			if removed.has(u.id) or pos == null: continue
			var inside: bool = pos.x == enemy_x if zone == null else zone.any(func(c: Dictionary) -> bool: return c.x == pos.x and c.y == pos.y)
			if inside:
				if u.state.owner == "player": player = true
				if u.state.owner == "enemy": enemy = true
		held = held + 1 if player and not enemy else 0
		if held >= float(p.rounds): return true
	return false
