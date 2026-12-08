extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Pools = preload("res://game/rules/pools.gd")
const Result = preload("res://game/core/result.gd")

static func actor_person(ctx: Dictionary, id: String, aid: String) -> Variant:
	var a := State.require_def(ctx, "ability", aid)
	if State.failed(a):
		return a
	if not a.has("actorRole"):
		return State.commander_of(ctx, id)
	var seats: Variant = State.seats_of(ctx, id)
	if State.failed(seats):
		return seats
	for seat: Dictionary in seats:
		if seat.role == a.actorRole:
			return seat.person
	return null

static func abilities_of(ctx: Dictionary, unit_id: String) -> Variant:
	var u := State.unit(ctx, unit_id)
	if State.failed(u):
		return u
	var control: Variant = ModuleCache.resolve_module("control")
	var driven: Variant = control.is_driven(ctx, unit_id)
	if State.failed(driven):
		return driven
	var cockpit: Dictionary = ctx.db.rules.get("cockpit", {})
	var basics := []
	for id: String in cockpit.get("basicAbilities", []):
		var found: Variant = ctx.db.get_def("ability", id)
		basics.append(found.id if found != null else id)
	var frame := State.frame_view(ctx, unit_id)
	if State.failed(frame):
		return frame
	var ids := []
	for id: String in frame.innateAbilities:
		if driven:
			ids.append(id)
		else:
			var ability := State.require_def(ctx, "ability", id)
			if State.failed(ability):
				return ability
			if ability.id in basics:
				ids.append(id)
	if driven:
		var seats: Variant = State.seats_of(ctx, unit_id)
		if State.failed(seats):
			return seats
		for seat: Dictionary in seats:
			var p := State.person(ctx, seat.person)
			if State.failed(p):
				return p
			var def := State.require_def(ctx, "person", p.def)
			if State.failed(def):
				return def
			if (not p.pools.has("hp") or p.pools.hp.cur > 0) and def.kind in ["human", "soul"]:
				ids.append_array(def.get("abilities", []))
				ids.append_array(p.get("abilities", []))
	for part_id: String in State.sorted_keys(u.parts):
		var part: Dictionary = u.parts[part_id]
		if part.broken:
			continue
		var components := []
		var hp_slots := 0
		for slot: String in State.sorted_keys(part.components):
			if part.components[slot] == null:
				continue
			var def := State.require_def(ctx, "component", part.components[slot])
			if State.failed(def):
				return def
			components.append({"def": def, "hpIndex": hp_slots if def.has("hp") else -1})
			if def.has("hp"):
				hp_slots += 1
		for item: Dictionary in components:
			var index: int = part.layers.size() - hp_slots + item.hpIndex
			if item.hpIndex >= 0 and index >= 0 and index < part.layers.size() and part.layers[index].broken:
				continue
			for id: String in item.def.abilities:
				if not driven:
					var ability := State.require_def(ctx, "ability", id)
					if State.failed(ability):
						return ability
					if ability.tags.any(func(tag: String) -> bool: return tag in cockpit.get("drivenOnlyTags", [])):
						continue
				ids.append(id)
	var body := State.require_def(ctx, "bodyplan", frame.bodyPlan)
	if State.failed(body):
		return body
	var requirements: Dictionary = body.get("abilityParts", {})
	var available := []
	for id: String in ids:
		var ability := State.require_def(ctx, "ability", id)
		if State.failed(ability):
			return ability
		if not driven and ability.has("actorRole"):
			continue
		var short_id: String = ability.id.substr(ability.id.find(":") + 1)
		var need: Variant = requirements.get(ability.id, requirements.get(short_id))
		if need != null:
			var intact := 0
			for part_id: String in need.parts:
				if u.parts.has(part_id) and not u.parts[part_id].broken:
					intact += 1
			if intact < need.min:
				continue
		available.append(ability.id)
	return State.unique_sorted(available)

static func _subject(unit_id: String, pid: Variant) -> Dictionary:
	var subject := {"unit": unit_id}
	if pid != null:
		subject["person"] = pid
	return subject

static func evaluate_costs(ctx: Dictionary, expressions: Array, subject: Dictionary) -> Variant:
	var costs := []
	for c: Dictionary in expressions:
		var amount := State.eval_num(ctx, c.amount, subject)
		if not Result.is_ok(amount):
			return amount
		var entry := c.duplicate()
		entry["amount"] = amount.value
		costs.append(entry)
	return costs

static func resolve_costs(ctx: Dictionary, unit_id: String, ability_id: String) -> Variant:
	var a := State.require_def(ctx, "ability", ability_id)
	if State.failed(a):
		return a
	var pid: Variant = actor_person(ctx, unit_id, ability_id)
	if State.failed(pid):
		return pid
	return evaluate_costs(ctx, a.costs, _subject(unit_id, pid))

static func los(ctx: Dictionary, from: Dictionary, to: Dictionary) -> Variant:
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
		var terrain := State.terrain_at(ctx, {"x": x, "y": y})
		if State.failed(terrain):
			return terrain
		if terrain.blocksLos:
			return false
	return true

static func _maneuver(ctx: Dictionary, a: Dictionary) -> Variant:
	if "maneuver" in a.tags:
		return true
	for group: Dictionary in a.effects:
		for ref: Variant in group.apply:
			var effect := State.require_def(ctx, "effect", ref if ref is String else ref.effect)
			if State.failed(effect):
				return effect
			if effect.contribs.any(func(c: Dictionary) -> bool: return c.path == "self.attrs.maneuver"):
				return true
	return false

static func check_ability(ctx: Dictionary, unit_id: String, ability_id: String, target: Variant = null) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if runtime.outcome != null:
		return {"code": "battle-over"}
	if not ctx.s.units.has(unit_id):
		return {"code": "bad-actor"}
	if runtime.unitStatus.get(unit_id) != "active":
		return {"code": "not-active"}
	var a: Variant = ctx.db.get_def("ability", ability_id)
	if a == null:
		return {"code": "unknown-ability"}
	var abilities: Variant = abilities_of(ctx, unit_id)
	if State.failed(abilities):
		return abilities
	if a.id not in abilities:
		return {"code": "unknown-ability"}
	var pid: Variant = actor_person(ctx, unit_id, a.id)
	if State.failed(pid):
		return pid
	var u: Dictionary = ctx.s.units[unit_id]
	if u.controlMode in ["none", "disabled"] or (a.has("actorRole") and pid == null):
		return {"code": "no-commander"}
	var defense: Variant = ModuleCache.resolve_module("defense")
	var checked: Variant = defense.check_defense(ctx, unit_id, a.id)
	if checked != null:
		return checked
	var maneuver: Variant = _maneuver(ctx, a)
	if State.failed(maneuver):
		return maneuver
	if maneuver:
		var aim: Variant = ModuleCache.resolve_module("aim")
		var can: Variant = aim.can_maneuver(ctx, unit_id)
		if State.failed(can):
			return can
		if not can:
			return {"code": "require-failed", "detail": "no-sidestep-space"}
	if a.mode == "passive":
		return {"code": "require-failed"}
	var selected_target: Dictionary = target if target != null else {}
	var target_unit: Variant = selected_target.get("unit")
	if target_unit != null and (not ctx.s.units.has(target_unit) or runtime.unitStatus.get(target_unit) != "active"):
		return {"code": "bad-target"}
	var selected: Variant = unit_id if a.target.kind == "self" else target_unit
	var subject := _subject(unit_id, pid)
	var target_subject: Variant = {"unit": selected} if selected != null else null
	for condition: Dictionary in a.require:
		var met := State.eval_cond(ctx, condition, subject, target_subject)
		if not Result.is_ok(met):
			return met
		if not met.value:
			return {"code": "require-failed"}
	if u.cooldowns.get(a.id, 0) > 0:
		return {"code": "cooldown"}
	if a.has("usesPerBattle") and runtime.reactUsed.get("uses:%s:%s" % [unit_id, a.id], 0) >= a.usesPerBattle:
		return {"code": "uses-exhausted"}
	if target != null or a.target.kind == "self":
		checked = _check_target(ctx, u, a, selected_target, selected, subject, target_subject)
		if checked != null:
			return checked
	var costs: Variant = resolve_costs(ctx, unit_id, a.id)
	if State.failed(costs):
		return costs
	var payable: Variant = Pools.can_pay(ctx, unit_id, pid, costs)
	if State.failed(payable):
		return payable
	if not payable:
		return {"code": "cannot-pay"}
	for c: Dictionary in a.produces:
		var pools: Variant = u.pools if c.owner == "mech" else null
		if c.owner != "mech" and pid != null:
			var p := State.person(ctx, pid)
			if State.failed(p):
				return p
			pools = p.pools
		if pools != null and not pools.has(c.pool):
			return {"code": "cannot-pay", "detail": "produces:" + c.pool}
	return null

static func _check_target(ctx: Dictionary, u: Dictionary, a: Dictionary, target: Dictionary, selected: Variant, self_subject: Dictionary, target_subject: Variant) -> Variant:
	var script: Variant = ModuleCache.resolve_module("targeting")
	return script.check_target(ctx, u, a, target, selected, self_subject, target_subject)
