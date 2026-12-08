extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

static func _module(name: String) -> Variant:
	return ModuleCache.resolve_module(name)

static func _hooks() -> Variant:
	var hooks: Variant = _module("hooks")
	hooks.ensure_registered()
	return hooks

static func new_runtime() -> Variant:
	return _module("state").new_runtime()

static func rt(s: Variant) -> Variant:
	return _module("state").rt(s)

static func emit(ctx: Variant, type: Variant, payload: Variant = {}) -> Variant:
	return _module("state").emit(ctx, type, payload)

static func constant(ctx: Variant, key: Variant) -> Variant:
	return _module("state").constant(ctx, key)

static func unit(ctx: Variant, id: Variant) -> Variant:
	return _module("state").unit(ctx, id)

static func person(ctx: Variant, id: Variant) -> Variant:
	return _module("state").person(ctx, id)

static func unit_tags(ctx: Variant, unit_id: Variant) -> Variant:
	return _module("state").unit_tags(ctx, unit_id)

static func person_tags(ctx: Variant, person_id: Variant) -> Variant:
	return _module("state").person_tags(ctx, person_id)

static func frame_view(ctx: Variant, unit_id: Variant) -> Variant:
	return _module("state").frame_view(ctx, unit_id)

static func layer_defs(ctx: Variant, unit_id: Variant, part_id: Variant) -> Variant:
	return _module("state").layer_defs(ctx, unit_id, part_id)

static func seats_of(ctx: Variant, unit_id: Variant) -> Variant:
	return _module("state").seats_of(ctx, unit_id)

static func is_active(ctx: Variant, unit_id: Variant) -> Variant:
	return _module("state").is_active(ctx, unit_id)

static func terrain_at(ctx: Variant, cell: Variant) -> Variant:
	return _module("state").terrain_at(ctx, cell)

static func in_bounds(s: Variant, cell: Variant) -> Variant:
	return _module("state").in_bounds(s, cell)

static func distance(a: Variant, b: Variant) -> Variant:
	return _module("state").distance(a, b)

static func hostile(ctx: Variant, a: Variant, b: Variant) -> Variant:
	return _module("state").hostile(ctx, a, b)

static func hostile_slots(ctx: Variant, a: Variant, b: Variant) -> Variant:
	return _module("state").hostile_slots(ctx, a, b)

static func commander_of(ctx: Variant, unit_id: Variant) -> Variant:
	return _module("state").commander_of(ctx, unit_id)

static func eval_ctx_for(ctx: Variant, self_value: Variant, target: Variant = null) -> Variant:
	return _module("state").eval_ctx_for(ctx, self_value, target)

static func make_person(ctx: Variant, id: Variant, def: Variant) -> Variant:
	return _module("state").make_person(ctx, id, def)

static func make_unit(ctx: Variant, init: Variant) -> Variant:
	return _module("state").make_unit(ctx, init)

static func stat_value(base: Variant, contribs: Variant, key: Variant) -> Variant:
	_hooks()
	return _module("contribs").stat_value(base, contribs, key)

static func add_contrib(ctx: Variant, owner: Variant, c: Variant) -> Variant:
	_hooks()
	return _module("contribs").add_contrib(ctx, owner, c)

static func remove_contrib(ctx: Variant, owner: Variant, id: Variant) -> Variant:
	_hooks()
	return _module("contribs").remove_contrib(ctx, owner, id)

static func remove_contribs_by_source(ctx: Variant, owner: Variant, source: Variant) -> Variant:
	_hooks()
	return _module("contribs").remove_contribs_by_source(ctx, owner, source)

static func person_attr(ctx: Variant, person_id: Variant, attr: Variant) -> Variant:
	_hooks()
	return _module("contribs").person_attr(ctx, person_id, attr)

static func unit_attr(ctx: Variant, unit_id: Variant, attr: Variant) -> Variant:
	_hooks()
	return _module("contribs").unit_attr(ctx, unit_id, attr)

static func role_attr(ctx: Variant, s: Variant, role: Variant) -> Variant:
	_hooks()
	return _module("contribs").role_attr(ctx, s, role)

static func pool_decls(ctx: Variant, owner: Variant) -> Variant:
	_hooks()
	return _module("pools").pool_decls(ctx, owner)

static func recompute_pool(ctx: Variant, owner: Variant, pool: Variant) -> Variant:
	_hooks()
	return _module("pools").recompute_pool(ctx, owner, pool)

static func change_pool(ctx: Variant, owner: Variant, pool: Variant, delta: Variant, reason: Variant) -> Variant:
	_hooks()
	return _module("pools").change_pool(ctx, owner, pool, delta, reason)

static func update_band(ctx: Variant, owner: Variant, pool: Variant) -> Variant:
	_hooks()
	return _module("pools").update_band(ctx, owner, pool)

static func can_pay(ctx: Variant, unit_id: Variant, person_id: Variant, costs: Variant) -> Variant:
	_hooks()
	return _module("pools").can_pay(ctx, unit_id, person_id, costs)

static func pay(ctx: Variant, unit_id: Variant, person_id: Variant, costs: Variant, reason: Variant) -> Variant:
	_hooks()
	return _module("pools").pay(ctx, unit_id, person_id, costs, reason)

static func regen_tick(ctx: Variant, owner: Variant) -> Variant:
	_hooks()
	return _module("pools").regen_tick(ctx, owner)

static func injury_effect_applies(ctx: Variant, def: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("effects").injury_effect_applies(ctx, def, target)

static func apply_effect(ctx: Variant, ref: Variant, target: Variant, source: Variant) -> Variant:
	_hooks()
	return _module("effects").apply_effect(ctx, ref, target, source)

static func remove_effect(ctx: Variant, uid: Variant, reason: Variant) -> Variant:
	_hooks()
	return _module("effects").remove_effect(ctx, uid, reason)

static func remove_by_source(ctx: Variant, source: Variant) -> Variant:
	_hooks()
	return _module("effects").remove_by_source(ctx, source)

static func remove_by_tags(ctx: Variant, target: Variant, tags: Variant) -> Variant:
	_hooks()
	return _module("effects").remove_by_tags(ctx, target, tags)

static func tick_effects(ctx: Variant, kind: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("effects").tick_effects(ctx, kind, target)

static func consume_use(ctx: Variant, uid: Variant) -> Variant:
	_hooks()
	return _module("effects").consume_use(ctx, uid)

static func effects_of(ctx: Variant, target: Variant) -> Variant:
	_hooks()
	return _module("effects").effects_of(ctx, target)

static func has_effect_tag(ctx: Variant, target: Variant, tag: Variant) -> Variant:
	_hooks()
	return _module("effects").has_effect_tag(ctx, target, tag)

static func flush_pending(ctx: Variant) -> Variant:
	_hooks()
	return _module("effects").flush_pending(ctx)
