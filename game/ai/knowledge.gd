extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Hostility = preload("res://game/ai/hostility.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func empty_knowledge() -> Dictionary:
	return {"visible": [], "lastSeen": {}, "revealed": {}}


static func known_pursuit_cells(ctx: Dictionary, actor: String, hostile_only: bool = true) -> Variant:
	var q: Variant = ctx.q
	var view: Dictionary = ctx.view
	var cells: Array = []
	for id: String in Query.keys(view.units):
		if id == actor:
			continue
		var active: Variant = q.is_active(view, id)
		if Query.failed(active):
			return active
		if not active:
			continue
		if hostile_only:
			var hostile: Variant = q.hostile(view, actor, id)
			if Query.failed(hostile):
				return hostile
			if not hostile:
				continue
		cells.append(view.units[id].pos)
	if not cells.is_empty():
		return cells
	for id: String in Query.keys(ctx.know.lastSeen):
		if id in ctx.know.visible:
			continue
		if hostile_only:
			var owner: Variant = Query.unit(ctx.s, id).get("owner")
			if owner == null:
				continue
			var hostile: Variant = Hostility.is_hostile_slot(q, view, ctx.slot, owner)
			if Query.failed(hostile):
				return hostile
			if not hostile:
				continue
		cells.append(ctx.know.lastSeen[id].cell)
	return cells


static func pursuit_cells(ctx: Dictionary, actor: String, hostile_only: bool = true) -> Variant:
	var known: Variant = known_pursuit_cells(ctx, actor, hostile_only)
	if Query.failed(known):
		return known
	return known if not known.is_empty() else [ctx.view.units[actor].pos.duplicate()]


static func search_cells(ctx: Dictionary, agent: Dictionary, hostile_only: bool = true) -> Variant:
	var known: Variant = known_pursuit_cells(ctx, agent.unit, hostile_only)
	if Query.failed(known):
		return known
	# 搜索依賴 intent，而 intent 的評分也會讀知識。
	return known if not known.is_empty() else load("res://game/ai/search.gd").search_fallback_cells(ctx, agent)


static func own_units(q: Variant, s: Dictionary, slot: String) -> Variant:
	var own: Array = []
	for id: String in Query.keys(s.units):
		if s.units[id].owner != slot:
			continue
		var active: Variant = q.is_active(s, id)
		if Query.failed(active):
			return active
		if active:
			own.append(id)
	return own


static func _can_see(q: Variant, s: Dictionary, own: Array, id: String) -> Variant:
	for observer: String in own:
		var perception: Variant = q.perception(s, observer)
		if Query.failed(perception):
			return perception
		if q.distance(s.units[observer].pos, s.units[id].pos) <= perception:
			return true
	return false


static func update_knowledge(q: Variant, s: Dictionary, slot: String, prev: Dictionary, ttl: float = 3) -> Dictionary:
	var own: Variant = own_units(q, s, slot)
	if Query.failed(own):
		return own
	var next := empty_knowledge()
	for id: String in Query.keys(s.units):
		if s.units[id].owner == slot:
			continue
		var active: Variant = q.is_active(s, id)
		if Query.failed(active):
			return active
		if active:
			var seen: Variant = _can_see(q, s, own, id)
			if Query.failed(seen):
				return seen
			if seen:
				next.visible.append(id)
	var ids: Dictionary = prev.lastSeen.duplicate()
	for id: String in next.visible:
		ids[id] = true
	for id: String in Query.keys(ids):
		if id in next.visible:
			next.lastSeen[id] = {"cell": s.units[id].pos.duplicate(), "round": s.round}
			continue
		if Query.status(s, id) in ["dead", "retreated", "captured"]:
			var seen: Variant = _can_see(q, s, own, id)
			if Query.failed(seen):
				return seen
			if seen:
				continue
		if s.round - prev.lastSeen[id].round <= ttl:
			var copied := Clone.clone_value(prev.lastSeen[id])
			if not Result.is_ok(copied):
				return copied
			next.lastSeen[id] = copied.value
	for id: String in Query.keys(prev.revealed):
		if not s.units.has(id):
			continue
		var active: Variant = q.is_active(s, id)
		if Query.failed(active):
			return active
		if active:
			var copied := Clone.clone_value(prev.revealed[id])
			if not Result.is_ok(copied):
				return copied
			next.revealed[id] = copied.value
	return next


static func public_layers(q: Variant, s: Dictionary, id: String, all: bool = false) -> Dictionary:
	var parts: Variant = q.part_defs(s, id)
	if Query.failed(parts):
		return parts
	var out: Dictionary = {}
	for part: Dictionary in parts:
		var layers: Variant = q.layer_defs(s, id, part.id)
		if Query.failed(layers):
			return layers
		var result: Array = []
		for i: int in layers.size():
			var layer: Dictionary = layers[i]
			result.append({"type": layer.type, "max": layer.hp, "hp": s.units[id].parts[part.id].layers[i].hp if all or i == 0 else null})
		out[part.id] = result
	return out


static func reveal(q: Variant, s: Dictionary, k: Dictionary, id: String) -> Dictionary:
	var copied := Clone.clone_value(k)
	if not Result.is_ok(copied):
		return copied
	var next: Dictionary = copied.value
	if s.units.has(id):
		var layers := public_layers(q, s, id, true)
		if Query.failed(layers):
			return layers
		next.revealed[id] = layers
	return next


static func observe(q: Variant, s: Dictionary, k: Dictionary, slot: String, events: Array) -> Dictionary:
	var copied := Clone.clone_value(k)
	if not Result.is_ok(copied):
		return copied
	var next: Dictionary = copied.value
	for event: Dictionary in events:
		var payload: Dictionary = event.payload
		if event.type != "AbilityUsed" or not payload.get("unit") is String or Query.unit(s, payload.unit).get("owner") != slot:
			continue
		if not payload.get("ability") is String or not payload.get("target") is String:
			continue
		var def: Variant = q.ability_def(payload.ability)
		if Query.failed(def):
			return def
		if "scan" in def.tags:
			next = reveal(q, s, next, payload.target)
			if Query.failed(next):
				return next
	return next


static func known_layers(q: Variant, s: Dictionary, k: Dictionary, id: String, part: String) -> Variant:
	var entries: Variant = k.revealed.get(id)
	var revealed: Variant = entries.get(part) if entries is Dictionary else null
	if revealed == null or Undefined.is_undefined(revealed):
		var known := public_layers(q, s, id)
		if Query.failed(known):
			return known
		revealed = known.get(part, [])
	var copied := Clone.clone_value(revealed)
	return copied.value if Result.is_ok(copied) else copied


static func masked_state(q: Variant, s: Dictionary, slot: String, k: Dictionary, prediction: bool = false) -> Dictionary:
	var view: Dictionary = q.prediction_state(s) if prediction and q.has_method("prediction_state") else Clone.clone_battle_state(s)
	if Query.failed(view):
		return view
	for id: String in Query.keys(view.units):
		var unit: Dictionary = view.units[id]
		if unit.owner == slot:
			continue
		if id not in k.visible:
			view.units.erase(id)
			if view.has("rt"):
				view.rt.unitStatus.erase(id)
			continue
		for part: String in Query.keys(unit.parts):
			var known: Variant = known_layers(q, s, k, id, part)
			if Query.failed(known):
				return known
			var layers: Array = []
			for layer: Dictionary in known:
				layers.append({"hp": layer.max if layer.hp == null else layer.hp, "broken": layer.hp != null and layer.hp <= 0})
			unit.parts[part]["layers"] = layers
	view["order"] = view.order.filter(func(id: String) -> bool: return view.units.has(id))
	return view
