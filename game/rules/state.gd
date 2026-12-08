extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const MonsterViews = preload("res://game/rules/monster_views.gd")
const RuleExpression = preload("res://game/rules/expression.gd")

static func failed(value: Variant) -> bool:
	return value is Dictionary and value.get("ok") == false and value.has("error")

static func nullish(value: Variant, fallback: Variant = null) -> Variant:
	return fallback if value == null or Undefined.is_undefined(value) else value

static func key_precedes(a: String, b: String) -> bool:
	return Canonical._utf16_less(a, b)

static func sorted_keys(table: Dictionary) -> Array:
	var keys := table.keys()
	keys.sort_custom(key_precedes)
	return keys

static func unique_sorted(items: Array) -> Array:
	var by_value := {}
	for value: Variant in items:
		by_value[value] = true
	return sorted_keys(by_value)

static func find_id(items: Array, id: String) -> Variant:
	for item: Dictionary in items:
		if item.id == id:
			return item
	return null

static func new_runtime() -> Dictionary:
	return {"allies": {}, "globals": {}, "nextUid": 0, "nextContrib": 0, "actionSeq": 0, "active": null,
		"acted": [], "waited": [], "waitUsed": [], "reactUsed": {}, "commander": {}, "unitStatus": {}, "monsters": {},
		"moraleStreak": {}, "berserkFrom": {}, "xpGained": {}, "fieldEffects": [], "objectives": [], "maxRounds": null,
		"exits": [], "noRetreat": false, "outcome": null}

static func rt(s: Dictionary) -> Dictionary:
	return s.rt if s.has("rt") else Result.failure("缺少 rules runtime")

static func emit(ctx: Dictionary, type: String, payload: Dictionary = {}) -> Dictionary:
	var runtime := rt(ctx.s)
	if failed(runtime):
		return runtime
	var entry := {"round": ctx.s.round, "type": type, "payload": payload}
	if runtime.active != null:
		entry["turn"] = runtime.active
	var result := EventLog.append_event(ctx.s.log, entry)
	return result.value if Result.is_ok(result) else result

static func constant(ctx: Dictionary, key: String) -> Variant:
	var constants: Dictionary = ctx.db.rules.constants
	return constants[key] if constants.has(key) else Result.failure("缺少常數：" + key)

static func unit(ctx: Dictionary, id: String) -> Dictionary:
	return ctx.s.units[id] if ctx.s.units.has(id) else Result.failure("缺少單位：" + id)

static func person(ctx: Dictionary, id: String) -> Dictionary:
	return ctx.s.persons[id] if ctx.s.persons.has(id) else Result.failure("缺少人物：" + id)

static func require_def(ctx: Dictionary, kind: String, id: String) -> Dictionary:
	var result: Dictionary = ctx.db.require_def(kind, id)
	return result.value if Result.is_ok(result) else result

static func unit_tags(ctx: Dictionary, unit_id: String) -> Variant:
	var frame := frame_view(ctx, unit_id)
	if failed(frame):
		return frame
	var u := unit(ctx, unit_id)
	var tags: Array = frame.tags.duplicate()
	if not ctx.s.rt.monsters.has(unit_id) and u.get("core") == false:
		tags.append("conventional-arms")
	return _effect_tags(ctx, tags, u.effects)

static func person_tags(ctx: Dictionary, person_id: String) -> Variant:
	var p := person(ctx, person_id)
	if failed(p):
		return p
	var def := require_def(ctx, "person", p.def)
	if failed(def):
		return def
	return _effect_tags(ctx, def.tags.duplicate(), p.effects)

static func _effect_tags(ctx: Dictionary, tags: Array, effects: Array) -> Variant:
	for effect: Dictionary in effects:
		var def := require_def(ctx, "effect", effect.effect)
		if failed(def):
			return def
		tags.append_array(def.tags)
	return unique_sorted(tags)

static func frame_view(ctx: Dictionary, unit_id: String) -> Dictionary:
	var u := unit(ctx, unit_id)
	if failed(u):
		return u
	var runtime := rt(ctx.s)
	if failed(runtime):
		return runtime
	var monster: Variant = runtime.monsters.get(unit_id)
	if monster == null:
		return require_def(ctx, "frame", u.frame)
	var species := require_def(ctx, "species", monster.species)
	if failed(species):
		return species
	var abilities: Array = species.abilities
	var tags: Array = species.tags
	var key := ""
	if monster.has("def"):
		var def := require_def(ctx, "monster", monster.def)
		if failed(def):
			return def
		key = "%s:%s:%s" % [def.id, species.id, monster.grade]
		var cached: Variant = MonsterViews.find(ctx.db, "frames", key)
		if cached != null:
			return cached
		abilities = unique_sorted(abilities + def.get("extraAbilities", []))
		tags = unique_sorted(tags + def.tags)
	var frame := {"id": species.id, "name": species.name, "cls": "bio", "grade": monster.grade,
		"moveBudget": species.get("moveBudget", Undefined.value()), "bodyPlan": species.bodyPlan,
		"baseAttrs": species.baseAttrsByGrade.get(monster.grade, {}), "pools": species.pools,
		"innateAbilities": abilities, "repairPolicy": "repair-or-replace", "tags": tags}
	if not key.is_empty():
		return MonsterViews.publish(ctx.db, "frames", key, frame)
	return frame

static func part_defs(ctx: Dictionary, unit_id: String) -> Variant:
	var frame := frame_view(ctx, unit_id)
	if failed(frame):
		return frame
	var body := require_def(ctx, "bodyplan", frame.bodyPlan)
	if failed(body):
		return body
	var monster: Dictionary = ctx.s.rt.monsters.get(unit_id, {})
	if not monster.has("def"):
		return body.parts
	var def := require_def(ctx, "monster", monster.def)
	if failed(def):
		return def
	var cached: Variant = MonsterViews.find(ctx.db, "parts", def.id)
	if cached != null:
		return cached
	var parts := []
	for part: Dictionary in body.parts:
		var combined := part
		for override: Dictionary in def.get("partsOverride", []):
			if override.get("id") == part.id:
				combined = combined.duplicate()
				combined.merge(override, true)
		parts.append(combined)
	return MonsterViews.publish(ctx.db, "parts", def.id, parts)

static func components_of(u: Dictionary) -> Array:
	var items := []
	for part: String in sorted_keys(u.parts):
		for slot: String in sorted_keys(u.parts[part].components):
			var id: Variant = u.parts[part].components[slot]
			if id != null:
				items.append({"part": part, "slot": slot, "id": id})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return key_precedes(a.slot, b.slot) or (a.slot == b.slot and key_precedes(a.part, b.part)))
	return items

static func layer_defs(ctx: Dictionary, unit_id: String, part_id: String) -> Variant:
	var parts: Variant = part_defs(ctx, unit_id)
	if failed(parts):
		return parts
	var part: Variant = find_id(parts, part_id)
	if part == null:
		return Result.failure("缺少部位：" + part_id)
	var layers: Array = part.layers.duplicate()
	var inside := []
	for component: Dictionary in components_of(ctx.s.units[unit_id]):
		var def := require_def(ctx, "component", component.id)
		if failed(def):
			return def
		for add: Dictionary in def.get("layersAdd", []):
			if add.part == part_id:
				var index := int(add.insertAt)
				index = maxi(0, layers.size() + index) if index < 0 else mini(index, layers.size())
				layers.insert(index, add.layer)
		if component.part == part_id and def.has("hp"):
			inside.append({"type": "component", "hp": def.hp, "ablative": true, "resist": {}, "passThrough": {}, "structural": false})
	return layers + inside

static func seats_of(ctx: Dictionary, unit_id: String) -> Variant:
	var u := unit(ctx, unit_id)
	if failed(u):
		return u
	var parts: Variant = part_defs(ctx, unit_id)
	if failed(parts):
		return parts
	var declarations := []
	for part: Dictionary in parts:
		declarations.append_array(part.get("seats", []))
	var seats := []
	for seat: String in sorted_keys(u.seats):
		var occupant: Variant = u.seats[seat]
		var decl: Variant = find_id(declarations, seat)
		if occupant != null and decl != null and not decl.accepts.is_empty():
			seats.append({"seat": seat, "role": decl.accepts[0], "person": occupant})
	return seats

static func is_active(ctx: Dictionary, unit_id: String) -> Variant:
	var runtime := rt(ctx.s)
	return runtime if failed(runtime) else runtime.unitStatus.get(unit_id) == "active"

static func unit_at(ctx: Dictionary, cell: Dictionary) -> Variant:
	var runtime := rt(ctx.s)
	if failed(runtime):
		return runtime
	for id: String in sorted_keys(ctx.s.units):
		var pos: Dictionary = ctx.s.units[id].pos
		if runtime.unitStatus.get(id) in ["active", "derelict", "presence"] and pos.x == cell.x and pos.y == cell.y:
			return id
	return null

static func terrain_at(ctx: Dictionary, cell: Dictionary) -> Dictionary:
	if not in_bounds(ctx.s, cell):
		return Result.failure("座標超出地圖")
	return require_def(ctx, "terrain", ctx.s.map.terrain[int(cell.y * ctx.s.map.width + cell.x)])

static func in_bounds(s: Dictionary, cell: Dictionary) -> bool:
	for key: String in ["x", "y"]:
		var value: Variant = cell.get(key)
		if not (value is int or value is float) or not is_finite(value) or floorf(value) != value:
			return false
	return cell.x >= 0 and cell.y >= 0 and cell.x < s.map.width and cell.y < s.map.height

static func distance(a: Dictionary, b: Dictionary) -> float:
	return maxf(absf(float(a.x) - float(b.x)), absf(float(a.y) - float(b.y)))

static func hostile(ctx: Dictionary, a: String, b: String) -> Variant:
	var ua := unit(ctx, a)
	if failed(ua):
		return ua
	var ub := unit(ctx, b)
	if failed(ub):
		return ub
	return hostile_slots(ctx, ua.owner, ub.owner)

static func hostile_slots(ctx: Dictionary, a: String, b: String) -> Variant:
	if a == "berserk" or b == "berserk":
		return true
	var runtime := rt(ctx.s)
	if failed(runtime):
		return runtime
	return a != b and b not in runtime.get("allies", {}).get(a, [])

static func commander_of(ctx: Dictionary, unit_id: String) -> Variant:
	var runtime := rt(ctx.s)
	if failed(runtime):
		return runtime
	if runtime.commander.has(unit_id):
		return runtime.commander[unit_id]
	var seats: Variant = seats_of(ctx, unit_id)
	if failed(seats):
		return seats
	for role: String in ["pilot", "soul"]:
		for seat: Dictionary in seats:
			if seat.role == role:
				return seat.person
	return null

static func eval_ctx_for(ctx: Dictionary, self_subject: Dictionary, target: Variant = null) -> Dictionary:
	return RuleExpression.eval_ctx_for(ctx, self_subject, target)

static func eval_num(ctx: Dictionary, expression: Variant, subject: Dictionary, target: Variant = null) -> Dictionary:
	return RuleExpression.eval_num(ctx, expression, subject, target)

static func make_person(ctx: Dictionary, id: String, def: String) -> Dictionary:
	var script: Variant = ModuleCache.resolve_module("unit_setup")
	return script.make_person(ctx, id, def)

static func make_unit(ctx: Dictionary, init: Dictionary) -> Dictionary:
	var script: Variant = ModuleCache.resolve_module("unit_setup")
	return script.make_unit(ctx, init)
static func eval_cond(ctx: Dictionary, expression: Variant, subject: Dictionary, target: Variant = null) -> Dictionary:
	return RuleExpression.eval_cond(ctx, expression, subject, target)
