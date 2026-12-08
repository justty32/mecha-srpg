extends RefCounted
## 原 fuzz boundedLegalActions 的獨立候選路徑；完整枚舉只用於對照。
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")

static func bounded(session: Variant) -> Dictionary:
	var actor: Variant = session.current_actor()
	var state: Dictionary = session.state
	var ctx := {"db": session.content_db, "s": state}
	var actions := {"actor": actor, "reachable": {}, "abilities": [], "wait": false, "retreat": false, "eject": false, "end": false}
	if actor == null or session.outcome() != null: return actions
	var unit: Dictionary = state.units[actor]
	if unit.controlMode not in ["none", "disabled"]:
		var reachable: Variant = session.rules_query.reachable(state, actor)
		if Run.failed(reachable): return reachable
		actions["reachable"] = reachable
	var living: Array = state.units.keys()
	living.sort()
	var active: Array = []
	for id: String in living:
		var alive: Variant = Rules.is_active(ctx, id)
		if Run.failed(alive): return alive
		if alive: active.append(id)
	var abilities: Variant = Rules.abilities_of(ctx, actor)
	if Run.failed(abilities): return abilities
	for ability: String in abilities:
		var loaded: Dictionary = session.content_db.require_def("ability", ability)
		if not loaded.ok: return loaded
		var def: Dictionary = loaded.value
		if def.mode in ["reaction", "passive"]: continue
		var candidates: Array = []
		if def.target.kind == "self": candidates.append({"unit": actor})
		elif def.target.kind in ["unit", "part"]:
			for id: String in active:
				if def.target.kind == "unit": candidates.append({"unit": id})
				if def.get("partAim", {}).get("allowed", false):
					var parts: Array = state.units[id].parts.keys()
					parts.sort()
					for part: String in parts: candidates.append({"unit": id, "part": part})
		else:
			var person: Variant = null
			if def.get("actorRole") != null:
				var seats: Variant = Rules.seats_of(ctx, actor)
				if Run.failed(seats): return seats
				for seat: Dictionary in seats:
					if seat.role == def.actorRole: person = seat.person; break
			else:
				person = Rules.commander_of(ctx, actor)
				if Run.failed(person): return person
			var subject := {"unit": actor}
			if person != null: subject["person"] = person
			var distance: Dictionary = Rules.eval_num(ctx, def.target.range.max, subject)
			if not distance.ok: return distance
			var x0: int = maxi(0, ceili(unit.pos.x - distance.value))
			var x1: int = mini(state.map.width - 1, floori(unit.pos.x + distance.value))
			var y0: int = maxi(0, ceili(unit.pos.y - distance.value))
			var y1: int = mini(state.map.height - 1, floori(unit.pos.y + distance.value))
			for y: int in range(y0, y1 + 1):
				for x: int in range(x0, x1 + 1): candidates.append({"cell": {"x": x, "y": y}})
		var targets: Array = []
		for target: Dictionary in candidates:
			var checked: Variant = Rules.check_ability(ctx, actor, ability, target)
			if Run.failed(checked): return checked
			if checked == null: targets.append(target)
		actions.abilities.append({"ability": ability, "targets": targets})
	for kind: String in ["wait", "retreat", "eject", "end"]:
		var preview: Dictionary = session.preview({"kind": kind, "actor": actor})
		if Run.failed(preview): return preview
		if Run.failed(preview.result): return preview.result
		actions[kind] = preview.result.ok
	return actions

static func compare(bounded_actions: Dictionary, full: Dictionary, add: Callable) -> void:
	if bounded_actions.actor != full.actor: add.call("legal-enum", "actor differs from session enumeration")
	for cell: String in bounded_actions.reachable:
		if full.reachable.get(cell) != bounded_actions.reachable[cell]: add.call("legal-enum", "reachable differs from session enumeration " + cell)
	for kind: String in ["wait", "retreat", "eject", "end"]:
		if bounded_actions[kind] and not full[kind]: add.call("legal-enum", "action absent from session enumeration " + kind)
	for ability: Dictionary in bounded_actions.abilities:
		var targets: Array = []
		for other: Dictionary in full.abilities:
			if other.ability == ability.ability: targets = other.targets; break
		for target: Dictionary in ability.targets:
			if target not in targets:
				var encoded: Dictionary = preload("res://game/core/canonical_json.gd").canonical_json(target)
				add.call("legal-enum", "target absent from session enumeration " + ability.ability + " " + (encoded.value if encoded.ok else encoded.error))
