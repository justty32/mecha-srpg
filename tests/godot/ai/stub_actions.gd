extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Log = preload("res://game/core/eventlog.gd")
const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")

static func ap_cost(def: Dictionary) -> float:
	var total := 0.0
	for cost: Dictionary in def.costs:
		if cost.pool == "ap" and (cost.amount is int or cost.amount is float):
			total += cost.amount
	return total


static func _reject(code: String) -> Dictionary:
	return {"ok": false, "rejection": {"code": code}}


static func _emit(s: Dictionary, turn: String, type: String, payload: Dictionary) -> Variant:
	var result := Log.append_event(s.log, {"round": s.round, "turn": turn, "type": type, "payload": payload})
	return null if Result.is_ok(result) else result


static func execute(q: Variant, s: Dictionary, cmd: Dictionary) -> Dictionary:
	if not q.is_active(s, cmd.actor):
		return _reject("bad-actor")
	var start: int = s.log.events.size()
	var actor: Dictionary = s.units[cmd.actor]
	match cmd.kind:
		"eject":
			return _reject("unsupported")
		"move":
			if cmd.path.size() > actor.pools.ap.cur:
				return _reject("cannot-pay")
			var from: Dictionary = actor.pos
			for cell: Dictionary in cmd.path:
				var at: Variant = q.unit_at(s, cell)
				if q.distance(from, cell) != 1 or not q.in_bounds(s, cell) or q.blocked(s, cell) or (at != null and at != cmd.actor):
					return _reject("bad-path")
				from = cell
			for cell: Dictionary in cmd.path:
				var old: Dictionary = actor.pos
				actor["pos"] = cell.duplicate()
				actor.pools.ap["cur"] -= 1
				var emitted: Variant = _emit(s, cmd.actor, "Moved", {"unit": cmd.actor, "from": [old.x, old.y], "to": [cell.x, cell.y], "cost": 1})
				if Query.failed(emitted):
					return emitted
		"useAbility":
			var rejection: Variant = q.check_ability(s, cmd.actor, cmd.ability, cmd.get("target"))
			if rejection != null:
				return {"ok": false, "rejection": rejection}
			var used: Variant = _use_ability(q, s, cmd, actor)
			if Query.failed(used):
				return used
		"retreat":
			if not s.rt.exits.any(func(cell: Dictionary) -> bool: return q.distance(actor.pos, cell) == 0):
				return _reject("not-at-exit")
			s.rt.unitStatus[cmd.actor] = "retreated"
			var emitted: Variant = _emit(s, cmd.actor, "Retreated", {"unit": cmd.actor})
			if Query.failed(emitted):
				return emitted
		"end":
			actor.pools.ap["cur"] = 0
	s.rt["actionSeq"] += 1
	return {"ok": true, "events": s.log.events.slice(start)}


static func _use_ability(q: Variant, s: Dictionary, cmd: Dictionary, actor: Dictionary) -> Variant:
	var def: Dictionary = q.ability_def(cmd.ability)
	actor.pools.ap["cur"] -= ap_cost(def)
	var aim: Dictionary = cmd.get("target", {})
	var target: Variant = cmd.actor if def.target.kind == "self" else aim.get("unit")
	var emitted: Variant = _emit(s, cmd.actor, "AbilityUsed", {"unit": cmd.actor, "ability": cmd.ability, "target": target, "part": aim.get("part")})
	if Query.failed(emitted):
		return emitted
	var targets: Array = []
	if aim.has("cell"):
		var radius: Variant = def.target.get("radius", 0)
		for id: String in Query.keys(s.units):
			if q.is_active(s, id) and q.distance(s.units[id].pos, aim.cell) <= (float(radius) if radius is float or radius is int else 0.0):
				targets.append(id)
	elif target != null:
		targets.append(target)
	for id: String in targets:
		var hit: Variant = _hit(q, s, cmd, aim, def, id)
		if Query.failed(hit):
			return hit
	return null


static func _hit(q: Variant, s: Dictionary, cmd: Dictionary, aim: Dictionary, def: Dictionary, id: String) -> Variant:
	var unit: Dictionary = s.units[id]
	var defs: Array = q.part_defs(s, id)
	var part_id: Variant = aim.get("part")
	if part_id == null:
		for part: Dictionary in defs:
			if not unit.parts.get(part.id, {}).get("broken", false):
				part_id = part.id
				break
	var chance: float = q.hit_chance(s, cmd.actor, cmd.ability, id, part_id)
	var roll := Rng.d100(s.rng)
	var hit: Variant = _emit(s, cmd.actor, "Hit" if roll < chance else "Miss", {"unit": cmd.actor, "target": id,
		"ability": cmd.ability, "chance": chance, "roll": roll, "part": part_id if roll < chance else null})
	if Query.failed(hit):
		return hit
	if roll >= chance or part_id == null:
		return null
	var part: Dictionary = unit.parts[part_id]
	var damage := 0.0
	for packet: Dictionary in def.packets:
		if packet.amount is int or packet.amount is float:
			damage += packet.amount
	var layers: Array = q.layer_defs(s, id, part_id)
	var damage_type: String = "physical" if def.packets.is_empty() else def.packets[0].type
	for i: int in part.layers.size():
		if damage <= 0:
			break
		var layer: Dictionary = part.layers[i]
		var amount := minf(layer.hp, damage)
		if amount <= 0:
			continue
		layer["hp"] -= amount
		damage -= amount
		var harmed: Variant = _emit(s, cmd.actor, "LayerDamaged", {"unit": id, "part": part_id, "layer": i, "layerType": layers[i].type,
			"damageType": damage_type, "amount": amount, "hp": layer.hp})
		if Query.failed(harmed):
			return harmed
		if layer.hp == 0:
			layer["broken"] = true
			var broken: Variant = _emit(s, cmd.actor, "LayerBroken", {"unit": id, "part": part_id, "layer": i, "layerType": layers[i].type})
			if Query.failed(broken):
				return broken
	if not part.broken and part.layers.all(func(layer: Dictionary) -> bool: return layer.broken):
		part["broken"] = true
		var broken: Variant = _emit(s, cmd.actor, "PartBroken", {"unit": id, "part": part_id})
		if Query.failed(broken):
			return broken
	var core := defs.filter(func(entry: Dictionary) -> bool: return "core" in entry.functions)
	if not core.is_empty() and core.all(func(entry: Dictionary) -> bool: return unit.parts[entry.id].broken):
		s.rt.unitStatus[id] = "dead"
		return _emit(s, cmd.actor, "UnitDied", {"unit": id, "killer": cmd.actor})
	return null
