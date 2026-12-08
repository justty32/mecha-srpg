extends "res://game/rules/effect_stack.gd"

static func remove_by_source(ctx: Dictionary, source: String) -> Variant:
	var instances: Variant = _all(ctx)
	if State.failed(instances):
		return instances
	for e: Dictionary in ctx.s.pending:
		if e.uid >= 0:
			instances.append(e)
	var count := 0
	for e: Dictionary in instances:
		if e.source == source:
			var removed: Variant = remove_effect(ctx, e.uid, "source-removed")
			if State.failed(removed):
				return removed
			count += int(removed)
	return count

static func remove_by_tags(ctx: Dictionary, target: Dictionary, tags: Array) -> Variant:
	var instances: Variant = effects_of(ctx, target)
	if State.failed(instances):
		return instances
	for e: Dictionary in ctx.s.pending:
		if e.uid >= 0 and _matches(e, target):
			instances.append(e)
	var selected := []
	for e: Dictionary in instances:
		var def := State.require_def(ctx, "effect", e.effect)
		if State.failed(def):
			return def
		if def.tags.any(func(tag: String) -> bool: return tag in tags):
			selected.append(e)
	var count := 0
	for e: Dictionary in selected:
		var removed: Variant = remove_effect(ctx, e.uid, "tags-removed")
		if State.failed(removed):
			return removed
		count += int(removed)
	return count

static func tick_effects(ctx: Dictionary, kind: String, target: Variant) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var instances: Variant = _sorted(runtime.fieldEffects.duplicate()) if target is String and target == "field" else effects_of(ctx, target)
	if State.failed(instances):
		return instances
	for inst: Dictionary in instances:
		var clock := "rounds"
		if inst.scope not in FIELD_SCOPES:
			var def := State.require_def(ctx, "effect", inst.effect)
			if State.failed(def):
				return def
			clock = def.clock.kind
		if clock == kind and inst.remaining != null:
			inst["remaining"] = float(inst.remaining) - 1.0
			if inst.remaining <= 0:
				var removed: Variant = remove_effect(ctx, inst.uid, "expired")
				if State.failed(removed):
					return removed
	return null

static func consume_use(ctx: Dictionary, uid: float) -> Variant:
	var instances: Variant = _all(ctx)
	if State.failed(instances):
		return instances
	for inst: Dictionary in instances:
		if inst.uid != uid or inst.scope in FIELD_SCOPES:
			continue
		var def := State.require_def(ctx, "effect", inst.effect)
		if State.failed(def):
			return def
		if def.clock.kind == "uses" and inst.remaining != null:
			inst["remaining"] = float(inst.remaining) - 1.0
			if inst.remaining <= 0:
				var removed: Variant = remove_effect(ctx, uid, "expired")
				if State.failed(removed):
					return removed
		break
	return null

static func effects_of(ctx: Dictionary, target: Dictionary) -> Variant:
	var scope := "person" if target.has("person") else "mech" if target.has("unit") else "battle"
	var instances: Variant = _container(ctx, scope, target)
	if State.failed(instances):
		return instances
	return _sorted(instances.filter(func(e: Dictionary) -> bool: return _matches(e, target)))

static func has_effect_tag(ctx: Dictionary, target: Dictionary, tag: String) -> Variant:
	var instances: Variant = effects_of(ctx, target)
	if State.failed(instances):
		return instances
	for e: Dictionary in instances:
		var def := State.require_def(ctx, "effect", e.effect)
		if State.failed(def):
			return def
		if tag in def.tags:
			return true
	return false

static func flush_pending(ctx: Dictionary) -> Variant:
	if ctx.s.pending.any(func(e: Dictionary) -> bool: return e.uid < 0):
		return null
	while not ctx.s.pending.is_empty():
		var inst: Dictionary = ctx.s.pending[0]
		var status: Variant = _install(ctx, inst)
		for index: int in range(ctx.s.pending.size()):
			if is_same(ctx.s.pending[index], inst):
				ctx.s.pending.remove_at(index)
				break
		if State.failed(status):
			return status
	return null
