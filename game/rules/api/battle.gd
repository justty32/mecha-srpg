extends "res://game/rules/api/foundation.gd"

static func register_verb(verb: Variant, h: Variant) -> Variant:
	return _hooks().register_verb(verb, h)

static func run_actions(ctx: Variant, actions: Variant, hc: Variant) -> Variant:
	return _hooks().run_actions(ctx, actions, hc)

static func dispatch_hook(ctx: Variant, hook: Variant, target: Variant) -> Variant:
	return _hooks().dispatch_hook(ctx, hook, target)

static func on_signal(name: Variant, key: Variant, order: Variant, h: Variant) -> Variant:
	return _hooks().on_signal(name, key, order, h)

static func dispatch_signal(ctx: Variant, name: Variant, p: Variant) -> Variant:
	return _hooks().dispatch_signal(ctx, name, p)

static func register_command(kind: Variant, h: Variant) -> Variant:
	return _hooks().register_command(kind, h)

static func command_handler(kind: Variant) -> Variant:
	return _hooks().command_handler(kind)

static func initiative_of(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("turn").initiative_of(ctx, unit_id)

static func compute_order(ctx: Variant) -> Variant:
	_hooks()
	return _module("turn").compute_order(ctx)

static func apply_presence_auras(ctx: Variant, target: Variant = null) -> Variant:
	_hooks()
	return _module("turn").apply_presence_auras(ctx, target)

static func start_round(ctx: Variant) -> Variant:
	_hooks()
	return _module("turn").start_round(ctx)

static func begin_turn(ctx: Variant, unit_id: Variant, resumed: Variant) -> Variant:
	_hooks()
	return _module("turn").begin_turn(ctx, unit_id, resumed)

static func end_turn(ctx: Variant) -> Variant:
	_hooks()
	return _module("turn").end_turn(ctx)

static func advance(ctx: Variant) -> Variant:
	_hooks()
	return _module("turn").advance(ctx)

static func locomotion_of(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("movement").locomotion_of(ctx, unit_id)

static func step_cost(ctx: Variant, unit_id: Variant, from: Variant, to: Variant) -> Variant:
	_hooks()
	return _module("movement").step_cost(ctx, unit_id, from, to)

static func can_move(ctx: Variant, id: Variant) -> Variant:
	_hooks()
	return _module("movement").can_move(ctx, id)

static func move_along(ctx: Variant, unit_id: Variant, path: Variant) -> Variant:
	_hooks()
	return _module("movement").move_along(ctx, unit_id, path)

static func pick_part(ctx: Variant, target: Variant, aimed: Variant = null) -> Variant:
	_hooks()
	return _module("attack").pick_part(ctx, target, aimed)

static func modified_amount(ctx: Variant, actor: Variant, ability_id: Variant, packet: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("attack").modified_amount(ctx, actor, ability_id, packet, target)

static func kill_unit(ctx: Variant, id: Variant, killer: Variant) -> Variant:
	_hooks()
	return _module("attack").kill_unit(ctx, id, killer)

static func resolve_ability(ctx: Variant, actor: Variant, ability_id: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("attack").resolve_ability(ctx, actor, ability_id, target)

static func run_layers(layers: Variant, p: Variant) -> Variant:
	_hooks()
	return _module("layers").run_layers(layers, p)

static func apply_packet(ctx: Variant, unit_id: Variant, part_id: Variant, p: Variant, attacker: Variant) -> Variant:
	_hooks()
	return _module("layers").apply_packet(ctx, unit_id, part_id, p, attacker)

static func apply_packet_detailed(ctx: Variant, unit_id: Variant, part_id: Variant, p: Variant, attacker: Variant) -> Variant:
	_hooks()
	return _module("layers").apply_packet_detailed(ctx, unit_id, part_id, p, attacker)

static func is_dead(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("layers").is_dead(ctx, unit_id)

static func conduct_rules(ctx: Variant, unit_id: Variant, part_id: Variant) -> Variant:
	_hooks()
	return _module("conduct").conduct_rules(ctx, unit_id, part_id)

static func conduct(ctx: Variant, unit_id: Variant, part_id: Variant, when: Variant, layer_type: Variant, info: Variant) -> Variant:
	_hooks()
	return _module("conduct").conduct(ctx, unit_id, part_id, when, layer_type, info)

static func set_morale(ctx: Variant, person_id: Variant, stage: Variant) -> Variant:
	_hooks()
	return _module("morale").set_morale(ctx, person_id, stage)

static func morale_check(ctx: Variant, person_id: Variant, dc: Variant, reason: Variant) -> Variant:
	_hooks()
	return _module("morale").morale_check(ctx, person_id, dc, reason)

static func morale_event(ctx: Variant, event: Variant, person_ids: Variant) -> Variant:
	_hooks()
	return _module("morale").morale_event(ctx, event, person_ids)

static func injury_candidates(ctx: Variant, damage_type: Variant, layer_type: Variant, permanent: Variant) -> Variant:
	_hooks()
	return _module("injury").injury_candidates(ctx, damage_type, layer_type, permanent)

static func resolve_conduct_injury(ctx: Variant, person_id: Variant, info: Variant) -> Variant:
	_hooks()
	return _module("injury").resolve_conduct_injury(ctx, person_id, info)

static func kill_person(ctx: Variant, person_id: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("injury").kill_person(ctx, person_id, unit_id)

static func resonance_score(ctx: Variant, person_id: Variant, req: Variant) -> Variant:
	_hooks()
	return _module("will").resonance_score(ctx, person_id, req)

static func refresh_resonance(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("will").refresh_resonance(ctx, unit_id)

static func burden_of(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("will").burden_of(ctx, unit_id)

static func go_berserk(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("will").go_berserk(ctx, unit_id)

static func recover_berserk(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("will").recover_berserk(ctx, unit_id)

static func burden_tick(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("will").burden_tick(ctx, unit_id)

static func cockpit_of(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("control").cockpit_of(ctx, unit_id)

static func is_driven(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("control").is_driven(ctx, unit_id)

static func autonomy_nodes(ctx: Variant, person_id: Variant) -> Variant:
	_hooks()
	return _module("control").autonomy_nodes(ctx, person_id)

static func control_check(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("control").control_check(ctx, unit_id)

static func set_control(ctx: Variant, unit_id: Variant, mode: Variant, reason: Variant) -> Variant:
	_hooks()
	return _module("control").set_control(ctx, unit_id, mode, reason)

static func hand_over(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("control").hand_over(ctx, unit_id)

static func eject(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("flow").eject(ctx, unit_id)

static func retreat(ctx: Variant, unit_id: Variant) -> Variant:
	_hooks()
	return _module("flow").retreat(ctx, unit_id)

static func capture(ctx: Variant, actor: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("flow").capture(ctx, actor, target)

static func objective_done(ctx: Variant, o: Variant) -> Variant:
	_hooks()
	return _module("objectives").objective_done(ctx, o)

static func evaluate_objectives(ctx: Variant, at_round_end: Variant) -> Variant:
	_hooks()
	return _module("objectives").evaluate_objectives(ctx, at_round_end)

static func defer_battle_end(ctx: Variant, fn: Variant) -> Variant:
	_hooks()
	return _module("objectives").defer_battle_end(ctx, fn)
