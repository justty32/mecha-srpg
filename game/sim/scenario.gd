extends RefCounted

const Canonical = preload("res://game/core/canonical_json.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Ids = preload("res://game/core/ids.gd")
const Rng = preload("res://game/core/rng.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Exits = preload("res://game/sim/exits.gd")
const Spawn = preload("res://game/sim/scenario_spawn.gd")


static func integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and floor(value) == value)


static func _valid(at: Dictionary, map: Dictionary) -> bool:
	return integer(at.get("x")) and integer(at.get("y")) and at.x >= 0 and at.y >= 0 and at.x < map.width and at.y < map.height


static func _cells(map: Dictionary) -> Dictionary:
	var glyphs: Array = []
	var size: int = int(map.width) * int(map.height)
	if map.cells is String:
		for glyph in map.cells:
			glyphs.append(glyph)
	else:
		var encoded := RegEx.create_from_string(r"[\x{0009}-\x{000D}\x{0020}\x{00A0}\x{1680}\x{2000}-\x{200A}\x{2028}\x{2029}\x{202F}\x{205F}\x{3000}\x{FEFF}]").sub(map.cells.rle, "", true)
		var pattern := RegEx.create_from_string(r"([1-9][0-9]*)([^0-9])")
		var consumed := 0
		for token in pattern.search_all(encoded):
			var count: float = token.get_string(1).to_float()
			if glyphs.size() + count > size:
				return Result.failure("RLE 超出地圖大小")
			consumed += token.get_string().length()
			for index in range(int(count)):
				glyphs.append(token.get_string(2))
		if consumed != encoded.length():
			return Result.failure("非法 RLE")
	if glyphs.size() != size or size == 0:
		return Result.failure("地圖格數不符")
	var cells: Array = []
	var width: int = int(map.width)
	for index in range(glyphs.size()):
		var glyph: String = glyphs[index]
		var terrain: Variant = map.legend.get(glyph)
		if terrain == null or terrain == "":
			return Result.failure("未知地圖 glyph：" + glyph)
		cells.append({"at": {"x": index % width, "y": floori(float(index) / width)}, "terrain": terrain})
	var features := Clone.clone_value(map.get("features", []))
	if not Result.is_ok(features):
		return features
	cells.append_array(features.value)
	return Result.success(cells)


static func scenario_to_setup(db: Variant, scenario: Variant, seed: Variant, opts: Dictionary = {}) -> Dictionary:
	var sc: Dictionary
	if scenario is String:
		var loaded: Dictionary = db.require_def("scenario", scenario)
		if not Result.is_ok(loaded):
			return loaded
		sc = loaded.value
	elif scenario is Dictionary:
		sc = scenario
	else:
		return Result.failure("非法情境")
	var map: Dictionary
	if sc.get("mapDef") != null and not Undefined.is_undefined(sc.mapDef):
		map = sc.mapDef
	else:
		var loaded: Dictionary = db.require_def("map", sc.map)
		if not Result.is_ok(loaded):
			return loaded
		map = loaded.value
	var map_cells := _cells(map)
	if not Result.is_ok(map_cells):
		return map_cells
	var cells: Array = map_cells.value
	var initialized := Rng.create_rng(seed)
	if not Result.is_ok(initialized):
		return initialized
	var rng: Dictionary = initialized.value
	var occupied: Dictionary = {}
	var slots: Array = sc.slots.keys()
	slots.sort_custom(Canonical._utf16_less)
	for slot in slots:
		for spawn in sc.slots[slot].units:
			if spawn.at is String and spawn.at == "zone":
				continue
			if not spawn.at is Dictionary or not _valid(spawn.at, map):
				return Result.failure("非法固定部署格")
			var key := Ids.cell_key(spawn.at.x, spawn.at.y)
			if occupied.has(key):
				return Result.failure("非法固定部署格")
			occupied[key] = true
	var units: Array = []
	var factions: Dictionary = {}
	var faction_defs: Dictionary = {}
	var allies: Dictionary = {}
	var profiles: Dictionary = {}
	var policies: Dictionary = {}
	for slot in slots:
		var loaded: Dictionary = db.require_def("faction", sc.slots[slot].faction)
		if not Result.is_ok(loaded):
			return loaded
		faction_defs[slot] = loaded.value
		factions[slot] = loaded.value.id
	for slot in slots:
		var entry: Dictionary = sc.slots[slot]
		var faction: Dictionary = faction_defs[slot]
		var peers: Array = []
		for peer in entry.get("allies", []):
			if peer not in peers:
				peers.append(peer)
		for other in slots:
			if other == slot or other in peers:
				continue
			var peer: Dictionary = faction_defs[other]
			if faction.relations.get(peer.id) == "ally" or peer.relations.get(faction.id) == "ally":
				peers.append(other)
		peers.sort_custom(Canonical._utf16_less)
		allies[slot] = peers
		var profile: Dictionary = {}
		if entry.get("ai", "") != "":
			var loaded: Dictionary = db.require_def("aiprofile", entry.ai)
			if not Result.is_ok(loaded):
				return loaded
			profile = loaded.value
		profiles[slot] = {"policy": profile.get("policy", "tactical"), "params": profile.get("params", {}).duplicate()}
		policies[slot] = {}
		for index in range(entry.units.size()):
			var spawn: Dictionary = entry.units[index]
			var pos: Dictionary
			if spawn.at is String and spawn.at == "zone":
				var available: Array = []
				for at in map.get("deployZones", {}).get(slot, []):
					if _valid(at, map) and not occupied.has(Ids.cell_key(at.x, at.y)):
						available.append(at)
				if available.is_empty():
					return Result.failure("部署區格數不足：" + slot)
				var drawn := Rng.next_int(rng, available.size())
				if not Result.is_ok(drawn):
					return drawn
				pos = available[drawn.value]
				occupied[Ids.cell_key(pos.x, pos.y)] = true
			else:
				pos = spawn.at
			var id := "%s-%d" % [slot, index]
			var unit := Spawn.build(db, sc.get("personStates", {}), spawn, id, slot, pos)
			if not Result.is_ok(unit):
				return unit
			units.append(unit.value.unit)
			if unit.value.has("policy"):
				policies[slot][id] = unit.value.policy
	var copied_objectives := Clone.clone_value(sc.objectives)
	if not Result.is_ok(copied_objectives):
		return copied_objectives
	var objectives: Array = copied_objectives.value
	for objective in objectives:
		var target: Variant = objective.params.get("target")
		if not target is String:
			continue
		var matches: Array = []
		for slot in slots:
			for index in range(sc.slots[slot].units.size()):
				var spawn: Dictionary = sc.slots[slot].units[index]
				if spawn.get("mech") == target or spawn.get("monster") == target:
					matches.append("%s-%d" % [slot, index])
		matches.sort_custom(Canonical._utf16_less)
		if not matches.is_empty():
			objective.params["units"] = matches
		elif units.any(func(unit: Dictionary) -> bool: return unit.id == target):
			objective.params["unit"] = target
		else:
			return Result.failure("objective 目標不存在：" + target)
	var setup_map: Dictionary = {"width": map.width, "height": map.height}
	if map.get("objects") is Array:
		var objects := Clone.clone_value(map.objects)
		if not Result.is_ok(objects):
			return objects
		setup_map["objects"] = objects.value
	var map_exits := Clone.clone_value(map.exits)
	if not Result.is_ok(map_exits):
		return map_exits
	setup_map.merge({"fill": cells[0].terrain, "cells": cells, "exits": map_exits.value})
	var exits: Variant = Exits.materialize_exits(map)
	if exits is Dictionary and exits.get("ok") == false and exits.has("error"):
		return exits
	if not Undefined.is_undefined(exits):
		setup_map["exitsBySlot"] = exits
	for key in ["deployZones", "globals"]:
		if map.get(key) is Dictionary:
			var copied := Clone.clone_value(map[key])
			if not Result.is_ok(copied):
				return copied
			setup_map[key] = copied.value
	var setup: Dictionary = {"id": sc.id, "factions": factions, "allies": allies, "map": setup_map,
		"units": units, "objectives": objectives}
	if sc.has("rules") and sc.rules != null and not Undefined.is_undefined(sc.rules):
		var copied := Clone.clone_value(sc.rules)
		if not Result.is_ok(copied):
			return copied
		setup["rules"] = copied.value
		setup["noRetreat"] = sc.rules.get("noRetreat", false)
	var rounds: Variant = opts.get("rounds")
	if rounds == null or Undefined.is_undefined(rounds):
		rounds = sc.get("rounds", Undefined.value())
	if not Undefined.is_undefined(rounds):
		if not integer(rounds) or rounds < 1:
			return Result.failure("rounds 必須是正整數")
		setup["maxRounds"] = rounds
	return Result.success({"scenario": sc.id, "setup": setup, "slotProfiles": profiles, "unitPolicies": policies})
