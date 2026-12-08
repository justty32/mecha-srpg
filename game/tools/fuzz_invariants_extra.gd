extends RefCounted
const Rules = preload("res://game/rules/index.gd")

static func effects_of(s: Dictionary) -> Array:
	var result: Array = []
	for owner: Dictionary in s.units.values() + s.persons.values(): result.append_array(owner.effects)
	result.append_array(s.pending)
	result.append_array(s.rt.fieldEffects)
	return result

static func check(ctx: Dictionary, add: Callable, memory: Dictionary) -> void:
	var definitions: Array = []
	for kind: String in preload("res://game/core/ids.gd").CONTENT_KINDS: definitions.append_array(ctx.db.ids(kind))
	var sources: Array = ctx.s.units.keys() + ctx.s.persons.keys()
	for effect: Dictionary in effects_of(ctx.s): sources.append("fx:%s" % effect.uid)
	for unit: Dictionary in ctx.s.units.values():
		for ability: String in unit.sustained: sources.append("sustain:%s:%s" % [unit.id, ability])
	for owner: Dictionary in ctx.s.units.values() + ctx.s.persons.values():
		for contrib: Dictionary in owner.contribs:
			if not is_finite(float(contrib.value)): add.call("contrib-valid", "nonfinite contribution %s %s" % [owner.id, contrib.id])
			if contrib.source not in definitions and contrib.source not in sources: add.call("contrib-valid", "missing source %s on %s" % [contrib.source, owner.id])
	for effect: Dictionary in effects_of(ctx.s):
		var def: Variant = ctx.db.get_def("effect", effect.effect)
		var o: Dictionary = effect.owner
		if def == null or effect.remaining != null and (not is_finite(float(effect.remaining)) or effect.remaining < 0) or not is_finite(float(effect.stacks)) or effect.stacks < 1 or def != null and def.stack.has("max") and effect.stacks > def.stack.max: add.call("effects-valid", "invalid effect %s remaining=%s stacks=%s" % [effect.effect, effect.remaining, effect.stacks])
		var bad: bool = o.has("unit") and not ctx.s.units.has(o.unit) or o.has("person") and not ctx.s.persons.has(o.person) or o.has("faction") and not ctx.s.factions.has(o.faction) or effect.scope != "battle" and o.is_empty()
		if o.has("part") and (not o.has("unit") or not ctx.s.units.get(o.unit, {}).get("parts", {}).has(o.part)): bad = true
		if o.has("layer"):
			var layers: Array = ctx.s.units.get(o.get("unit"), {}).get("parts", {}).get(o.get("part"), {}).get("layers", [])
			if o.layer < 0 or o.layer >= layers.size(): bad = true
		if o.has("cell") and (o.cell.x < 0 or o.cell.y < 0 or o.cell.x >= ctx.s.map.width or o.cell.y >= ctx.s.map.height): bad = true
		if bad: add.call("effects-valid", "missing effect owner %s uid=%s" % [effect.effect, effect.uid])
	for unit: Dictionary in ctx.s.units.values():
		for id: String in unit.cooldowns:
			var n: Variant = unit.cooldowns[id]
			if not is_finite(float(n)) or n < 0: add.call("cooldowns", "invalid cooldown %s %s=%s" % [unit.id, id, n])
	dead_dont_act(ctx, add, memory)
	events(ctx, add, memory)

static func dead_dont_act(ctx: Dictionary, add: Callable, mem: Dictionary) -> void:
	for event: Dictionary in ctx.s.log.events.slice(mem.eventIndex):
		if event.get("turn") in mem.inactive and event.type in ["TurnStart", "AbilityUsed", "Moved"]: add.call("dead-dont-act", "inactive unit acts %s %s seq=%s" % [event.turn, event.type, event.seq])
		if event.type in ["UnitDied", "Retreated", "Captured", "Ejected"] and event.payload.get("unit") is String and event.payload.unit not in mem.inactive: mem.inactive.append(event.payload.unit)
	for id: String in ctx.s.rt.unitStatus:
		if ctx.s.rt.unitStatus[id] != "active" and id not in mem.inactive: mem.inactive.append(id)
		elif ctx.s.rt.unitStatus[id] == "active": mem.inactive.erase(id)
	var actor: Variant = Rules.current_actor(ctx.s)
	if actor != null and actor in mem.inactive: add.call("dead-dont-act", "currentActor is inactive " + actor)

static func finite_payload(value: Variant, path: String, add: Callable) -> void:
	if (value is int or value is float) and not is_finite(float(value)): add.call("events", "nonfinite event payload " + path)
	if value is Dictionary:
		for key: String in value: finite_payload(value[key], path + "." + key, add)
	if value is Array:
		for i: int in value.size(): finite_payload(value[i], "%s.%s" % [path, i], add)

static func events(ctx: Dictionary, add: Callable, mem: Dictionary) -> void:
	for i: int in range(mem.eventIndex, ctx.s.log.events.size()):
		var event: Dictionary = ctx.s.log.events[i]
		if event.seq != i: add.call("events", "event sequence gap index=%s seq=%s" % [i, event.seq])
		if not is_finite(float(event.round)) or event.round < mem.lastRound: add.call("events", "event round went backwards seq=%s" % event.seq)
		if mem.ended: add.call("events", "event after BattleEnd %s seq=%s" % [event.type, event.seq])
		if event.type == "BattleEnd": mem["ended"] = true
		mem["lastRound"] = event.round
		finite_payload(event.payload, event.type, add)
	mem["eventIndex"] = ctx.s.log.events.size()

static func termination(ctx: Dictionary, add: Callable) -> void:
	var runtime: Dictionary = ctx.s.rt
	if runtime.outcome == null: return
	if runtime.maxRounds != null and ctx.s.round > runtime.maxRounds: add.call("termination", "round exceeds maxRounds")
	if runtime.outcome.winner != null and not ctx.s.factions.has(runtime.outcome.winner): add.call("termination", "unknown winner %s" % runtime.outcome.winner)
	var result: Variant = Rules.battle_result(ctx)
	if result == null: add.call("termination", "outcome without battleResult"); return
	for id: String in runtime.unitStatus:
		var rows: Array = result.units.filter(func(u: Dictionary) -> bool: return u.id == id)
		var actual: Variant = rows[0].status if not rows.is_empty() else null
		var status: String = runtime.unitStatus[id]
		var valid: bool = actual == null if status == "presence" else actual == "alive" if status == "active" else actual in ["derelict-recovered", "derelict-lost"] if status == "derelict" else actual == status
		if not valid: add.call("termination", "result status mismatch %s %s/%s" % [id, status, actual])
