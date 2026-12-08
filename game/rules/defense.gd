extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Ability = preload("res://game/rules/ability.gd")
const Effects = preload("res://game/rules/effects.gd")
const Resistance = preload("res://game/rules/resistance.gd")
const Result = preload("res://game/core/result.gd")

static func defense_part(ctx: Dictionary, actor: String, kind: String) -> Variant:
	var parts: Variant = State.part_defs(ctx, actor)
	if State.failed(parts):
		return parts
	var u: Dictionary = ctx.s.units[actor]
	for part: Dictionary in parts:
		var state: Dictionary = u.parts[part.id]
		if state.broken:
			continue
		if kind == "block":
			var layers: Variant = State.layer_defs(ctx, actor, part.id)
			if State.failed(layers):
				return layers
			for i: int in range(layers.size()):
				if layers[i].type == "shield" and not state.layers[i].broken and state.layers[i].hp > 0:
					return part.id
		elif kind == "parry":
			var found: Variant = _parrying_component(ctx, state)
			if State.failed(found):
				return found
			if found:
				return part.id
	return null

static func _parrying_component(ctx: Dictionary, state: Dictionary) -> Variant:
	var components := []
	var hp_count := 0
	for slot: String in State.sorted_keys(state.components):
		var id: Variant = state.components[slot]
		if id == null:
			continue
		var component := State.require_def(ctx, "component", id)
		if State.failed(component):
			return component
		components.append({"def": component, "hpIndex": hp_count if component.has("hp") else -1})
		if component.has("hp"):
			hp_count += 1
	for item: Dictionary in components:
		var melee: bool = "melee" in item.def.tags
		if not melee:
			for id: String in item.def.abilities:
				var ability := State.require_def(ctx, "ability", id)
				if State.failed(ability):
					return ability
				if "melee" in ability.tags:
					melee = true
					break
		if not melee:
			continue
		var index: int = state.layers.size() - hp_count + item.hpIndex
		if item.hpIndex < 0 or index < 0 or index >= state.layers.size() or not state.layers[index].broken:
			return true
	return false

static func check_defense(ctx: Dictionary, actor: String, ability: String) -> Variant:
	var a := State.require_def(ctx, "ability", ability)
	if State.failed(a):
		return a
	if not a.has("defense"):
		return null
	var part: Variant = defense_part(ctx, actor, a.defense.kind)
	if State.failed(part):
		return part
	return {"code": "require-failed", "detail": "no-%s-part" % a.defense.kind} if part == null else null

static func prepare_defense(ctx: Dictionary, actor: String, ability: String) -> Variant:
	var a := State.require_def(ctx, "ability", ability)
	if State.failed(a):
		return a
	if not a.has("defense"):
		return null
	var def: Dictionary = a.defense
	var part: Variant = defense_part(ctx, actor, def.kind)
	if State.failed(part) or part == null:
		return part
	ctx.s.units[actor]["defense"] = {"ability": ability, "kind": def.kind, "part": part, "charges": def.charges}
	var event := State.emit(ctx, "DefensePrepared", {"unit": actor, "ability": ability, "kind": def.kind, "part": part, "charges": def.charges})
	return event if State.failed(event) else null

static func _radius(ctx: Dictionary, id: String) -> Variant:
	var frame := State.frame_view(ctx, id)
	if State.failed(frame):
		return frame
	var body := State.require_def(ctx, "bodyplan", frame.bodyPlan)
	return body if State.failed(body) else body.get("targetRadius", 1)

static func _impact(ctx: Dictionary, actor: String, ability: Dictionary, target: String) -> Variant:
	var pid: Variant = Ability.actor_person(ctx, actor, ability.id)
	if State.failed(pid):
		return pid
	var subject := Ability._subject(actor, pid)
	var attack: Variant = ModuleCache.resolve_module("attack")
	var amount := 0.0
	for p: Dictionary in ability.packets:
		var packet := State.eval_num(ctx, p.amount, subject, {"unit": target})
		if not Result.is_ok(packet):
			return packet
		var factor: Variant = attack.damage_factor(ctx, actor, ability.id, target)
		if State.failed(factor):
			return factor
		amount += maxf(0.0, packet.value) * float(factor)
	var pattern: Dictionary = ability.get("partPattern", {})
	return amount * float(pattern.fractions[0]) if pattern.get("kind") == "spread" else amount

static func inspect_defense(ctx: Dictionary, actor: String, ability_id: String, target: String, actual_impact: Variant = null) -> Variant:
	var u := State.unit(ctx, target)
	if State.failed(u):
		return u
	var prepared: Variant = u.get("defense")
	if prepared == null or prepared.charges <= 0 or u.parts.get(prepared.part, {}).get("broken", false):
		return null
	var active: Variant = State.is_active(ctx, target)
	if State.failed(active):
		return active
	if not active:
		return null
	var defense: Variant = ctx.db.get_def("ability", prepared.ability)
	if defense == null or not defense.has("defense"):
		return null
	var def: Dictionary = defense.defense
	var part: Variant = defense_part(ctx, target, prepared.kind)
	if State.failed(part):
		return part
	if part != prepared.part:
		return null
	var ability := State.require_def(ctx, "ability", ability_id)
	if State.failed(ability):
		return ability
	if ability.packets.is_empty():
		return null
	var impact: Variant = _impact(ctx, actor, ability, target) if actual_impact == null else actual_impact
	if State.failed(impact):
		return impact
	var own_radius: Variant = _radius(ctx, actor)
	if State.failed(own_radius):
		return own_radius
	var target_radius: Variant = _radius(ctx, target)
	if State.failed(target_radius):
		return target_radius
	var ratio := float(own_radius) / maxf(2.220446049250313e-16, target_radius)
	var can_parry := true
	if prepared.kind == "parry":
		var kind: Variant = Resistance.attack_kind(ctx, actor, ability_id)
		if State.failed(kind):
			return kind
		var attacker := State.unit(ctx, actor)
		if State.failed(attacker):
			return attacker
		can_parry = kind == "melee" and State.distance(attacker.pos, u.pos) <= 1 and ability.packets.all(func(p: Dictionary) -> bool:
			return p.type in ["kinetic", "pierce"])
	var overloaded: bool = impact > def.maxImpact or ratio > def.maxSizeRatio
	return {"kind": prepared.kind, "part": prepared.part, "charges": prepared.charges, "applies": can_parry and not overloaded,
		"overloaded": overloaded, "damageFactor": def.get("damageFactor", 0.5) if prepared.kind == "parry" else 1}

static func intercept_defense(ctx: Dictionary, actor: String, ability: String, target: String, actual_impact: Variant = null) -> Variant:
	var info: Variant = inspect_defense(ctx, actor, ability, target, actual_impact)
	if State.failed(info) or info == null:
		return info
	var u: Dictionary = ctx.s.units[target]
	var prepared: Dictionary = u.defense
	if info.overloaded:
		u.erase("defense")
		var def := State.require_def(ctx, "ability", prepared.ability)
		if State.failed(def):
			return def
		for effect: Variant in def.defense.get("onOverload", []):
			var applied: Variant = Effects.apply_effect(ctx, effect, {"unit": target}, actor)
			if State.failed(applied):
				return applied
		var event := State.emit(ctx, "DefenseOverloaded", {"unit": target, "actor": actor, "kind": info.kind, "part": info.part})
		if State.failed(event):
			return event
	elif info.applies:
		prepared["charges"] = float(prepared.charges) - 1.0
		if prepared.charges <= 0:
			u.erase("defense")
		var type := "AttackBlocked" if info.kind == "block" else "AttackParried"
		var event := State.emit(ctx, type, {"unit": target, "actor": actor, "part": info.part, "charges": maxf(0.0, prepared.charges)})
		if State.failed(event):
			return event
	return info
