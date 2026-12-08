extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Pools = preload("res://game/rules/pools.gd")
const Hooks = preload("res://game/rules/hooks.gd")

static func register(hooks: Dictionary) -> void:
	hooks.register_command.call("engagePresence", _engage)
	hooks.register_command.call("eject", _eject)
	hooks.register_command.call("retreat", _retreat)
	hooks.register_verb.call("spawn", _spawn)
	hooks.on_signal.call("unitDied", "flow.spawn-tether", 0, _tether)
	hooks.on_signal.call("abilityResolved", "people.flow.capture", 0, _capture)
	hooks.on_signal.call("unitDied", "people.flow.infantry-death", 10, _infantry)
	hooks.on_signal.call("partBroken", "flow.core-destroyed", 50, _core)
	hooks.on_signal.call("poolDepleted", "flow.vital-depleted", 50, _vital)
	hooks.on_signal.call("layerBroken", "flow.defense-broken", 40, _defense)

static func _flow() -> Variant:
	return ModuleCache.resolve_module("flow")

static func _engage(ctx: Dictionary, cmd: Dictionary) -> Variant:
	if cmd.kind != "engagePresence":
		return {"code": "unsupported"}
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var u := State.unit(ctx, cmd.actor)
	if State.failed(u):
		return u
	var presence: Variant = runtime.get("presences", {}).get(cmd.target)
	if u.owner != "player" or not ctx.s.units.has(cmd.target) or runtime.unitStatus.get(cmd.target) != "presence" or presence == null or not presence.get("engageable", false) or presence.get("engaged", false):
		return {"code": "bad-target"}
	presence["engaged"] = true
	runtime.unitStatus[cmd.target] = "active"
	if cmd.target not in ctx.s.order:
		ctx.s.order.append(cmd.target)
	runtime["objectives"] = runtime.objectives.filter(func(o: Dictionary) -> bool: return o["for"] != "player")
	for kind: String in ["killTarget", "capture"]:
		runtime.objectives.append({"kind": kind, "params": {"unit": cmd.target}, "for": "player", "onComplete": "win"})
	var event := State.emit(ctx, "PresenceEngaged", {"unit": cmd.target, "by": cmd.actor})
	return event if State.failed(event) else null

static func _eject(ctx: Dictionary, cmd: Dictionary) -> Variant:
	return _flow().eject(ctx, cmd.actor)

static func _retreat(ctx: Dictionary, cmd: Dictionary) -> Variant:
	return _flow().retreat(ctx, cmd.actor)

static func _spawn(ctx: Dictionary, action: Dictionary, hc: Dictionary) -> Variant:
	var uid: Variant = Hooks.subject_unit(ctx, hc.self)
	if State.failed(uid):
		return uid
	var source: Variant = null
	if uid != null:
		source = State.unit(ctx, uid)
		if State.failed(source):
			return source
	var origin: Variant = hc.self.get("cell", source.pos if source != null else null)
	if origin == null:
		return null
	var pos: Variant = null
	if action.at == "adjacent":
		pos = _flow()._adjacent(ctx, origin)
		if State.failed(pos):
			return pos
	elif State.in_bounds(ctx.s, origin):
		var occupied: Variant = State.unit_at(ctx, origin)
		if State.failed(occupied):
			return occupied
		if occupied == null:
			pos = origin
	if pos == null:
		return null
	var stem := "%s-spawn-" % (uid if uid != null else hc.source)
	var n := 1
	while ctx.s.units.has(stem + str(n)):
		n += 1
	var spawned := State.make_unit(ctx, {"id": stem + str(n), "owner": source.owner if source != null else hc.self.get("faction", "berserk"),
		"pos": pos, "monster": {"species": action.species, "grade": action.grade}})
	if State.failed(spawned):
		return spawned
	if uid != null:
		if not ctx.s.rt.has("spawnParents"):
			ctx.s.rt["spawnParents"] = {}
		ctx.s.rt.spawnParents[spawned.id] = uid
	ctx.s.order.append(spawned.id)
	return null

static func _tether(ctx: Dictionary, p: Dictionary) -> Variant:
	if not p.get("unit") is String:
		return null
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var parent: Variant = runtime.monsters.get(p.unit)
	if parent == null:
		return null
	var species := State.require_def(ctx, "species", parent.species)
	if State.failed(species):
		return species
	if species.get("behaviors", {}).get("spawner", {}).get("tether") != "dieWithParent":
		return null
	var parents: Dictionary = runtime.get("spawnParents", {})
	var attack: Variant = ModuleCache.resolve_module("attack")
	for child: String in State.sorted_keys(parents):
		if parents[child] == p.unit:
			var killed: Variant = attack.kill_unit(ctx, child, p.get("killer") if p.get("killer") is String else null)
			if State.failed(killed):
				return killed
	return null

static func _capture(ctx: Dictionary, p: Dictionary) -> Variant:
	if p.get("hit") != true or not p.get("actor") is String or not p.get("target") is String or not p.get("ability") is String:
		return null
	var ability := State.require_def(ctx, "ability", p.ability)
	if State.failed(ability):
		return ability
	if "capture" in ability.tags:
		return _flow().capture(ctx, p.actor, p.target)
	return null

static func _infantry(ctx: Dictionary, p: Dictionary) -> Variant:
	if not p.get("unit") is String:
		return null
	var u := State.unit(ctx, p.unit)
	if State.failed(u):
		return u
	var frame: Variant = ctx.db.get_def("frame", "frame/infantry")
	if frame == null or u.frame != frame.id:
		return null
	var seats: Variant = State.seats_of(ctx, p.unit)
	if State.failed(seats):
		return seats
	var injury: Variant = ModuleCache.resolve_module("injury")
	for seat: Dictionary in seats:
		var killed: Variant = injury.kill_person(ctx, seat.person, p.unit)
		if State.failed(killed):
			return killed
	return null

static func _core(ctx: Dictionary, p: Dictionary) -> Variant:
	if not p.get("unit") is String:
		return null
	var u := State.unit(ctx, p.unit)
	if State.failed(u):
		return u
	if u.has("defense") and u.defense.part == p.get("part"):
		u.erase("defense")
	var active: Variant = State.is_active(ctx, p.unit)
	if State.failed(active):
		return active
	if active:
		var layers: Variant = ModuleCache.resolve_module("layers")
		var dead: Variant = layers.is_dead(ctx, p.unit)
		if State.failed(dead):
			return dead
		if dead:
			var attack: Variant = ModuleCache.resolve_module("attack")
			return attack.kill_unit(ctx, p.unit, p.get("attacker") if p.get("attacker") is String else null)
	return null

static func _vital(ctx: Dictionary, p: Dictionary) -> Variant:
	if p.get("kind") != "unit" or not p.get("owner") is String:
		return null
	var active: Variant = State.is_active(ctx, p.owner)
	if State.failed(active):
		return active
	if not active:
		return null
	var decls: Variant = Pools.pool_decls(ctx, {"unit": p.owner})
	if State.failed(decls):
		return decls
	if decls.any(func(d: Dictionary) -> bool: return d.id == p.get("pool") and d.get("vital", false)):
		var attack: Variant = ModuleCache.resolve_module("attack")
		return attack.kill_unit(ctx, p.owner, null)
	return null

static func _defense(ctx: Dictionary, p: Dictionary) -> Variant:
	if not p.get("unit") is String:
		return null
	var u := State.unit(ctx, p.unit)
	if State.failed(u):
		return u
	if u.has("defense"):
		var defense: Variant = ModuleCache.resolve_module("defense")
		var part: Variant = defense.defense_part(ctx, p.unit, u.defense.kind)
		if State.failed(part):
			return part
		if part != u.defense.part:
			u.erase("defense")
	return null
