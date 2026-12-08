extends RefCounted

const State = preload("res://game/rules/state.gd")
const Effects = preload("res://game/rules/effects.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Pools = preload("res://game/rules/pools.gd")
const Conduct = preload("res://game/rules/conduct.gd")
const Result = preload("res://game/core/result.gd")

static func run_layers(layers: Array, p: Dictionary) -> Dictionary:
	var output := layers.map(func(layer: Dictionary) -> Dictionary: return layer.duplicate())
	var steps := []
	var remaining := maxf(0.0, p.amount)
	for index: int in range(output.size()):
		if remaining <= 0.0:
			break
		var layer: Dictionary = output[index]
		var d: Dictionary = layer.def
		if layer.broken:
			continue
		if p.has("reach") and d.type not in p.reach:
			remaining = 0.0
			break
		if p.has("layerFilter") and d.type not in p.layerFilter:
			continue
		var passing := remaining * float(d.passThrough.get(p.type, 0))
		var hit := remaining - passing
		var bypass := hit * clampf(p.get("armorPen", 0), 0.0, 1.0)
		passing += bypass
		hit -= bypass
		hit *= 1.0 - clampf(float(d.resist.get(p.type, 0)) - float(p.get("resistPen", 0)), 0.0, 1.0)
		var amount: float
		if d.ablative:
			amount = minf(hit, layer.hp)
			layer["hp"] = float(layer.hp) - amount
			remaining = passing + hit - amount
			layer["broken"] = layer.hp <= 0
		else:
			var reduce: Dictionary = d.get("reduce", {})
			var reduced := maxf(0.0, hit - float(reduce.get("flat", 0))) * (1.0 - float(reduce.get("pct", 0)))
			amount = hit - reduced
			remaining = passing + reduced
		steps.append({"index": index, "amount": amount, "broke": layer.broken})
	return {"layers": output, "steps": steps, "remaining": remaining}

static func apply_packet(ctx: Dictionary, unit_id: String, part_id: String, p: Dictionary, attacker: Variant) -> Variant:
	var result := apply_packet_detailed(ctx, unit_id, part_id, p, attacker)
	return result if State.failed(result) else result.steps

static func apply_packet_detailed(ctx: Dictionary, unit_id: String, part_id: String, p: Dictionary, attacker: Variant) -> Dictionary:
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	var defs: Variant = State.layer_defs(ctx, unit_id, part_id)
	if State.failed(defs):
		return defs
	if not u.parts.has(part_id):
		return Result.failure("缺少部位：" + part_id)
	var part: Dictionary = u.parts[part_id]
	var parts: Variant = State.part_defs(ctx, unit_id)
	if State.failed(parts):
		return parts
	var def: Dictionary = State.find_id(parts, part_id)
	var steps := []
	var remaining: float = p.amount
	var source: String = attacker if attacker != null else unit_id
	var bonus: float = p.get("conductBonus", 0)
	for index: int in range(defs.size()):
		if remaining <= 0.0:
			break
		var d: Dictionary = defs[index]
		var layer: Dictionary = part.layers[index]
		var packet := p.duplicate()
		packet["amount"] = remaining
		var result := run_layers([{"def": d, "hp": layer.hp, "broken": layer.broken}], packet)
		remaining = result.remaining
		if result.steps.is_empty():
			continue
		var step: Dictionary = result.steps[0]
		step["index"] = index
		layer["hp"] = result.layers[0].hp
		layer["broken"] = result.layers[0].broken
		steps.append(step)
		var target := {"unit": unit_id, "part": part_id, "layer": index}
		var payload := {"unit": unit_id, "part": part_id, "layer": index, "layerType": d.type}
		var info := {"damageType": p.type, "amount": step.amount, "conductBonus": bonus}
		var damaged := payload.duplicate()
		damaged.merge({"damageType": p.type, "amount": step.amount, "hp": layer.hp})
		var event := State.emit(ctx, "LayerDamaged", damaged)
		if State.failed(event):
			return event
		if step.broke:
			var broken: Variant = _break_layer(ctx, u, def, defs, d, target, payload, info, source)
			if State.failed(broken):
				return broken
		var applied: Variant = _apply_effects(ctx, d.get("onHit", []), target, source)
		if State.failed(applied):
			return applied
		var conducted: Variant = Conduct.conduct(ctx, unit_id, part_id, "layerHit", d.type, info)
		if State.failed(conducted):
			return conducted
	if not part.broken:
		var structural := []
		for index: int in range(defs.size()):
			if defs[index].get("structural", false):
				structural.append(index)
		if not structural.is_empty() and structural.all(func(index: int) -> bool: return part.layers[index].broken):
			part["broken"] = true
			var info := {"damageType": p.type, "amount": p.amount, "conductBonus": bonus}
			var broken: Variant = _break_part(ctx, u, def, part_id, attacker, source, info)
			if State.failed(broken):
				return broken
	return {"steps": steps, "remaining": remaining}

static func _apply_effects(ctx: Dictionary, refs: Array, target: Dictionary, source: String) -> Variant:
	for ref: Variant in refs:
		var applied: Variant = Effects.apply_effect(ctx, ref, target, source)
		if State.failed(applied):
			return applied
	return null

static func _break_layer(ctx: Dictionary, u: Dictionary, def: Dictionary, defs: Array, d: Dictionary, target: Dictionary, payload: Dictionary, info: Dictionary, source: String) -> Variant:
	var event := State.emit(ctx, "LayerBroken", payload)
	if State.failed(event):
		return event
	var status: Variant = _apply_effects(ctx, def.onLayerBroken.get(d.type, []), target, source)
	if State.failed(status):
		return status
	status = Hooks.dispatch_hook(ctx, "onLayerBroken", {"unit": u.id})
	if State.failed(status):
		return status
	status = Hooks.dispatch_signal(ctx, "layerBroken", payload)
	if State.failed(status):
		return status
	status = Conduct.conduct(ctx, u.id, def.id, "layerBroken", d.type, info)
	if State.failed(status):
		return status
	if d.type == "component":
		var part: Dictionary = u.parts[def.id]
		var components := []
		for slot: String in State.sorted_keys(part.components):
			if part.components[slot] == null:
				continue
			var component := State.require_def(ctx, "component", part.components[slot])
			if State.failed(component):
				return component
			if component.has("hp"):
				components.append(component)
		var index: int = target.layer - (defs.size() - components.size())
		if index >= 0 and index < components.size():
			status = _apply_effects(ctx, components[index].get("onBroken", []), target, source)
			if State.failed(status):
				return status
	return _recompute_pools(ctx, u)

static func _break_part(ctx: Dictionary, u: Dictionary, def: Dictionary, part_id: String, attacker: Variant, source: String, info: Dictionary) -> Variant:
	var target := {"unit": u.id, "part": part_id}
	var event := State.emit(ctx, "PartBroken", target)
	if State.failed(event):
		return event
	var status: Variant = _apply_effects(ctx, def.onBroken, target, source)
	if State.failed(status):
		return status
	status = Hooks.dispatch_hook(ctx, "onPartBroken", {"unit": u.id})
	if State.failed(status):
		return status
	status = Hooks.dispatch_signal(ctx, "partBroken", {"unit": u.id, "part": part_id, "attacker": attacker})
	if State.failed(status):
		return status
	status = Conduct.conduct(ctx, u.id, part_id, "partBroken", null, info)
	if State.failed(status):
		return status
	return _recompute_pools(ctx, u)

static func _recompute_pools(ctx: Dictionary, u: Dictionary) -> Variant:
	for pool: String in State.sorted_keys(u.pools):
		var status: Variant = Pools.recompute_pool(ctx, {"unit": u.id}, pool)
		if State.failed(status):
			return status
	return null

static func is_dead(ctx: Dictionary, unit_id: String) -> Variant:
	var parts: Variant = State.part_defs(ctx, unit_id)
	if State.failed(parts):
		return parts
	var found := false
	for part: Dictionary in parts:
		if "core" in part.functions:
			found = true
			if not ctx.s.units[unit_id].parts[part.id].broken:
				return false
	return found

static func register(hooks: Dictionary) -> void:
	hooks.register_verb.call("damage", _damage_hook)

static func _damage_hook(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var self_unit: Variant = Hooks.subject_unit(ctx, hc.self)
	if State.failed(self_unit):
		return self_unit
	var ids := []
	match action.target:
		"source":
			if ctx.s.units.has(hc.source):
				ids.append(hc.source)
		"adjacent":
			if self_unit != null:
				for id: String in State.sorted_keys(ctx.s.units):
					if id != self_unit and State.distance(ctx.s.units[self_unit].pos, ctx.s.units[id].pos) == 1:
						ids.append(id)
		"self":
			if self_unit != null:
				ids.append(self_unit)
		"seats":
			if self_unit != null:
				var status: Variant = _seat_damage(ctx, self_unit, action.packets, hc.self)
				if State.failed(status):
					return status
	for id: String in ids:
		var part: Variant = hc.self.get("part") if id == self_unit else null
		if part == null:
			var parts: Variant = State.part_defs(ctx, id)
			if State.failed(parts):
				return parts
			for p: Dictionary in parts:
				if not ctx.s.units[id].parts[p.id].broken:
					part = p.id
					break
		if part == null:
			continue
		for packet: Dictionary in action.packets:
			var resolved := _damage_packet(ctx, packet, hc.self, id)
			if State.failed(resolved):
				return resolved
			var status: Variant = apply_packet(ctx, id, part, resolved, hc.source if ctx.s.units.has(hc.source) else null)
			if State.failed(status):
				return status
	return null

static func _seat_damage(ctx: Dictionary, id: String, packets: Array, subject: Dictionary) -> Variant:
	var u := State.unit(ctx, id)
	if State.failed(u):
		return u
	for seat: String in State.sorted_keys(u.seats):
		var pid: Variant = u.seats[seat]
		if pid == null:
			continue
		for packet: Dictionary in packets:
			var amount := State.eval_num(ctx, packet.amount, subject)
			if not Result.is_ok(amount):
				return amount
			var status: Variant = Hooks.dispatch_signal(ctx, "conducted", {"unit": id, "part": subject.get("part", ""),
				"person": pid, "when": "layerHit", "layerType": null, "damageType": packet.type, "amount": amount.value})
			if State.failed(status):
				return status
	return null

static func _damage_packet(ctx: Dictionary, packet: Dictionary, subject: Dictionary, id: String) -> Dictionary:
	var resolved := {"type": packet.type}
	for key: String in ["amount", "armorPen", "resistPen"]:
		var value := State.eval_num(ctx, packet.get(key, 0), subject, {"unit": id})
		if not Result.is_ok(value):
			return value
		resolved[key] = value.value
	if packet.has("layerFilter"):
		resolved["layerFilter"] = packet.layerFilter
	return resolved
