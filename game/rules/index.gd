extends "res://game/rules/api/battle.gd"
## Public rules facade. Battle data retains its TypeScript field names.

static func part_defs(ctx: Variant, unit_id: Variant) -> Variant:
	return _module("state").part_defs(ctx, unit_id)

static func unit_at(ctx: Variant, cell: Variant) -> Variant:
	return _module("state").unit_at(ctx, cell)

static func start_battle(ctx: Variant) -> Variant:
	_hooks()
	return _module("turn").start_battle(ctx)

static func current_actor(s: Variant) -> Variant:
	_hooks()
	return _module("turn").current_actor(s)

static func movement_budget(ctx: Variant, id: Variant) -> Variant:
	_hooks()
	return _module("movement").movement_budget(ctx, id)

static func reachable(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("movement").reachable(ctx, unit_id)

static func abilities_of(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("command").abilities_of(ctx, unit_id)

static func resolve_costs(ctx: Variant, unit_id: Variant, ability_id: Variant) -> Variant:
	_hooks()
	return _module("command").resolve_costs(ctx, unit_id, ability_id)

static func check_ability(ctx: Variant, unit_id: Variant, ability_id: Variant, target: Variant = null) -> Variant:
	_hooks()
	return _module("command").check_ability(ctx, unit_id, ability_id, target)

static func try_command(ctx: Variant, cmd: Variant) -> Variant:
	_hooks()
	return _module("command").try_command(ctx, cmd)

static func preview_command(ctx: Variant, cmd: Variant) -> Variant:
	_hooks()
	return _module("command").preview_command(ctx, cmd)

static func hit_chance(ctx: Variant, actor: Variant, ability_id: Variant, target: Variant, part: Variant = null) -> Variant:
	_hooks()
	return _module("attack").hit_chance(ctx, actor, ability_id, target, part)

static func damage_factor(ctx: Variant, actor: Variant, ability_id: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("attack").damage_factor(ctx, actor, ability_id, target)

static func create_battle(db: Variant, setup: Variant, seed: Variant) -> Variant:
	_hooks()
	return _module("flow").create_battle(db, setup, seed)

static func can_capture(ctx: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("flow").can_capture(ctx, target)

static func battle_result(ctx: Variant) -> Variant:
	_hooks()
	return _module("flow").battle_result(ctx)

static func exits_for(s: Variant, slot: Variant) -> Variant:
	return _module("exits").exits_for(s, slot)

static func retreat_cells_for(s: Variant, slot: Variant) -> Variant:
	return _module("exits").retreat_cells_for(s, slot)


static func aim_info(ctx: Variant, actor: Variant, ability_id: Variant, target: Variant, part: Variant = null) -> Variant:
	return _module("aim").aim_info(ctx, actor, ability_id, target, part)

static func part_hit_info(ctx: Variant, target: Variant, primary: Variant = null, pattern: Variant = null, defense: Variant = null) -> Variant:
	return _module("part-hits").part_hit_info(ctx, target, primary, pattern, defense)

static func inspect_defense(ctx: Variant, actor: Variant, ability_id: Variant, target: Variant, actual_impact: Variant = null) -> Variant:
	return _module("defense").inspect_defense(ctx, actor, ability_id, target, actual_impact)

static func eval_num(ctx: Dictionary, expr: Variant, subject: Dictionary, target: Variant = null) -> Dictionary:
	return _module("state").eval_num(ctx, expr, subject, target)

