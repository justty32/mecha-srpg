extends RefCounted

const Rules = preload("res://game/rules/index.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Ids = preload("res://game/core/ids.gd")
const Result = preload("res://game/core/result.gd")

var _db: Variant
var _snapshot: Variant
var _costs: Dictionary = {}

static func create_rules_query(db: Variant, snapshot: Variant = null) -> RefCounted:
	return new(db, snapshot)


static func create_rules_exec(db: Variant) -> Callable:
	return func(s: Dictionary, cmd: Dictionary) -> Dictionary: return Rules.try_command({"db": db, "s": s}, cmd)


func _init(db: Variant, snapshot: Variant = null) -> void:
	_db = db
	_snapshot = snapshot


func _ctx(s: Dictionary) -> Dictionary:
	return {"db": _db, "s": s}


func for_snapshot(s: Dictionary) -> RefCounted:
	return create_rules_query(_db, s)


func prediction_state(s: Dictionary) -> Dictionary:
	return Clone.clone_battle_state(s, func(event: Dictionary) -> bool:
		return event.type in ["PersonDied", "ControlChanged"])


func in_bounds(s: Dictionary, cell: Dictionary) -> Variant:
	return Rules.in_bounds(s, cell)


func exits_for(s: Dictionary, slot: String) -> Variant:
	return Rules.exits_for(s, slot)


func retreat_cells_for(s: Dictionary, slot: String) -> Variant:
	return Rules.retreat_cells_for(s, slot)


func distance(a: Dictionary, b: Dictionary) -> Variant:
	return Rules.distance(a, b)


func unit_at(s: Dictionary, cell: Dictionary) -> Variant:
	return Rules.unit_at(_ctx(s), cell)


func hostile(s: Dictionary, a: String, b: String) -> Variant:
	return Rules.hostile(_ctx(s), a, b)


func hostile_slots(s: Dictionary, a: String, b: String) -> Variant:
	return Rules.hostile_slots(_ctx(s), a, b)


func commander_of(s: Dictionary, id: String) -> Variant:
	return Rules.commander_of(_ctx(s), id)


func unit_tags(s: Dictionary, id: String) -> Variant:
	return Rules.unit_tags(_ctx(s), id)


func part_defs(s: Dictionary, id: String) -> Variant:
	return Rules.part_defs(_ctx(s), id)


func layer_defs(s: Dictionary, id: String, part: String) -> Variant:
	return Rules.layer_defs(_ctx(s), id, part)


func abilities_of(s: Dictionary, id: String) -> Variant:
	return Rules.abilities_of(_ctx(s), id)


func pool_decls(s: Dictionary, id: String) -> Variant:
	return Rules.pool_decls(_ctx(s), {"unit": id})


func check_ability(s: Dictionary, id: String, ability: String, target: Variant = null) -> Variant:
	return Rules.check_ability(_ctx(s), id, ability, target)


func hit_chance(s: Dictionary, id: String, ability: String, target: String, part: Variant = null) -> Variant:
	return Rules.hit_chance(_ctx(s), id, ability, target, part)


func is_active(s: Dictionary, id: String) -> Variant:
	return Rules.is_active(_ctx(s), id) if s.units.has(id) else false


func _subject(s: Dictionary, id: String) -> Variant:
	var person: Variant = commander_of(s, id)
	if Query.failed(person):
		return person
	return {"unit": id, "person": person} if person != null else {"unit": id}


func los(s: Dictionary, from: Dictionary, to: Dictionary) -> Variant:
	var x: int = from.x
	var y: int = from.y
	var dx := absi(int(to.x) - x)
	var dy := -absi(int(to.y) - y)
	var sx := 1 if x < to.x else -1
	var sy := 1 if y < to.y else -1
	var error := dx + dy
	while x != to.x or y != to.y:
		var twice := 2 * error
		if twice >= dy:
			error += dy
			x += sx
		if twice <= dx:
			error += dx
			y += sy
		if x == to.x and y == to.y:
			break
		var terrain: Variant = Rules.terrain_at(_ctx(s), {"x": x, "y": y})
		if Query.failed(terrain):
			return terrain
		if terrain.blocksLos:
			return false
	return true


func perception(s: Dictionary, id: String) -> Variant:
	return role_attr(s, id, "perception")


func unit_grade(s: Dictionary, id: String) -> Variant:
	var frame: Variant = Rules.frame_view(_ctx(s), id)
	if Query.failed(frame):
		return frame
	return frame.grade


func frame_ai_profile(s: Dictionary, id: String) -> Variant:
	var frame: Variant = Rules.frame_view(_ctx(s), id)
	if Query.failed(frame):
		return frame
	var profile_id: Variant = frame.get("aiProfile")
	if profile_id == null or profile_id == "":
		return null
	var profile: Dictionary = _db.require_def("aiprofile", profile_id)
	if not Result.is_ok(profile):
		return profile
	return {"policy": profile.value.policy, "params": profile.value.params.duplicate()}


func species_intent(s: Dictionary, id: String) -> Variant:
	var monster: Variant = Query.runtime(s).get("monsters", {}).get(id)
	if monster == null:
		return null
	var species: Dictionary = _db.require_def("species", monster.species)
	if not Result.is_ok(species):
		return species
	var profile: Variant = _db.get_def("aiprofile", species.value.get("aiProfile", ""))
	return {"behaviors": species.value.get("behaviors", {}).keys(), "params": {} if profile == null else profile.params}


func _all_costs(s: Dictionary, id: String) -> Variant:
	if not is_same(s, _snapshot):
		return Rules.reachable(_ctx(s), id)
	if not _costs.has(id):
		var costs: Variant = Rules.reachable(_ctx(s), id)
		if Query.failed(costs):
			return costs
		_costs[id] = costs
	return _costs[id]


func reachable(s: Dictionary, id: String) -> Variant:
	var costs: Variant = _all_costs(s, id)
	if Query.failed(costs):
		return costs
	var pos: Dictionary = s.units[id].pos
	var start := Ids.cell_key(pos.x, pos.y)
	var out: Dictionary = {}
	for key: String in Query.keys(costs):
		if key != start:
			out[key] = costs[key]
	return out


func path_to(s: Dictionary, id: String, to: Dictionary) -> Variant:
	var costs: Variant = _all_costs(s, id)
	if Query.failed(costs):
		return costs
	var pos: Dictionary = s.units[id].pos
	if not costs.has(Ids.cell_key(to.x, to.y)) or distance(to, pos) == 0:
		return null
	var path: Array = []
	var current := to.duplicate()
	while distance(current, pos) != 0:
		path.push_front(current)
		var prev: Variant = _previous(s, id, costs, current)
		if prev == null or Query.failed(prev):
			return prev
		current = prev
	return path


func _previous(s: Dictionary, id: String, costs: Dictionary, current: Dictionary) -> Variant:
	var here: float = costs[Ids.cell_key(current.x, current.y)]
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var cell := {"x": current.x + dx, "y": current.y + dy}
			var cost: Variant = costs.get(Ids.cell_key(cell.x, cell.y))
			if cost == null:
				continue
			var step: Variant = Rules.step_cost(_ctx(s), id, cell, current)
			if Query.failed(step):
				return step
			if step != null and float(cost) + float(step) == here:
				return cell
	return null


func _definition(kind: String, id: String) -> Variant:
	var result: Dictionary = _db.require_def(kind, id)
	if not Result.is_ok(result):
		return result
	return result.value


func ability_def(id: String) -> Variant:
	return _definition("ability", id)


func effect_def(id: String) -> Variant:
	return _definition("effect", id)


func role_attr(s: Dictionary, id: String, role: String) -> Variant:
	var subject: Variant = _subject(s, id)
	if Query.failed(subject):
		return subject
	return Rules.role_attr(_ctx(s), subject, role)


func ability_range(s: Dictionary, id: String, ability: String) -> Variant:
	var def: Variant = ability_def(ability)
	if Query.failed(def):
		return def
	var low: Variant = eval_num(s, def.target.range.min, id)
	if Query.failed(low):
		return low
	var high: Variant = eval_num(s, def.target.range.max, id)
	if Query.failed(high):
		return high
	return {"min": low, "max": high}


func eval_num(s: Dictionary, expr: Variant, id: String, target: Variant = null) -> Variant:
	var subject: Variant = _subject(s, id)
	if Query.failed(subject):
		return subject
	var result: Variant = Rules.eval_num(_ctx(s), expr, subject, {"unit": target} if target != null else null)
	if not Result.is_ok(result):
		return result
	return result.value


func preview_command(s: Dictionary, cmd: Dictionary) -> Variant:
	var preview: Variant = Rules.preview_command(_ctx(s), cmd)
	if Query.failed(preview):
		return preview
	return preview.result if Query.failed(preview.result) else preview
