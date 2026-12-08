extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const State = preload("res://game/rules/state.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Log = preload("res://game/core/eventlog.gd")
const Ids = preload("res://game/core/ids.gd")

static func create_battle(db: Variant, setup: Dictionary, seed: Variant) -> Dictionary:
	var rng := Rng.create_rng(seed)
	if not Result.is_ok(rng):
		return rng
	var fill: Dictionary = db.require_def("terrain", setup.map.fill)
	if not Result.is_ok(fill):
		return fill
	var terrain := []
	var width: int = setup.map.width
	var height: int = setup.map.height
	if width < 0 or height < 0:
		return Result.failure("非法地圖尺寸")
	terrain.resize(width * height)
	terrain.fill(fill.value.id)
	var s := {"round": 0, "order": [], "units": {}, "persons": {},
		"map": {"def": setup.id, "width": width, "height": height, "terrain": terrain, "featureHp": {}},
		"factions": {}, "knowledge": {}, "rng": rng.value, "pending": [], "log": Log.create_log(), "rt": State.new_runtime()}
	var ctx := {"db": db, "s": s}
	var map_status: Variant = _setup_map(ctx, setup.map)
	if State.failed(map_status):
		return map_status
	var runtime: Dictionary = s.rt
	var objectives := Clone.clone_value(setup.objectives)
	if not Result.is_ok(objectives):
		return objectives
	runtime["objectives"] = objectives.value
	runtime["maxRounds"] = setup.get("maxRounds")
	runtime["noRetreat"] = setup.get("noRetreat", false)
	for key: String in ["scriptedAccuracyBase", "conventionalFactor"]:
		if setup.get("rules", {}).has(key):
			runtime[key] = setup.rules[key]
	var allies: Dictionary = setup.get("allies", {})
	for slot: String in allies:
		for ally: String in allies[slot]:
			runtime.allies[slot] = State.unique_sorted(runtime.allies.get(slot, []) + [ally])
			runtime.allies[ally] = State.unique_sorted(runtime.allies.get(ally, []) + [slot])
	var factions: Dictionary = setup.get("factions", {})
	var slots := factions.keys()
	for init: Dictionary in setup.units:
		slots.append(init.owner)
	for objective: Dictionary in setup.objectives:
		slots.append(objective["for"])
	for slot: String in State.unique_sorted(slots):
		s.factions[slot] = {"faction": factions.get(slot, slot), "retreated": [], "lost": [], "captured": []}
		s.knowledge[slot] = {"visible": [], "lastSeen": {}, "revealed": {}}
	for init: Dictionary in setup.units:
		if s.units.has(init.id) or not State.in_bounds(s, init.pos) or State.unit_at(ctx, init.pos) != null:
			return Result.failure("非法部署：" + init.id)
		var created := State.make_unit(ctx, init)
		if State.failed(created):
			return created
		if State.is_active(ctx, init.id):
			s.order.append(init.id)
	for objective: Dictionary in runtime.objectives:
		if objective.kind not in ["capture", "killTarget"]:
			continue
		var targets := []
		if objective.params.get("unit") is String:
			targets.append(objective.params.unit)
		if objective.params.get("units") is Array:
			targets.append_array(objective.params.units)
		for id: Variant in targets:
			if id is String and runtime.unitStatus.get(id) == "presence":
				return Result.failure("在場單位不可作為強制擊殺或捕捉目標")
	for p: Dictionary in s.persons.values():
		p.will["burden"] = p.pools.get("burden", {}).get("cur", 0)
	return Result.success(s)

static func _setup_map(ctx: Dictionary, setup: Dictionary) -> Variant:
	var s: Dictionary = ctx.s
	if setup.has("objects"):
		var objects := {}
		for object: Dictionary in setup.objects:
			if objects.has(object.id) or not State.in_bounds(s, object.at):
				return Result.failure("非法戰場物件")
			objects[object.id] = true
			for ref: Variant in object.get("effects", []):
				var def := State.require_def(ctx, "effect", ref if ref is String else ref.effect)
				if State.failed(def):
					return def
		var cloned_objects := Clone.clone_value(setup.objects)
		if not Result.is_ok(cloned_objects):
			return cloned_objects
		s.map["objects"] = cloned_objects.value
	for key: String in ["exits", "exitsBySlot", "deployZones"]:
		if setup.has(key):
			var cloned := Clone.clone_value(setup[key])
			if not Result.is_ok(cloned):
				return cloned
			s.rt[key] = cloned.value
	var globals := Clone.clone_value(State.nullish(setup.get("globals"), {}))
	if not Result.is_ok(globals):
		return globals
	s.rt["globals"] = globals.value
	var feature_hp := {}
	var width: int = s.map.width
	for c: Dictionary in setup.get("cells", []):
		if not State.in_bounds(s, c.at):
			return Result.failure("地形座標超出地圖")
		var terrain := State.require_def(ctx, "terrain", c.terrain)
		if State.failed(terrain):
			return terrain
		s.map.terrain[int(c.at.y * width + c.at.x)] = terrain.id
		feature_hp[Ids.cell_key(c.at.x, c.at.y)] = c.get("hp")
	for index: int in range(s.map.terrain.size()):
		var terrain := State.require_def(ctx, "terrain", s.map.terrain[index])
		if State.failed(terrain):
			return terrain
		if terrain.has("destructible"):
			var key := Ids.cell_key(index % width, floorf(float(index) / float(width)))
			var hp: Variant = feature_hp.get(key)
			s.map.featureHp[key] = terrain.destructible.hp if hp == null else hp
	return null
