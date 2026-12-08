extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")

static func _used(s: Dictionary) -> float:
	var n: float = s.inventory.components.size() + s.inventory.relics.size()
	for key in s.ledger.balances:
		if key.begins_with("stock:") and key != "stock:fuel": n += s.ledger.balances[key]
	return n

static func apply(s: Dictionary, ctx: Dictionary, input: Dictionary) -> Dictionary:
	var node: String = input.place; var loot: Dictionary = input.loot; var carcass: Dictionary = input.carcass
	if input.keep:
		var slot: int = s.restraint.slots.find(null)
		if slot < 0: return Result.success(false)
		s.restraint.slots[slot] = carcass.id
		var cloned := Clone.clone_value(carcass)
		if not Result.is_ok(cloned): return cloned
		var copy: Dictionary = cloned.value; copy["slot"] = slot; s.restraint.carcasses.append(copy); return Result.success(true)
	var event: Dictionary = ctx.emit.call("CarcassSalvaged", {"carcass": carcass.id, "species": carcass.species})
	if not Result.is_ok(event): return event
	var ref := Events.event_ref(event.value); var overflow := {"components": [], "materials": {}, "day": s.clock.day}
	for c in loot.components:
		var stored: bool = _used(s) < s.ship.capacity.cargo
		var cloned := Clone.clone_value(c)
		if not Result.is_ok(cloned): return cloned
		if stored: s.inventory.components.append(cloned.value)
		else: overflow.components.append(cloned.value)
		var payload := {"item": c.def, "amount": 1}
		if not stored: payload["place"] = node
		var e: Dictionary = ctx.emit.call("SalvageGained" if stored else "SalvageStashed", payload)
		if not Result.is_ok(e): return e
	var keys: Array = loot.materials.keys(); keys.sort()
	for account in keys:
		var amount: float = loot.materials[account]; var stored: float = minf(amount, maxf(0, s.ship.capacity.cargo - _used(s)))
		if stored != 0:
			var posted := Ledger.post(s, ctx, {"account": account, "delta": stored, "reason": "carcass-salvage", "ref": ref})
			if not Result.is_ok(posted): return posted
			var e: Dictionary = ctx.emit.call("SalvageGained", {"item": account, "amount": stored})
			if not Result.is_ok(e): return e
		if stored < amount:
			overflow.materials[account] = amount - stored
			var e: Dictionary = ctx.emit.call("SalvageStashed", {"item": account, "amount": amount - stored, "place": node})
			if not Result.is_ok(e): return e
	if not overflow.components.is_empty() or not overflow.materials.is_empty():
		if s.places.has(node): s.places[node].wreckage.append(overflow)
	return Result.success(true)
