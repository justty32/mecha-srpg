extends RefCounted

const Run = preload("res://game/sim/run.gd")

static func setup(db: Variant, size: int, seed: int) -> Dictionary:
	if size < 8:
		return {"ok": false, "error": "大地圖邊長必須至少為 8"}
	var built: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", seed)
	if not built.ok: return built
	var sim: Dictionary = built.value
	var terrain: Array = db.all("terrain").filter(func(t: Dictionary) -> bool: return t.onEnter.is_empty() and t.onTurnStart.is_empty() and t.moveCost.values().any(func(cost: Variant) -> bool: return cost != null))
	if terrain.is_empty(): return {"ok": false, "error": "內容包缺少可用地形"}
	var floor: Dictionary = terrain[0]
	for item: Dictionary in terrain:
		if not item.blocksLos and item.moveCost.values().all(func(cost: Variant) -> bool: return cost != null):
			floor = item
			break
	var cells: Array = []
	for y: int in range(size):
		for x: int in range(size):
			var index: int = posmod(floori(x / 8.0) + floori(y / 8.0) + seed, terrain.size())
			cells.append({"at": {"x": x, "y": y}, "terrain": terrain[index].id})
	var players: Array = sim.setup.units.filter(func(u: Dictionary) -> bool: return u.owner == "player").slice(0, 2)
	var enemies: Array = sim.setup.units.filter(func(u: Dictionary) -> bool: return u.owner != "player").slice(0, 2)
	for index: int in range(players.size()): players[index].pos = {"x": 1, "y": 1 + index * 2}
	for index: int in range(enemies.size()): enemies[index].pos = {"x": size - 2, "y": size - 2 - index * 2}
	for unit: Dictionary in players + enemies:
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2): cells[(unit.pos.y + dy) * size + unit.pos.x + dx].terrain = floor.id
	sim.scenario = null
	sim.setup.id = "debug-%s-%s" % [size, seed]
	sim.setup.units = players + enemies
	sim.setup.map = {"width": size, "height": size, "fill": floor.id, "cells": cells, "exits": [{"x": 0, "y": 0}, {"x": size - 1, "y": size - 1}]}
	return {"ok": true, "value": sim}
