extends RefCounted

static func is_hostile_slot(q: Variant, s: Dictionary, a: String, b: String) -> Variant:
	if q.has_method("hostile_slots"):
		return q.hostile_slots(s, a, b)
	return a == "berserk" or b == "berserk" or a != b
