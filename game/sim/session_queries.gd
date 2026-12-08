extends RefCounted

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Rules = preload("res://game/rules/index.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Run = preload("res://game/sim/run.gd")


static func part_target_info(ctx: Dictionary, actor: String, ability: String, target: String, part: Variant) -> Dictionary:
	var called := part != null and not Undefined.is_undefined(part)
	var geometry: Variant = Rules.aim_info(ctx, actor, ability, target, part)
	if Run.failed(geometry):
		return geometry
	var definition: Dictionary = {}
	if called:
		var parts: Variant = Rules.part_defs(ctx, target)
		if Run.failed(parts):
			return parts
		for item in parts:
			if item.id == part:
				definition = item
				break
	var before: Variant = Rules.abilities_of(ctx, target)
	if Run.failed(before):
		return before
	var cloned := Clone.clone_battle_state(ctx.s)
	var after: Dictionary = {"db": ctx.db, "s": cloned}
	if called and cloned.units.get(target, {}).get("parts", {}).has(part):
		cloned.units[target].parts[part]["broken"] = true
	var remaining: Variant = Rules.abilities_of(after, target)
	if Run.failed(remaining):
		return remaining
	var ability_def: Dictionary = ctx.db.require_def("ability", ability)
	if not Result.is_ok(ability_def):
		return ability_def
	var defense: Variant = Rules.inspect_defense(ctx, actor, ability, target)
	if Run.failed(defense):
		return defense
	var hit: Variant = Rules.part_hit_info(ctx, target, part, ability_def.value.get("partPattern"), defense)
	if Run.failed(hit):
		return hit
	var fatal: Variant = Rules.is_dead(after, target) if called else false
	if Run.failed(fatal):
		return fatal
	var layers: Array = []
	var effects: Array = []
	if not definition.is_empty():
		var layer_defs: Variant = Rules.layer_defs(ctx, target, part)
		if Run.failed(layer_defs):
			return layer_defs
		for index in range(layer_defs.size()):
			var layer: Dictionary = layer_defs[index]
			layers.append({"type": layer.type, "hp": ctx.s.units[target].parts[part].layers[index].hp, "max": layer.hp})
		for ref in definition.get("onBroken", []):
			var effect_id: String = ref if ref is String else ref.effect
			var effect: Dictionary = ctx.db.require_def("effect", effect_id)
			if not Result.is_ok(effect):
				return effect
			var subject: Dictionary = {"unit": target}
			if part:
				subject["part"] = part
			var applies: Variant = Rules.injury_effect_applies(ctx, effect.value, subject)
			if Run.failed(applies):
				return applies
			if applies:
				effects.append(effect_id)
	var mobility: Variant = Rules.locomotion_of(after, target)
	if Run.failed(mobility):
		return mobility
	var info: Dictionary = geometry.duplicate()
	info.merge(hit, true)
	info.merge({"fatalOnBreak": fatal, "defense": defense, "layers": layers,
		"functions": definition.get("functions", []).duplicate(), "disabledAbilities": before.filter(func(id: String) -> bool: return id not in remaining),
		"effectsOnBreak": effects, "mobilityAfter": mobility}, true)
	return info


static func legal_actions(ctx: Dictionary, query: Variant, unit: Variant, current: Variant, blocked: bool) -> Dictionary:
	var actions: Dictionary = {"actor": unit, "reachable": {}, "abilities": [],
		"wait": false, "retreat": false, "eject": false, "end": false}
	if unit == null or unit != current or blocked:
		return actions
	if ctx.s.units[unit].controlMode not in ["none", "disabled"]:
		var reachable: Variant = query.reachable(ctx.s, unit)
		if Run.failed(reachable):
			return reachable
		actions["reachable"] = reachable
	var abilities: Variant = Rules.abilities_of(ctx, unit)
	if Run.failed(abilities):
		return abilities
	for ability in abilities:
		var loaded: Dictionary = ctx.db.require_def("ability", ability)
		if not Result.is_ok(loaded):
			return loaded
		var def: Dictionary = loaded.value
		if def.mode in ["reaction", "passive"]:
			continue
		var legal: Array = []
		for target in _targets(ctx.s, unit, def):
			var checked: Variant = Rules.check_ability(ctx, unit, ability, target)
			if Run.failed(checked):
				return checked
			if checked == null:
				legal.append(target)
		actions.abilities.append({"ability": ability, "targets": legal})
	for kind in ["wait", "retreat", "eject", "end"]:
		var preview: Dictionary = Rules.preview_command(ctx, {"kind": kind, "actor": unit})
		if Run.failed(preview):
			return preview
		if Run.failed(preview.result):
			return preview.result
		actions[kind] = preview.result.ok
	return actions


static func _targets(state: Dictionary, unit: String, def: Dictionary) -> Array:
	var kind: String = def.target.kind
	if kind == "self":
		return [{"unit": unit}]
	var targets: Array = []
	if kind in ["unit", "part"]:
		var units: Array = state.units.keys()
		units.sort()
		for target in units:
			if kind == "unit":
				targets.append({"unit": target})
			if def.get("partAim", {}).get("allowed", false):
				var parts: Array = state.units[target].parts.keys()
				parts.sort()
				for part in parts:
					targets.append({"unit": target, "part": part})
		if def.packets.is_empty():
			return targets
	for y in range(state.map.height):
		for x in range(state.map.width):
			targets.append({"cell": {"x": x, "y": y}})
	return targets
