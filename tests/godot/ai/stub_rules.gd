extends RefCounted
## 對照 test/ai/stub-rules.ts 的查詢與執行。

const Query = preload("res://game/ai/rules_query.gd")
const Ids = preload("res://game/core/ids.gd")
const Num = preload("res://game/core/numexpr.gd")
const Result = preload("res://game/core/result.gd")
const Effect = preload("res://tests/godot/ai/stub_actions.gd")
const DEFAULT_PARTS := [
	{"id": "torso", "functions": ["core"], "layers": [{"type": "armor", "hp": 40}, {"type": "structure", "hp": 30}]},
	{"id": "legs", "functions": ["locomotion"], "layers": [{"type": "armor", "hp": 20}, {"type": "structure", "hp": 20}]},
]

var abilities: Dictionary
var frame_profile: Variant
var species_profiles: Dictionary = {}
var slots: Callable = Callable()
var failure: String = ""
var calls: Array = []

func _init(defs: Dictionary) -> void:
	abilities = defs


func effect_def(id: String) -> Dictionary:
	return Result.failure("未知替身效果：" + id)


func pool_decls(_s: Dictionary, _id: String) -> Array:
	return []


func exits_for(s: Dictionary, slot: String) -> Array:
	return s.rt.get("exitsBySlot", {}).get(slot, s.rt.exits).duplicate(true)


func retreat_cells_for(s: Dictionary, slot: String) -> Array:
	if s.rt.noRetreat:
		return []
	var cells := exits_for(s, slot)
	if not cells.is_empty() or s.rt.get("exitsBySlot", {}).has(slot):
		return cells
	for y: int in s.map.height:
		for x: int in s.map.width:
			if x == 0 or y == 0 or x == s.map.width - 1 or y == s.map.height - 1:
				cells.append({"x": x, "y": y})
	return cells


func role_attr(_s: Dictionary, _id: String, _attr: String) -> float:
	return 0.0


func in_bounds(s: Dictionary, c: Dictionary) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < s.map.width and c.y < s.map.height


func distance(a: Dictionary, b: Dictionary) -> float:
	return maxf(absf(a.x - b.x), absf(a.y - b.y))


func unit_at(s: Dictionary, c: Dictionary) -> Variant:
	for id: String in Query.keys(s.units):
		if Query.status(s, id) not in ["dead", "retreated", "captured"] and distance(s.units[id].pos, c) == 0:
			return id
	return null


func is_active(s: Dictionary, id: String) -> bool:
	return s.units.has(id) and Query.runtime(s).get("unitStatus", {}).get(id, "active") == "active"


func hostile(s: Dictionary, a: String, b: String) -> bool:
	return s.units.has(a) and s.units.has(b) and hostile_slots(s, s.units[a].owner, s.units[b].owner)


func hostile_slots(s: Dictionary, a: String, b: String) -> bool:
	return slots.call(s, a, b) if slots.is_valid() else a == "berserk" or a != b


func commander_of(s: Dictionary, id: String) -> Variant:
	return Query.runtime(s).get("commander", {}).get(id)


func blocked(s: Dictionary, c: Dictionary) -> bool:
	return s.stub.walls.any(func(w: Dictionary) -> bool: return distance(w, c) == 0)


func los(s: Dictionary, from: Dictionary, to: Dictionary) -> bool:
	var x: int = from.x
	var y: int = from.y
	var dx := absi(int(to.x) - x)
	var dy := -absi(int(to.y) - y)
	var sx := 1 if x < to.x else -1
	var sy := 1 if y < to.y else -1
	var err := dx + dy
	while x != to.x or y != to.y:
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
		if x == to.x and y == to.y:
			break
		if blocked(s, {"x": x, "y": y}):
			return false
	return true


func perception(s: Dictionary, id: String) -> Variant:
	if failure == "perception":
		calls.append("perception")
		return Result.failure("stub perception failure")
	return s.stub.units.get(id, {}).get("perception", 5)


func unit_grade(s: Dictionary, id: String) -> String:
	return s.stub.units.get(id, {}).get("grade", "C")


func unit_tags(s: Dictionary, id: String) -> Array:
	return s.stub.units.get(id, {}).get("tags", []).duplicate()


func species_intent(_s: Dictionary, id: String) -> Variant:
	return species_profiles.get(id)


func frame_ai_profile(_s: Dictionary, _id: String) -> Variant:
	return frame_profile


func part_defs(s: Dictionary, id: String) -> Array:
	var result: Array = []
	for part: Dictionary in s.stub.units.get(id, {}).get("parts", DEFAULT_PARTS):
		var layers: Array = []
		for layer: Dictionary in part.layers:
			layers.append(layer.merged({"ablative": true, "resist": {}, "passThrough": {}, "structural": layer.type == "structure"}))
		result.append({"id": part.id, "name": part.id, "exposure": 1, "slots": [], "functions": part.functions.duplicate(),
			"onLayerBroken": {}, "onBroken": [], "conduct": [], "layers": layers})
	return result


func layer_defs(s: Dictionary, id: String, part: String) -> Array:
	for def: Dictionary in part_defs(s, id):
		if def.id == part:
			return def.layers
	return []


func _paths(s: Dictionary, id: String) -> Dictionary:
	if not is_active(s, id):
		return {}
	var unit: Dictionary = s.units[id]
	var found := {Ids.cell_key(unit.pos.x, unit.pos.y): []}
	var queue := [unit.pos]
	var index := 0
	while index < queue.size():
		var from: Dictionary = queue[index]
		index += 1
		var path: Array = found[Ids.cell_key(from.x, from.y)]
		if path.size() >= unit.pools.get("ap", {}).get("cur", 0):
			continue
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				if dx == 0 and dy == 0:
					continue
				var cell := {"x": from.x + dx, "y": from.y + dy}
				var key := Ids.cell_key(cell.x, cell.y)
				if found.has(key) or not in_bounds(s, cell) or blocked(s, cell) or unit_at(s, cell) != null:
					continue
				found[key] = path + [cell]
				queue.append(cell)
	return found


func reachable(s: Dictionary, id: String) -> Dictionary:
	var paths := _paths(s, id)
	var out: Dictionary = {}
	for key: String in Query.keys(paths):
		if not paths[key].is_empty():
			out[key] = paths[key].size()
	return out


func path_to(s: Dictionary, id: String, cell: Dictionary) -> Variant:
	return _paths(s, id).get(Ids.cell_key(cell.x, cell.y))


func abilities_of(s: Dictionary, id: String) -> Variant:
	if failure == "abilities_of":
		calls.append("abilities_of")
		return Result.failure("stub abilities failure")
	var out: Dictionary = {}
	for ability: String in s.stub.units.get(id, {}).get("abilities", []):
		out[ability] = true
	return Query.keys(out)


func ability_def(id: String) -> Dictionary:
	return abilities[id] if abilities.has(id) else Result.failure("未知替身能力：" + id)


func ability_range(s: Dictionary, id: String, ability: String) -> Dictionary:
	var limits: Dictionary = abilities[ability].target.range
	return {"min": eval_num(s, limits.min, id), "max": eval_num(s, limits.max, id)}


func check_ability(s: Dictionary, id: String, ability: String, target: Variant = null) -> Variant:
	if not is_active(s, id):
		return {"code": "bad-actor"}
	if ability not in abilities_of(s, id) or not abilities.has(ability):
		return {"code": "unknown-ability"}
	var def: Dictionary = abilities[ability]
	var actor: Dictionary = s.units[id]
	if actor.pools.ap.cur < Effect.ap_cost(def):
		return {"code": "cannot-pay"}
	var aim: Dictionary = {} if target == null else target
	var target_id: Variant = id if def.target.kind == "self" else aim.get("unit")
	var pos: Variant = Query.unit(s, target_id).get("pos") if target_id != null else aim.get("cell")
	if pos == null or not in_bounds(s, pos):
		return {"code": "bad-target"}
	var limits := ability_range(s, id, ability)
	var d := distance(actor.pos, pos)
	if d < limits.min or d > limits.max:
		return {"code": "out-of-range"}
	if def.target.los and not los(s, actor.pos, pos):
		return {"code": "no-los"}
	if def.target.kind in ["unit", "part", "self"] and (target_id == null or not is_active(s, target_id)):
		return {"code": "bad-target"}
	if def.target.kind in ["ball", "cell"] and not aim.has("cell"):
		return {"code": "bad-target"}
	if target_id != null and ((def.target.friendly == "no" and not hostile(s, id, target_id)) or (def.target.friendly == "only" and hostile(s, id, target_id))):
		return {"code": "bad-target"}
	if aim.has("part") and (target_id == null or not Query.unit(s, target_id).get("parts", {}).has(aim.part) or not def.get("partAim", {}).get("allowed", false)):
		return {"code": "bad-part"}
	return null


func hit_chance(s: Dictionary, actor: String, ability: String, target: String, _part: Variant = null) -> float:
	var accuracy: Variant = abilities[ability].get("accuracy")
	return clampf(75 - 5 * (distance(s.units[actor].pos, s.units[target].pos) - 1) + (float(accuracy) if accuracy is int or accuracy is float else 0.0), 5, 95)


func eval_num(_s: Dictionary, expr: Variant, _actor: String, _target: Variant = null) -> Variant:
	var result := Num.eval_num(expr, {"ref": func(_name: String) -> float: return 0.0})
	return result.value if Result.is_ok(result) else result


func preview_command(s: Dictionary, cmd: Dictionary) -> Dictionary:
	var state := s.duplicate(true)
	return {"result": exec(state, cmd), "state": state}


func exec(s: Dictionary, cmd: Dictionary) -> Dictionary:
	return Effect.execute(self, s, cmd)


func start_round(s: Dictionary) -> void:
	s["round"] += 1
	for id: String in Query.keys(s.units):
		if is_active(s, id):
			s.units[id].pools.ap["cur"] = s.units[id].pools.ap.max
