extends "res://game/rules/damage.gd"

const Effects = preload("res://game/rules/effects.gd")
const Defense = preload("res://game/rules/defense.gd")
const Layers = preload("res://game/rules/layers.gd")
const PartHits = preload("res://game/rules/part-hits.gd")

static func resolve_ability(ctx: Dictionary, actor: String, ability_id: String, target: Dictionary) -> Variant:
	var a := State.require_def(ctx, "ability", ability_id)
	if State.failed(a):
		return a
	var self_subject: Variant = subject(ctx, actor, ability_id)
	if State.failed(self_subject):
		return self_subject
	var attacker := State.unit(ctx, actor)
	if State.failed(attacker):
		return attacker
	var target_id: Variant = target.get("unit")
	var target_subject: Variant = {"unit": target_id} if target_id != null else null
	var center: Dictionary = attacker.pos
	if target.has("cell"):
		center = target.cell
	elif target_id != null:
		var defender := State.unit(ctx, target_id)
		if State.failed(defender):
			return defender
		center = defender.pos
	var targets: Variant = _targets(ctx, attacker, a, target, center, self_subject, target_subject)
	if State.failed(targets):
		return targets
	for id: String in targets:
		if ctx.s.rt.unitStatus.get(id) != "active":
			continue
		var status: Variant = _resolve_target(ctx, actor, a, id, target.get("part"), self_subject)
		if State.failed(status):
			return status
	var kind: String = a.target.kind
	if kind in ["cell", "ball", "line", "cone"] or (kind in ["unit", "part"] and target.has("cell") and target_id == null):
		var damaged: Variant = _damage_terrain(ctx, attacker, a, center, self_subject, target_subject)
		if State.failed(damaged):
			return damaged
	var self_location: Dictionary = self_subject.duplicate()
	self_location.merge({"cell": attacker.pos, "faction": attacker.owner})
	var applied: Variant = _apply(ctx, actor, a, "self", self_location)
	if State.failed(applied):
		return applied
	applied = _apply(ctx, actor, a, "cell", {"cell": center})
	if State.failed(applied):
		return applied
	if targets.is_empty():
		return Hooks.dispatch_signal(ctx, "abilityResolved", {"actor": actor, "ability": a.id, "target": null, "hit": false})
	return null

static func _targets(ctx: Dictionary, attacker: Dictionary, a: Dictionary, target: Dictionary, center: Dictionary, self_subject: Dictionary, target_subject: Variant) -> Variant:
	var targets := []
	var kind: String = a.target.kind
	var target_id: Variant = target.get("unit")
	if kind == "self":
		targets.append(attacker.id)
	elif kind in ["ball", "line", "cone"]:
		var radius := State.eval_num(ctx, a.target.get("radius", 0), self_subject, target_subject)
		if not Result.is_ok(radius):
			return radius
		for id: String in State.sorted_keys(ctx.s.units):
			if ctx.s.rt.unitStatus.get(id) == "active" and _affected(kind, attacker.pos, center, ctx.s.units[id].pos, radius.value):
				targets.append(id)
	elif not (kind in ["unit", "part"] and target.has("cell") and target_id == null):
		if target_id == null:
			target_id = State.unit_at(ctx, center)
			if State.failed(target_id):
				return target_id
		if target_id != null:
			targets.append(target_id)
	if a.target.friendly == "yes":
		return targets
	var valid := []
	for id: String in targets:
		var hostile: Variant = State.hostile(ctx, attacker.id, id)
		if State.failed(hostile):
			return hostile
		if hostile == (a.target.friendly == "no"):
			valid.append(id)
	return valid

static func _affected(kind: String, from: Dictionary, center: Dictionary, at: Dictionary, radius: float) -> bool:
	if kind == "ball":
		return State.distance(at, center) <= radius
	if kind in ["line", "cone"]:
		var dx := float(center.x) - float(from.x)
		var dy := float(center.y) - float(from.y)
		var px := float(at.x) - float(from.x)
		var py := float(at.y) - float(from.y)
		var dot := px * dx + py * dy
		return dot > 0.0 and dot <= dx * dx + dy * dy and absf(px * dy - py * dx) <= radius * maxf(1.0, State.distance(from, center))
	return State.distance(at, center) == 0

static func _apply(ctx: Dictionary, actor: String, a: Dictionary, when: String, location: Dictionary) -> Variant:
	for group: Dictionary in a.effects:
		if group.on != when:
			continue
		for ref: Variant in group.apply:
			var applied: Variant = Effects.apply_effect(ctx, ref, location, actor)
			if State.failed(applied):
				return applied
	return null

static func _resolve_target(ctx: Dictionary, actor: String, a: Dictionary, id: String, aimed: Variant, self_subject: Dictionary) -> Variant:
	var probability: Variant = hit_chance(ctx, actor, a.id, id, aimed)
	if State.failed(probability):
		return probability
	var roll: Variant = null
	if a.target.kind != "self" and a.target.friendly != "only":
		roll = Rng.next_float(ctx.s.rng) * 100.0
	var hit: bool = roll == null or roll < probability
	var part: Variant = null
	var plan: Variant = null
	var pattern: Variant = a.get("partPattern")
	if hit:
		part = pick_part(ctx, id, aimed)
		if State.failed(part):
			return part
		plan = PartHits.part_hit_info(ctx, id, part, pattern)
		if State.failed(plan):
			return plan
	var hit_event := State.emit(ctx, "Hit" if hit else "Miss", {"unit": actor, "target": id,
		"ability": a.id, "chance": probability, "roll": roll, "part": part, "originalPart": part})
	if State.failed(hit_event):
		return hit_event
	if hit:
		part = _resolve_hit(ctx, actor, a, id, self_subject, part, plan, hit_event)
		if State.failed(part):
			return part
	var location: Variant = subject(ctx, id)
	if State.failed(location):
		return location
	var unit := State.unit(ctx, id)
	if State.failed(unit):
		return unit
	if part != null:
		location["part"] = part
	location["cell"] = unit.pos
	location["faction"] = unit.owner
	var status: Variant = _apply(ctx, actor, a, "hit" if hit else "miss", location)
	if State.failed(status):
		return status
	status = _apply(ctx, actor, a, "always", location)
	if State.failed(status):
		return status
	if ctx.s.rt.unitStatus.get(id) == "active":
		var dead: Variant = Layers.is_dead(ctx, id)
		if State.failed(dead):
			return dead
		if dead:
			status = kill_unit(ctx, id, actor)
			if State.failed(status):
				return status
	return Hooks.dispatch_signal(ctx, "abilityResolved", {"actor": actor, "ability": a.id, "target": id, "hit": hit})

static func _resolve_hit(ctx: Dictionary, actor: String, a: Dictionary, target: String, self_subject: Dictionary, part: String, plan: Dictionary, event: Dictionary) -> Variant:
	var status: Variant = Hooks.dispatch_hook(ctx, "onHit", {"unit": actor})
	if State.failed(status):
		return status
	if self_subject.has("person"):
		status = Hooks.dispatch_hook(ctx, "onHit", {"person": self_subject.person})
		if State.failed(status):
			return status
	status = Hooks.dispatch_hook(ctx, "onBeingHit", {"unit": target})
	if State.failed(status):
		return status
	var seats: Variant = State.seats_of(ctx, target)
	if State.failed(seats):
		return seats
	for seat: Dictionary in seats:
		status = Hooks.dispatch_hook(ctx, "onBeingHit", {"person": seat.person})
		if State.failed(status):
			return status
	var resistance: Variant = Resistance.resistance(ctx, actor, a.id, target)
	if State.failed(resistance):
		return resistance
	var packets := []
	var impact := 0.0
	for p: Dictionary in a.packets:
		var amount: Variant = modified_amount(ctx, actor, a.id, p, target)
		if State.failed(amount):
			return amount
		var packet := {"type": p.type, "amount": amount}
		for key: String in ["armorPen", "resistPen", "conductBonus"]:
			var evaluated := State.eval_num(ctx, p.get(key, 0), self_subject, {"unit": target})
			if not Result.is_ok(evaluated):
				return evaluated
			packet[key] = evaluated.value
		if p.has("layerFilter"):
			packet["layerFilter"] = p.layerFilter
		if resistance != null and resistance.has("reach"):
			packet["reach"] = resistance.reach
		packets.append(packet)
		impact += float(amount)
	var pattern: Variant = a.get("partPattern")
	var share: float = pattern.fractions[0] if pattern != null and pattern.kind == "spread" else 1.0
	var defense: Variant = Defense.intercept_defense(ctx, actor, a.id, target, impact * share)
	if State.failed(defense):
		return defense
	var final_part: String = defense.part if defense != null and defense.applies else part
	event.payload["part"] = final_part
	for packet: Dictionary in packets:
		status = PartHits.apply_part_hits(ctx, actor, target, part, packet, pattern, defense, plan)
		if State.failed(status):
			return status
	return final_part

static func _damage_terrain(ctx: Dictionary, attacker: Dictionary, a: Dictionary, center: Dictionary, self_subject: Dictionary, target_subject: Variant) -> Variant:
	var radius := State.eval_num(ctx, a.target.get("radius", 0), self_subject, target_subject)
	if not Result.is_ok(radius):
		return radius
	var amount := 0.0
	for packet: Dictionary in a.packets:
		var evaluated := State.eval_num(ctx, packet.amount, self_subject, target_subject)
		if not Result.is_ok(evaluated):
			return evaluated
		amount += maxf(0.0, evaluated.value)
	var battlefield: Variant = ModuleCache.resolve_module("battlefield")
	for y: int in range(ctx.s.map.height):
		for x: int in range(ctx.s.map.width):
			var at := {"x": x, "y": y}
			if _affected(a.target.kind, attacker.pos, center, at, radius.value):
				var applied: Variant = battlefield.damage_terrain(ctx, at, amount, attacker.id)
				if State.failed(applied):
					return applied
	return null
