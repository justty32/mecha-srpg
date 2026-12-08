extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const State = preload("res://game/rules/state.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Pools = preload("res://game/rules/pools.gd")
const Result = preload("res://game/core/result.gd")

static func _initialize_pools(ctx: Dictionary, owner: Dictionary, declarations: Array) -> Variant:
	var state := Contribs.container(ctx, owner)
	if State.failed(state):
		return state
	var groups := {}
	for d: Dictionary in declarations:
		if not groups.has(d.id):
			groups[d.id] = []
		groups[d.id].append(d)
	var keys := State.sorted_keys(groups)
	for id: String in keys:
		state.pools[id] = {"cur": 0, "max": 0, "regen": 0, "band": -1}
	for id: String in keys:
		var ds: Array = groups[id]
		var first: Dictionary = ds[0]
		var p: Dictionary = state.pools[id]
		if ds.any(func(d: Dictionary) -> bool: return d.max == null):
			p["max"] = INF
		else:
			for d: Dictionary in ds:
				var evaluated := State.eval_num(ctx, d.max, owner)
				if not Result.is_ok(evaluated):
					return evaluated
				p["max"] = float(p.max) + float(evaluated.value)
		for d: Dictionary in ds:
			var evaluated := State.eval_num(ctx, d.regen, owner)
			if not Result.is_ok(evaluated):
				return evaluated
			p["regen"] = float(p.regen) + float(evaluated.value)
		var initial := State.eval_num(ctx, first.initial, owner)
		if not Result.is_ok(initial):
			return initial
		p["cur"] = maxf(first.min, initial.value)
		if first.capKind == "hard":
			p["cur"] = minf(p.cur, p.max)
	return null

static func make_person(ctx: Dictionary, id: String, def: String) -> Dictionary:
	var d := State.require_def(ctx, "person", def)
	if State.failed(d):
		return d
	var p := {"id": id, "def": d.id, "attrsBase": d.attrs.duplicate(), "contribs": [], "pools": {}, "effects": [],
		"morale": "steady", "will": {"burden": 0, "resonance": {}}, "xp": 0, "level": 1}
	if d.kind == "soul":
		p.will["soulTree"] = {"nodes": [], "research": 0, "companionship": 0}
	ctx.s.persons[id] = p
	var initialized: Variant = _initialize_pools(ctx, {"person": id}, d.pools)
	return initialized if State.failed(initialized) else p

static func make_unit(ctx: Dictionary, init: Dictionary) -> Dictionary:
	if init.has("frame") == init.has("monster"):
		return Result.failure("frame 與 monster 必須二擇一")
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var identity := State.require_def(ctx, "frame", init.frame) if init.has("frame") else State.require_def(ctx, "species", init.monster.species)
	if State.failed(identity):
		return identity
	var frame: String = identity.id
	var u := {"id": init.id, "moveSpent": 0, "frame": frame, "core": init.get("core", identity.get("core", true) if init.has("frame") else true),
		"owner": init.owner, "pos": init.pos.duplicate(), "parts": {}, "pools": {}, "contribs": [], "effects": [], "seats": {},
		"controlMode": "none", "cooldowns": {}, "sustained": []}
	for key: String in ["crew", "facing"]:
		if init.has(key):
			u[key] = init[key]
	ctx.s.units[init.id] = u
	runtime.unitStatus[init.id] = "active"
	var monster_def := {}
	if init.has("monster"):
		var monster := {"species": frame, "grade": init.monster.grade}
		if init.monster.has("def"):
			monster_def = State.require_def(ctx, "monster", init.monster.def)
			if State.failed(monster_def):
				return monster_def
			monster["def"] = monster_def.id
		runtime.monsters[init.id] = monster
	var parts: Variant = State.part_defs(ctx, u.id)
	if State.failed(parts):
		return parts
	var seat_decls := []
	for p: Dictionary in parts:
		var state := {"layers": [], "broken": false, "components": {}}
		u.parts[p.id] = state
		var slots: Array = p.slots.duplicate()
		slots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return State.key_precedes(a.id, b.id))
		for slot: Dictionary in slots:
			var installed: Variant = init.get("components", {}).get(slot.id)
			var id: Variant = null
			if installed != null:
				var def := State.require_def(ctx, "component", installed)
				if State.failed(def):
					return def
				id = def.id
			state.components[slot.id] = id
		for seat: Dictionary in p.get("seats", []):
			u.seats[seat.id] = null
			seat_decls.append(seat)
	for p: Dictionary in parts:
		var layers: Variant = State.layer_defs(ctx, u.id, p.id)
		if State.failed(layers):
			return layers
		for layer: Dictionary in layers:
			u.parts[p.id].layers.append({"hp": layer.hp, "broken": false})
	var view := State.frame_view(ctx, u.id)
	if State.failed(view):
		return view
	var declarations: Array = view.pools.duplicate()
	for component: Dictionary in State.components_of(u):
		var def := State.require_def(ctx, "component", component.id)
		if State.failed(def):
			return def
		declarations.append_array(def.pools)
	Pools.append_crew_pools(ctx, u, declarations)
	var initialized: Variant = _initialize_pools(ctx, {"unit": u.id}, declarations)
	if State.failed(initialized):
		return initialized
	for c: Dictionary in monster_def.get("attrMods", []):
		var contribution := c.duplicate()
		contribution["source"] = monster_def.id
		var added: Variant = Contribs.add_contrib(ctx, {"unit": u.id}, contribution)
		if State.failed(added):
			return added
	var entries: Array = init.get("persons", [])
	for entry: Dictionary in entries:
		var seat: Variant = State.find_id(seat_decls, entry.seat)
		if seat == null or seat.accepts.is_empty():
			return Result.failure("缺少座位：" + entry.seat)
		var p := make_person(ctx, entry.id, entry.def)
		if State.failed(p):
			return p
		p["seat"] = {"mech": u.id, "role": seat.accepts[0]}
		u.seats[entry.seat] = p.id
	var seats: Variant = State.seats_of(ctx, u.id)
	if State.failed(seats):
		return seats
	if seats.any(func(seat: Dictionary) -> bool: return seat.role == "pilot"):
		u["controlMode"] = "pilot"
	elif seats.any(func(seat: Dictionary) -> bool: return seat.role == "soul"):
		u["controlMode"] = "soul"
	elif init.has("monster"):
		u["controlMode"] = "instinct"
	elif u.has("crew") and seats.is_empty():
		u["controlMode"] = "scripted"
	var overrides: Variant = _apply_overrides(ctx, init, u, entries, seats)
	if State.failed(overrides):
		return overrides
	if init.has("presence"):
		if not entries.is_empty():
			return Result.failure("在場單位不可配置人物")
		var effect := State.require_def(ctx, "effect", init.presence.aura)
		if State.failed(effect):
			return effect
		var presence: Dictionary = init.presence.duplicate()
		presence["aura"] = effect.id
		if not runtime.has("presences"):
			runtime["presences"] = {}
		runtime.presences[u.id] = presence
		runtime.unitStatus[u.id] = "presence"
	return u

static func _clamp_to(ctx: Dictionary, owner: Dictionary, pool: Dictionary, id: String, value: float) -> Variant:
	var decls: Variant = Pools.pool_decls(ctx, owner)
	if State.failed(decls):
		return decls
	var d: Variant = State.find_id(decls, id)
	pool["cur"] = value if d == null else maxf(d.min, minf(pool.max, value) if d.capKind == "hard" else value)
	return null

static func _apply_overrides(ctx: Dictionary, init: Dictionary, u: Dictionary, entries: Array, seats: Array) -> Variant:
	var pools: Dictionary = init.get("pools", {})
	for id: String in State.sorted_keys(pools):
		if u.pools.has(id):
			var status: Variant = _clamp_to(ctx, {"unit": u.id}, u.pools[id], id, pools[id])
			if State.failed(status):
				return status
		for seat: Dictionary in seats:
			var p := State.person(ctx, seat.person)
			if State.failed(p):
				return p
			if p.pools.has(id):
				var status: Variant = _clamp_to(ctx, {"person": p.id}, p.pools[id], id, pools[id])
				if State.failed(status):
					return status
	for id: String in init.get("parts", {}):
		if not u.parts.has(id):
			return Result.failure("缺少部位：" + id)
		var part := Clone.clone_value(init.parts[id])
		if not Result.is_ok(part):
			return part
		u.parts[id].merge(part.value, true)
	if init.has("controlMode"):
		u["controlMode"] = init.controlMode
	if State.nullish(init.get("effects")) != null:
		var effects := Clone.clone_value(init.effects)
		if not Result.is_ok(effects):
			return effects
		u["effects"] = effects.value
	for entry: Dictionary in entries:
		if State.nullish(entry.get("state")) != null:
			if not entry.state is Dictionary:
				return Result.failure("非法人物狀態：" + entry.id)
			if entry.state.has("will") and not entry.state.will is Dictionary:
				return Result.failure("非法人物意志狀態：" + entry.id)
			var person_state := Clone.clone_value(entry.state)
			if not Result.is_ok(person_state):
				return person_state
			ctx.s.persons[entry.id].merge(person_state.value, true)
	var states := [u]
	for entry: Dictionary in entries:
		var p: Dictionary = ctx.s.persons[entry.id]
		states.append(p)
		var values: Variant = _eval_imported_contribs(ctx, p)
		if State.failed(values):
			return values
	var runtime: Dictionary = ctx.s.rt
	for state: Dictionary in states:
		for effect: Dictionary in state.effects:
			runtime["nextUid"] = maxf(runtime.nextUid, float(effect.uid) + 1.0)
		for c: Dictionary in state.contribs:
			var prefix: String = c.id
			var suffix := prefix.substr(1)
			if prefix.begins_with("c") and not suffix.is_empty() and _decimal(suffix):
				runtime["nextContrib"] = maxf(runtime.nextContrib, float(suffix) + 1.0)
	return null

static func _decimal(text: String) -> bool:
	for i: int in range(text.length()):
		if text.unicode_at(i) < 48 or text.unicode_at(i) > 57:
			return false
	return true

static func _eval_imported_contribs(ctx: Dictionary, p: Dictionary) -> Variant:
	var all: Array = p.contribs
	var kept := []
	var pending := []
	for c: Dictionary in all:
		if c.value is float or c.value is int:
			kept.append(c)
		else:
			pending.append(c)
	if pending.is_empty():
		return null
	p["contribs"] = kept
	var values := []
	for c: Dictionary in pending:
		var result := State.eval_num(ctx, c.value, {"person": p.id})
		if not Result.is_ok(result):
			p["contribs"] = all
			return result
		values.append(result.value)
	p["contribs"] = all
	for i: int in range(pending.size()):
		pending[i]["value"] = values[i]
	return null
