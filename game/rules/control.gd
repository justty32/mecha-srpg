extends RefCounted

const State = preload("res://game/rules/state.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Rng = preload("res://game/core/rng.gd")

static func cockpit_of(ctx: Dictionary, unit_id: String) -> Variant:
	var seats: Variant = State.seats_of(ctx, unit_id)
	if State.failed(seats):
		return seats
	var kinds := []
	for seat: Dictionary in seats:
		var p := State.person(ctx, seat.person)
		if State.failed(p):
			return p
		if p.pools.has("hp") and p.pools.hp.cur <= 0:
			continue
		var def := State.require_def(ctx, "person", p.def)
		if State.failed(def):
			return def
		kinds.append(def.kind)
	for kind: String in ["human", "soul"]:
		if kind in kinds:
			return kind
	return ctx.s.units[unit_id].get("crew", "empty")

static func is_driven(ctx: Dictionary, unit_id: String) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if runtime.monsters.has(unit_id):
		return true
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	if u.get("core") == false:
		return false
	var cockpit: Variant = cockpit_of(ctx, unit_id)
	return cockpit if State.failed(cockpit) else cockpit in ["human", "soul"]

static func autonomy_nodes(ctx: Dictionary, person_id: String) -> Variant:
	var p := State.person(ctx, person_id)
	if State.failed(p):
		return p
	var def := State.require_def(ctx, "person", p.def)
	if State.failed(def):
		return def
	if not p.will.has("soulTree") or not def.growth.has("tree"):
		return 0
	var tree := State.require_def(ctx, "soultree", def.growth.tree)
	if State.failed(tree):
		return tree
	var count := 0
	for node: Dictionary in tree.nodes:
		if node.id in p.will.soulTree.nodes and node.get("research", {}).has("autonomy"):
			count += 1
	return count

static func _crew_seats(ctx: Dictionary, id: String) -> Dictionary:
	var seats: Variant = State.seats_of(ctx, id)
	if State.failed(seats):
		return seats
	var roles := {}
	for seat: Dictionary in seats:
		if not roles.has(seat.role):
			roles[seat.role] = seat.person
	return roles

static func control_check(ctx: Dictionary, unit_id: String) -> Variant:
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	var roles := _crew_seats(ctx, unit_id)
	if State.failed(roles):
		return roles
	var pilot: Variant = roles.get("pilot")
	var soul: Variant = roles.get("soul")
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var winner: Variant = pilot if pilot != null else soul
	match u.controlMode:
		"none", "disabled", "instinct", "scripted":
			winner = null
		"contested":
			if pilot != null and soul != null:
				winner = _contest(ctx, unit_id, pilot, soul)
				if State.failed(winner):
					return winner
		"soul":
			winner = soul
		"berserk":
			var commander: Variant = runtime.commander.get(unit_id)
			if commander != null:
				winner = commander
	runtime.commander[unit_id] = winner
	return winner

static func _contest(ctx: Dictionary, unit_id: String, pilot: String, soul: String) -> Variant:
	var a := float(Rng.d100(ctx.s.rng))
	var pilot_control: Variant = Contribs.role_attr(ctx, {"person": pilot, "unit": unit_id}, "control")
	if State.failed(pilot_control):
		return pilot_control
	a += float(pilot_control)
	var b := float(Rng.d100(ctx.s.rng))
	var soul_control: Variant = Contribs.role_attr(ctx, {"person": soul, "unit": unit_id}, "control")
	if State.failed(soul_control):
		return soul_control
	var autonomy: Variant = autonomy_nodes(ctx, soul)
	if State.failed(autonomy):
		return autonomy
	var factor: Variant = State.constant(ctx, "controlAutonomyK")
	if State.failed(factor):
		return factor
	b += float(soul_control)
	b += float(autonomy) * float(factor)
	if a == b:
		return pilot if State.key_precedes(pilot, soul) else soul
	return pilot if a > b else soul

static func set_control(ctx: Dictionary, unit_id: String, mode: String, _reason: String) -> Variant:
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	var before: String = u.controlMode
	if before == mode:
		return null
	u["controlMode"] = mode
	var commander: Variant = ctx.s.rt.commander.get(unit_id) if mode == "contested" else control_check(ctx, unit_id)
	if State.failed(commander):
		return commander
	var event := State.emit(ctx, "ControlChanged", {"unit": unit_id, "from": before, "to": mode, "commander": commander})
	return event if State.failed(event) else null

static func hand_over(ctx: Dictionary, unit_id: String) -> Variant:
	var roles := _crew_seats(ctx, unit_id)
	if State.failed(roles):
		return roles
	var mode := "none"
	if roles.has("pilot"):
		mode = "pilot"
	else:
		var nodes: Variant = autonomy_nodes(ctx, roles.soul) if roles.has("soul") else 0
		if State.failed(nodes):
			return nodes
		if nodes >= 1:
			mode = "soul"
		elif ctx.s.rt.monsters.has(unit_id):
			mode = "instinct"
		elif ctx.s.units[unit_id].has("crew"):
			mode = "scripted"
		elif roles.has("soul"):
			mode = "disabled"
	var changed: Variant = set_control(ctx, unit_id, mode, "hand-over")
	if State.failed(changed):
		return changed
	var checked: Variant = control_check(ctx, unit_id)
	return checked if State.failed(checked) else null

static func register(hooks: Dictionary) -> void:
	hooks.register_verb.call("setControl", _hook)
	hooks.on_signal.call("turnStartPre", "people.control.check", 0, _pre_turn)
	hooks.on_signal.call("personDied", "people.control.hand-over", 0, _person_died)

static func _hook(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var id: Variant = Hooks.subject_unit(ctx, hc.self)
	if State.failed(id):
		return id
	return set_control(ctx, id, action.mode, "hook") if id != null else null

static func _pre_turn(ctx: Dictionary, p: Dictionary) -> Variant:
	return control_check(ctx, p.unit) if p.get("unit") is String else null

static func _person_died(ctx: Dictionary, p: Dictionary) -> Variant:
	return hand_over(ctx, p.unit) if p.get("unit") is String else null

