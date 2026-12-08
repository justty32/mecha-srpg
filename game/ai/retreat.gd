extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const DEFAULTS := {"individualRetreatMinRound": 3}

static func individual_retreat_ready(q: Variant, s: Dictionary, id: String, params: Dictionary) -> Variant:
	if s.round >= params.get("individualRetreatMinRound", DEFAULTS.individualRetreatMinRound):
		return true
	var person: Variant = q.commander_of(s, id)
	if Query.failed(person):
		return person
	for event: Dictionary in s.log.events:
		if event.round <= 0:
			continue
		var payload: Dictionary = event.payload
		if event.type == "LayerDamaged" and payload.get("unit") == id and float(payload.get("amount", 0)) > 0:
			return true
		if event.type == "MoraleChanged" and person != null and payload.get("person") == person \
			and payload.get("from") != payload.get("to") and payload.get("to") in ["breaking", "fleeing"]:
			return true
		if event.type in ["Hit", "Miss"] and payload.get("target") == id and payload.get("unit") is String and s.units.has(payload.unit):
			var hostile: Variant = Hostility.is_hostile_slot(q, s, s.units[id].owner, s.units[payload.unit].owner)
			if Query.failed(hostile):
				return hostile
			if hostile:
				return true
	return false


static func should_retreat(ctx: Dictionary, morale: Variant, ratio: float, params: Dictionary, id: String) -> Variant:
	if morale in ["breaking", "fleeing"]:
		return individual_retreat_ready(ctx.q, ctx.s, id, ctx.params)
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	if s.round < params.retreatMinRound:
		return false
	var friends: Dictionary = {}
	var max_hp := 0.0
	var hp := 0.0
	for unit: String in Query.keys(s.units):
		var hostile: Variant = Hostility.is_hostile_slot(q, s, ctx.slot, s.units[unit].owner)
		if Query.failed(hostile):
			return hostile
		if hostile:
			continue
		friends[unit] = true
		var defs: Variant = q.part_defs(s, unit)
		if Query.failed(defs):
			return defs
		var unit_max := 0.0
		for part: Dictionary in defs:
			var layers: Variant = q.layer_defs(s, unit, part.id)
			if Query.failed(layers):
				return layers
			var part_max := 0.0
			for layer: Dictionary in layers:
				part_max += layer.hp
			unit_max += part_max
		max_hp += unit_max
		if Query.status(s, unit) != "dead":
			var unit_hp := 0.0
			for part: Dictionary in s.units[unit].parts.values():
				var part_hp := 0.0
				for layer: Dictionary in part.layers:
					part_hp += layer.hp
				unit_hp += part_hp
			hp += unit_hp
	var damage := clampf(1.0 - hp / max_hp, 0, 1) if max_hp > 0 else 0.0
	var hurt := damage > 0
	var outgoing := false
	var incoming := false
	for event: Dictionary in s.log.events:
		var actor: Variant = event.payload.get("unit")
		var target: Variant = event.payload.get("target")
		if event.type == "LayerDamaged" and actor is String and friends.has(actor):
			hurt = true
		if event.type not in ["Hit", "Miss"] or not actor is String or not target is String or not s.units.has(actor) or not s.units.has(target):
			continue
		var hostile: Variant = Hostility.is_hostile_slot(q, s, s.units[actor].owner, s.units[target].owner)
		if Query.failed(hostile):
			return hostile
		if hostile:
			outgoing = outgoing or friends.has(actor)
			incoming = incoming or friends.has(target)
	return (hurt or (outgoing and incoming)) and (ratio < params.retreatForceRatio or damage >= params.retreatDamage)
