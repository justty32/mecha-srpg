extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const JsNumber = preload("res://game/core/js_number.gd")
const Result = preload("res://game/core/result.gd")
const RegistrySnapshots = preload("res://game/rules/hooks_snapshot.gd")

# TS facade evaluation order for modules with registry side effects.
const REGISTRATION_ORDER = ["hooks", "objectives", "turn", "layers", "control", "command", "morale", "injury", "will", "flow"]

static var _verbs: Dictionary = {}
static var _commands: Dictionary = {}
static var _signals: Dictionary = {}
static var _registered: bool = false
static var _initialization := Mutex.new()

static func ensure_registered() -> void:
	_initialization.lock()
	if not _registered:
		_activate_modules(REGISTRATION_ORDER)
	_initialization.unlock()

static func _activate_modules(modules: Array) -> void:
	_registered = true
	RegistrySnapshots.mutex.lock()
	_verbs.clear()
	_commands.clear()
	_signals.clear()
	RegistrySnapshots.mutex.unlock()
	for module: String in modules:
		if module == "hooks":
			register_verb("pool", _pool)
			register_verb("apply", _apply)
			register_verb("remove", _remove)
			register_verb("emit", _emit)
		else:
			var script: Variant = ModuleCache.resolve_module(module)
			script.register(_register_api())
	if modules == REGISTRATION_ORDER:
		RegistrySnapshots.seal_native(_verbs, _commands, _signals)

static func capture_native_snapshot() -> Dictionary:
	ensure_registered()
	return RegistrySnapshots.capture(_verbs, _commands, _signals)

static func has_native_registry() -> bool:
	ensure_registered()
	return RegistrySnapshots.matches_native(_verbs, _commands, _signals)

static func install_native_snapshot(snapshot: Dictionary) -> Dictionary:
	return RegistrySnapshots.install(snapshot)

static func clear_thread_snapshot() -> void:
	RegistrySnapshots.clear_thread()

static func _register_api() -> Dictionary:
	return {"on_signal": on_signal, "register_verb": register_verb, "register_command": register_command}

static func register_verb(verb: String, handler: Callable) -> Variant:
	RegistrySnapshots.mutex.lock()
	var previous: Variant = _verbs.get(verb)
	_verbs[verb] = handler
	RegistrySnapshots.mutex.unlock()
	return previous

static func run_actions(ctx: Dictionary, actions: Array, hc: Dictionary) -> Variant:
	for action: Dictionary in actions:
		RegistrySnapshots.mutex.lock()
		var handler: Variant = RegistrySnapshots.table("verbs", _verbs).get(action["do"])
		RegistrySnapshots.mutex.unlock()
		var status: Variant = handler.call(ctx, action, hc) if handler != null else State.emit(ctx, "HookSkipped", {"verb": action["do"]})
		if State.failed(status):
			return status
	return null

static func dispatch_hook(ctx: Dictionary, hook: String, target: Dictionary) -> Variant:
	var effects: Variant = ModuleCache.resolve_module("effects")
	var instances: Variant = effects.effects_of(ctx, target)
	if State.failed(instances):
		return instances
	var ranked := []
	for inst: Dictionary in instances:
		var def := State.require_def(ctx, "effect", inst.effect)
		if State.failed(def):
			return def
		var order: Variant = def.get("order")
		if order == null:
			order = State.constant(ctx, "defaultEffectOrder")
			if State.failed(order):
				return order
		ranked.append({"order": order, "inst": inst})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.order != b.order:
			return a.order < b.order
		if a.inst.effect != b.inst.effect:
			return State.key_precedes(a.inst.effect, b.inst.effect)
		return a.inst.uid < b.inst.uid)
	var marker := {"uid": -1, "effect": "", "source": "", "scope": "battle", "owner": {},
		"remaining": null, "magnitude": 0, "stacks": 0, "contribIds": []}
	ctx.s.pending.append(marker)
	var status: Variant = _dispatch_ranked(ctx, hook, target, ranked, effects)
	for index: int in range(ctx.s.pending.size()):
		if is_same(ctx.s.pending[index], marker):
			if State.failed(status):
				ctx.s.pending.resize(index)
			else:
				ctx.s.pending.remove_at(index)
			break
	if State.failed(status):
		return status
	return effects.flush_pending(ctx)

static func _dispatch_ranked(ctx: Dictionary, hook: String, target: Dictionary, ranked: Array, effects: Variant) -> Variant:
	for entry: Dictionary in ranked:
		var inst: Dictionary = entry.inst
		var existing: Variant = effects.effects_of(ctx, target)
		if State.failed(existing):
			return existing
		if not existing.any(func(e: Dictionary) -> bool: return e.uid == inst.uid):
			continue
		var def := State.require_def(ctx, "effect", inst.effect)
		if State.failed(def):
			return def
		var actions: Array = def.hooks.get(hook, [])
		if actions.is_empty():
			continue
		var status: Variant = run_actions(ctx, actions, {"inst": inst, "self": inst.owner, "source": inst.source})
		if State.failed(status):
			return status
		if hook in ["onHit", "onBeingHit"]:
			status = effects.consume_use(ctx, inst.uid)
			if State.failed(status):
				return status
	return null

static func on_signal(name: String, key: String, order: int, handler: Callable) -> Variant:
	RegistrySnapshots.mutex.lock()
	if not _signals.has(name):
		_signals[name] = {}
	_signals[name][key] = {"order": order, "handler": handler, "key": key}
	RegistrySnapshots.mutex.unlock()
	return null

static func dispatch_signal(ctx: Dictionary, name: String, payload: Dictionary) -> Variant:
	RegistrySnapshots.mutex.lock()
	var handlers: Array = RegistrySnapshots.table("signals", _signals).get(name, {}).values()
	RegistrySnapshots.mutex.unlock()
	handlers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.order < b.order or (a.order == b.order and State.key_precedes(a.key, b.key)))
	for entry: Dictionary in handlers:
		var status: Variant = entry.handler.call(ctx, payload)
		if State.failed(status):
			return status
	return null

static func register_command(kind: String, handler: Callable) -> Variant:
	RegistrySnapshots.mutex.lock()
	_commands[kind] = handler
	RegistrySnapshots.mutex.unlock()
	return null

static func command_handler(kind: String) -> Variant:
	RegistrySnapshots.mutex.lock()
	var handler: Variant = RegistrySnapshots.table("commands", _commands).get(kind)
	RegistrySnapshots.mutex.unlock()
	return handler

static func subject_unit(ctx: Dictionary, subject: Dictionary) -> Variant:
	if subject.has("unit"):
		return subject.unit
	if subject.has("person"):
		var p := State.person(ctx, subject.person)
		return p if State.failed(p) else p.get("seat", {}).get("mech")
	return null

static func _pool(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var uid: Variant = subject_unit(ctx, hc.self)
	if State.failed(uid):
		return uid
	var owner := {}
	var state := {}
	if action.owner == "person" and hc.self.has("person"):
		owner["person"] = hc.self.person
		state = ctx.s.persons.get(hc.self.person, {})
	elif action.owner == "mech" and uid != null:
		owner["unit"] = uid
		state = ctx.s.units.get(uid, {})
	if not state.get("pools", {}).has(action.pool):
		return null
	var delta := State.eval_num(ctx, action.delta, hc.self)
	if not Result.is_ok(delta):
		return delta
	var pools: Variant = ModuleCache.resolve_module("pools")
	return pools.change_pool(ctx, owner, action.pool, delta.value, ("effect:" + JsNumber.format_number(hc.inst.uid)) if hc.inst != null else "effect:action")

static func _apply(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var uid: Variant = subject_unit(ctx, hc.self)
	if State.failed(uid):
		return uid
	var targets := []
	match action.to:
		"self":
			targets.append(hc.self)
		"seats":
			if uid != null:
				var seats: Variant = State.seats_of(ctx, uid)
				if State.failed(seats):
					return seats
				for seat: Dictionary in seats:
					targets.append({"person": seat.person})
		"cell":
			if hc.self.has("cell"):
				targets.append({"cell": hc.self.cell})
			elif uid != null:
				var u := State.unit(ctx, uid)
				if State.failed(u):
					return u
				targets.append({"cell": u.pos})
		_:
			if ctx.s.persons.has(hc.source):
				targets.append({"person": hc.source})
			elif ctx.s.units.has(hc.source):
				targets.append({"unit": hc.source})
	var effects: Variant = ModuleCache.resolve_module("effects")
	for target: Dictionary in targets:
		for effect: Variant in action.effects:
			var status: Variant = effects.apply_effect(ctx, effect, target, hc.source)
			if State.failed(status):
				return status
	return null

static func _remove(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var effects: Variant = ModuleCache.resolve_module("effects")
	return effects.remove_by_tags(ctx, hc.self, action.tags)

static func _emit(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var payload := {}
	for key: String in State.sorted_keys(action.get("payload", {})):
		var evaluated := State.eval_num(ctx, action.payload[key], hc.self)
		if not Result.is_ok(evaluated):
			return evaluated
		payload[key] = evaluated.value
	return State.emit(ctx, action.event, payload)

