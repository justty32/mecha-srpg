extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")

static func _owners(s: Dictionary, id: String) -> Array:
	var unit: Dictionary = s.units[id]
	var owners := [unit]
	for pid: Variant in unit.seats.values():
		if s.persons.has(pid):
			owners.append(s.persons[pid])
	return owners


static func _isolated(state: Dictionary, id: String, effects: Array) -> Dictionary:
	var copy := state.duplicate()
	copy["units"] = state.units.duplicate()
	copy.units[id] = state.units[id].merged({"effects": effects}, true)
	return copy


static func debuff_values(q: Variant, before: Dictionary, after: Dictionary, actor: String, def: Dictionary, p: Dictionary, targets: Array) -> Dictionary:
	var refs: Dictionary = {}
	for group: Dictionary in def.effects:
		if group.on in ["hit", "always"]:
			for ref: Variant in group.apply:
				refs[ref if ref is String else ref.effect] = true
	var values: Dictionary = {}
	for id: String in targets:
		if not after.units.has(id):
			continue
		var previous: Dictionary = {}
		for owner: Dictionary in _owners(before, id):
			for effect: Dictionary in owner.effects:
				if not previous.has(effect.uid):
					previous[effect.uid] = effect.stacks
		var base_tags: Variant = q.unit_tags(_isolated(after, id, []), id)
		if Query.failed(base_tags):
			return base_tags
		for owner: Dictionary in _owners(after, id):
			for inst: Dictionary in owner.effects:
				if inst.source != actor or not refs.has(inst.effect) or (previous.has(inst.uid) and inst.stacks <= previous[inst.uid]):
					continue
				var value: Variant = _instance_value(q, before, after, id, owner, inst, base_tags, p)
				if Query.failed(value):
					return value
				values[id] = float(values.get(id, 0)) + value
	return values


static func _instance_value(q: Variant, before: Dictionary, after: Dictionary, id: String, owner: Dictionary, inst: Dictionary, base_tags: Array, p: Dictionary) -> Variant:
	var tags: Variant = q.unit_tags(_isolated(after, id, [inst]), id)
	if Query.failed(tags):
		return tags
	var value := 0.0
	for tag: String in tags:
		if tag in base_tags:
			continue
		if tag == "marked":
			value += p.debuffMark
		elif tag in ["stagger", "suppressed", "jammed", "numb", "restraint"]:
			value += p.debuffControl
	for contrib: Dictionary in owner.contribs:
		if contrib.id not in inst.contribIds or ".attrs." not in contrib.path:
			continue
		var n: Variant = q.eval_num(after, contrib.value, id)
		if Query.failed(n):
			return n
		var loss := 0.0
		match contrib.op:
			"add":
				loss = -n
			"mul":
				loss = 1.0 - n
			"min", "set":
				var earlier: Variant = q.eval_num(before, {"ref": contrib.path}, id)
				if Query.failed(earlier):
					return earlier
				loss = earlier - n
		value += p.debuffAttr * maxf(0, loss)
	return value


static func offensive_changed(q: Variant, before: Dictionary, after: Dictionary, ids: Array) -> Variant:
	for id: String in ids:
		if not after.units.has(id):
			continue
		for attr: String in ["accuracy", "initiative"]:
			var later: Variant = q.role_attr(after, id, attr)
			if Query.failed(later):
				return later
			var earlier: Variant = q.role_attr(before, id, attr)
			if Query.failed(earlier):
				return earlier
			if later > earlier:
				return true
	return false
