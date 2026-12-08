extends RefCounted
const Result = preload("res://game/core/result.gd")
const Num = preload("res://game/core/numexpr.gd")

static func instantiate_pools(declarations: Array, attrs: Dictionary, tags: Array = []) -> Dictionary:
	var pools: Dictionary = {}; var grouped: Dictionary = {}
	for d in declarations:
		if not grouped.has(d.id):
			grouped[d.id] = []
		grouped[d.id].append(d)
	var ctx := {"ref": Num.object_refs({"self": {"attrs": attrs, "pools": pools}}), "hasTag": func(tag: String) -> bool: return tag in tags}
	var keys: Array = grouped.keys(); keys.sort()
	for id in keys:
		pools[id] = {"cur": 0, "max": 0, "regen": 0, "band": -1}
	for id in keys:
		var ds: Array = grouped[id]; var d: Dictionary = ds[0]; var pool: Dictionary = pools[id]
		var unbounded := false
		for v in ds:
			if v.max == null:
				unbounded = true
		var max_value := 0.0; var regen := 0.0
		for v in ds:
			if not unbounded:
				var m := Num.eval_num(v.max, ctx)
				if not Result.is_ok(m):
					return m
				max_value += float(m.value)
			var r := Num.eval_num(v.regen, ctx)
			if not Result.is_ok(r):
				return r
			regen += float(r.value)
		pool["max"] = 9007199254740991 if unbounded else max_value
		pool["regen"] = regen
		var initial := Num.eval_num(d.initial, ctx)
		if not Result.is_ok(initial):
			return initial
		pool["cur"] = maxf(float(d.min), float(initial.value))
		if d.capKind == "hard":
			pool["cur"] = minf(pool.cur, pool.max)
		if not is_finite(float(pool.cur)) or not is_finite(float(pool.max)) or not is_finite(float(pool.regen)):
			return Result.failure("池溢位：%s" % id)
	return Result.success(pools)

static func instantiate_person(db: RefCounted, id: String, def: String) -> Dictionary:
	var found: Dictionary = db.require_def("person", def)
	if not Result.is_ok(found):
		return found
	var d: Dictionary = found.value
	var pools := instantiate_pools(d.pools, d.attrs, d.tags)
	if not Result.is_ok(pools):
		return pools
	var will := {"burden": 0, "resonance": {}}
	if d.kind == "soul":
		will["soulTree"] = {"nodes": [], "research": 0, "companionship": 0}
	return Result.success({"id": id, "def": d.id, "attrsBase": d.attrs.duplicate(), "pools": pools.value, "contribs": [], "effects": [], "morale": "steady", "will": will, "xp": 0, "level": 1})

static func instantiate_mech(db: RefCounted, id: String, frame_id: String, components: Dictionary = {}) -> Dictionary:
	var f: Dictionary = db.require_def("frame", frame_id)
	if not Result.is_ok(f):
		return f
	var frame: Dictionary = f.value
	var b: Dictionary = db.require_def("bodyplan", frame.bodyPlan)
	if not Result.is_ok(b):
		return b
	var body: Dictionary = b.value; var installed: Array = []
	var keys: Array = components.keys(); keys.sort()
	for slot_id in keys:
		var part: Variant = null; var slot: Variant = null
		for p in body.parts:
			for sl in p.slots:
				if sl.id == slot_id:
					part = p; slot = sl
		var c: Dictionary = db.require_def("component", components[slot_id])
		if not Result.is_ok(c):
			return c
		var def: Dictionary = c.value
		if slot == null or slot.type != def.slot or slot.size < def.size:
			return Result.failure("不相容部件槽：%s/%s" % [frame_id, slot_id])
		for add in def.get("layersAdd", []):
			if not body.parts.any(func(p: Dictionary) -> bool: return p.id == add.part):
				return Result.failure("部件附加部位不存在：%s" % add.part)
		installed.append({"slot": slot_id, "part": part.id, "def": def})
	var declarations: Array = frame.pools.duplicate()
	for c in installed:
		declarations.append_array(c.def.pools)
	var pools := instantiate_pools(declarations, frame.baseAttrs, frame.tags)
	if not Result.is_ok(pools):
		return pools
	var mech := {"id": id, "frame": frame.id, "core": frame.get("core", true), "owner": "player", "pos": {"x": 0, "y": 0}, "parts": {}, "pools": pools.value, "contribs": [], "effects": [], "seats": {}, "controlMode": "none", "cooldowns": {}, "sustained": []}
	var parts: Array = body.parts.duplicate(); parts.sort_custom(func(a: Dictionary, bb: Dictionary) -> bool: return a.id < bb.id)
	for part in parts:
		var layers: Array = part.layers.duplicate()
		for c in installed:
			for add in c.def.get("layersAdd", []):
				if add.part == part.id:
					var at: int = int(add.insertAt)
					if at < 0:
						at = maxi(0, layers.size() + at)
					layers.insert(mini(at, layers.size()), add.layer)
		var ls: Array = layers.map(func(layer: Dictionary) -> Dictionary: return {"hp": layer.hp, "broken": false})
		for c in installed:
			if c.part == part.id and c.def.has("hp"):
				ls.append({"hp": c.def.hp, "broken": false})
		var slots: Array = part.slots.duplicate(); slots.sort_custom(func(a: Dictionary, bb: Dictionary) -> bool: return a.id < bb.id)
		var cs: Dictionary = {}
		for slot in slots:
			cs[slot.id] = null
			for c in installed:
				if c.slot == slot.id:
					cs[slot.id] = c.def.id
		mech.parts[part.id] = {"layers": ls, "broken": false, "components": cs}
		for seat in part.get("seats", []):
			mech.seats[seat.id] = null
	return Result.success(mech)
