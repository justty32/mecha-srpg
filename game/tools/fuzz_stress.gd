extends RefCounted
const Rng = preload("res://game/core/rng.gd")
const Rules = preload("res://game/rules/index.gd")

static func apply(db: Variant, seed: Variant, units: Array) -> Dictionary:
	var created := Rng.create_rng(seed, 803)
	if not created.ok: return created
	var rng: Dictionary = created.value
	var integer: Callable = func(lo: int, hi: int) -> int: return lo + int(Rng.next_int(rng, hi - lo + 1).value)
	if integer.call(1, 100) > 30: return {"ok": true, "value": null}
	var ids: Array = []
	for kind: String in ["frame", "component", "person", "species"]:
		for def: Dictionary in db.all(kind):
			for pool: Dictionary in def.pools:
				if pool.id not in ids: ids.append(pool.id)
	ids.sort()
	for unit: Dictionary in units:
		if integer.call(1, 100) > 40: continue
		if not ids.is_empty():
			var pools: Dictionary = {}
			for _i: int in integer.call(1, 2): pools[ids[integer.call(0, ids.size() - 1)]] = integer.call(0, 300)
			unit["pools"] = pools
		var probe: Dictionary = unit.duplicate(true)
		probe.merge({"pos": {"x": 0, "y": 0}, "persons": []}, true)
		var battle: Dictionary = Rules.create_battle(db, {"id": "fuzz-stress-probe", "map": {"width": 1, "height": 1, "fill": db.ids("terrain")[0], "exits": []}, "units": [probe], "objectives": []}, 1)
		if not battle.ok: return battle
		var ctx := {"db": db, "s": battle.value}
		var parts: Dictionary = {}
		for part: Dictionary in Rules.part_defs(ctx, unit.id):
			if "core" in part.functions or integer.call(0, 1) == 0: continue
			var defs: Array = Rules.layer_defs(ctx, unit.id, part.id)
			var layers: Array = []
			for def: Dictionary in defs:
				var hp: float = 0 if integer.call(0, 3) == 0 else floor(def.hp * integer.call(1, 100) / 100)
				layers.append({"hp": hp, "broken": hp <= 0})
			var structural: Array = []
			for i: int in defs.size():
				if defs[i].structural: structural.append(i)
			parts[part.id] = {"layers": layers, "broken": not structural.is_empty() and structural.all(func(i: int) -> bool: return layers[i].broken)}
		if not parts.is_empty(): unit["parts"] = parts
	return {"ok": true, "value": null}
