extends RefCounted
const Rng = preload("res://game/core/rng.gd")
const Run = preload("res://game/sim/run.gd")
const Stress = preload("res://game/tools/fuzz_stress.gd")
var rng: Dictionary
var error: String = ""

func integer(lo: int, hi: int) -> int:
	var sampled := Rng.next_int(rng, hi - lo + 1)
	if not sampled.ok: error = sampled.error; return lo
	return lo + int(sampled.value)

func pick(values: Array) -> Variant:
	if values.is_empty(): error = "抽樣池為空"; return null
	return values[integer(0, values.size() - 1)]

static func generate(db: Variant, seed: Variant, mode: String) -> Dictionary:
	var created := Rng.create_rng(seed, 801)
	if not created.ok: return created
	var generator := new()
	generator.rng = created.value
	return generator._generate(db, seed, mode)

func _generate(db: Variant, seed: Variant, mode: String) -> Dictionary:
	if mode == "scenario": return Run.scenario_to_setup(db, pick(db.ids("scenario")), seed)
	var large: bool = integer(1, 100) <= 5
	var width: int = integer(40, 64) if large else integer(3, 24)
	var height: int = integer(40, 64) if large else integer(3, 24)
	var terrains: Array = db.ids("terrain")
	var factions: Array = db.ids("faction")
	var cells: Array = []
	for i: int in width * height: cells.append({"at": {"x": i % width, "y": i / width}, "terrain": pick(terrains if integer(0, 3) == 0 else terrains.slice(0, 3))})
	var exits: Array = []
	for cell: Dictionary in cells:
		if (cell.at.x == 0 or cell.at.y == 0 or cell.at.x == width - 1 or cell.at.y == height - 1) and integer(0, 3) == 0: exits.append(cell.at.duplicate())
	var slots: Array = []
	for i: int in integer(2, 4): slots.append("s%d" % i)
	var allies: Dictionary = {}
	for slot: String in slots: allies[slot] = []
	for i: int in slots.size():
		for j: int in range(i + 1, slots.size()):
			if (i != 0 or j != 1) and integer(0, 3) == 0: allies[slots[i]].append(slots[j]); allies[slots[j]].append(slots[i])
	var units: Array = []
	var count: int = integer(slots.size(), mini(12, cells.size()))
	var compact: bool = integer(1, 100) <= 70
	var side: int = int(ceil(sqrt(count))) * 2 + 2
	var window_width: int = mini(width, side)
	var window_height: int = mini(height, side)
	var left: int = integer(0, width - window_width) if compact else 0
	var top: int = integer(0, height - window_height) if compact else 0
	var free: Array = []
	for cell: Dictionary in cells:
		var p: Dictionary = cell.at
		if not compact or p.x >= left and p.x < left + window_width and p.y >= top and p.y < top + window_height: free.append(p)
	var same_kind: Variant = integer(0, 1) if integer(1, 100) <= 10 else null
	var duel: Variant = integer(0, 1) if compact and same_kind == null else null
	var components: Array = db.all("component")
	var persons: Array = db.all("person")
	for i: int in count:
		var id := "u%d" % i
		var owner: String = slots[i] if i < slots.size() else pick(slots)
		var pos: Dictionary = free.pop_at(integer(0, free.size() - 1))
		var kind: int = same_kind if same_kind != null else (int(duel) + i) % 2 if duel != null and i < 2 else integer(0, 1)
		if kind == 0:
			var monster: Variant = db.get_def("monster", pick(db.ids("monster")))
			units.append({"id": id, "owner": owner, "pos": pos, "monster": {"species": monster.species, "grade": monster.grade}})
		else:
			var frame: Variant = db.get_def("frame", pick(db.ids("frame")))
			var parts: Array = db.get_def("bodyplan", frame.bodyPlan).parts
			var installed: Dictionary = {}
			var crew: Array = []
			for part: Dictionary in parts:
				for slot: Dictionary in part.slots:
					var compatible: Array = components.filter(func(c: Dictionary) -> bool: return c.slot == slot.type)
					if not compatible.is_empty() and integer(0, 3) != 0: installed[slot.id] = pick(compatible).id
				for seat: Dictionary in part.get("seats", []):
					var compatible: Array = persons.filter(func(p: Dictionary) -> bool: return "soul" in seat.accepts if p.kind == "soul" else "pilot" in seat.accepts or "passenger" in seat.accepts)
					if not compatible.is_empty() and integer(0, 3) != 0: crew.append({"id": id + "-" + seat.id, "def": pick(compatible).id, "seat": seat.id})
			units.append({"id": id, "owner": owner, "pos": pos, "frame": frame.id, "components": installed, "persons": crew})
	var stressed := Stress.apply(db, seed, units)
	if not stressed.ok: return stressed
	var max_rounds: int = integer(3, 20)
	var objectives: Array = []
	if integer(0, 1) != 0:
		for _i: int in integer(1, 2):
			var kind: String = pick(["eliminate", "survive", "reachExit", "killTarget"])
			var owners: Array = slots.filter(func(s: String) -> bool: return slots.any(func(t: String) -> bool: return s != t and t not in allies[s])) if kind == "killTarget" else slots
			var owner: String = pick(owners)
			var target: Dictionary = pick(units.filter(func(u: Dictionary) -> bool: return u.owner != owner and u.owner not in allies[owner] if kind == "killTarget" else u.owner == owner))
			if kind == "reachExit" and exits.is_empty(): exits.append({"x": 0, "y": 0})
			objectives.append({"kind": kind, "for": owner, "onComplete": "win", "params": {"rounds": integer(1, max_rounds)} if kind == "survive" else {"unit": target.id} if kind in ["reachExit", "killTarget"] else {}})
	var factions_map: Dictionary = {}
	for slot: String in slots: factions_map[slot] = pick(factions)
	var map := {"width": width, "height": height, "fill": terrains[0], "cells": cells, "exits": exits}
	if integer(0, 3) == 0: map["globals"] = {"tide": integer(0, 3), "light": float(integer(0, 100)) / 100}
	var setup := {"id": "fuzz-%s" % seed, "allies": allies, "factions": factions_map, "map": map, "units": units, "objectives": objectives, "maxRounds": max_rounds}
	var profiles: Dictionary = {}
	var policies: Dictionary = {}
	for slot: String in slots: profiles[slot] = {"policy": "tactical", "params": {}}; policies[slot] = {}
	for u: Dictionary in units:
		if u.has("monster"): policies[u.owner][u.id] = db.get_def("aiprofile", db.get_def("species", u.monster.species).aiProfile).policy
	return {"ok": false, "error": error} if not error.is_empty() else {"ok": true, "value": {"scenario": null, "setup": setup, "slotProfiles": profiles, "unitPolicies": policies}}
