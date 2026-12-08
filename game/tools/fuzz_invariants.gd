extends RefCounted
const Rules = preload("res://game/rules/index.gd")
const Extra = preload("res://game/tools/fuzz_invariants_extra.gd")
const Codec = preload("res://game/sim/save_codec.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Replay = preload("res://game/sim/replay.gd")
const Save = preload("res://game/sim/save.gd")
const Run = preload("res://game/sim/run.gd")
const NAMES := ["no-throw", "preview-pure", "pool-bounds", "layer-hp", "death-consistency", "dead-dont-act", "positions", "seats", "contrib-valid", "effects-valid", "cooldowns", "events", "termination", "replay-hash", "ai-determinism", "save-roundtrip", "ai-legal", "legal-enum"]

static func state_json(state: Dictionary) -> Dictionary:
	var encoded := Codec.encode(state)
	return Canonical.canonical_json(encoded.value) if encoded.ok else encoded

static func memory() -> Dictionary: return {"eventIndex": 0, "lastRound": 0, "ended": false, "inactive": []}

static func no_throw(add: Callable, phase: String, operation: Callable) -> Variant:
	# 原throw邊界在原生API改為Result；不把合法命令rejection冒充內部例外。
	var reply: Variant = operation.call()
	if reply is Dictionary and reply.get("ok") == false and reply.has("error"):
		add.call("no-throw", phase + ": " + str(reply.error))
		return null
	return {"value": reply}

static func ai_legal(rejected: int, add: Callable) -> void:
	if rejected > 0: add.call("ai-rejected", "AI rejected %s commands" % rejected, true)

static func ai_determinism(db: Variant, sim: Dictionary, seed: Variant, hash: String, max_steps: int, add: Callable) -> void:
	var run := Run.run_battle({"db": db, "sim": sim, "seed": seed, "maxSteps": max_steps})
	if not run.ok: add.call("no-throw", run.error); return
	if run.value.hash != hash: add.call("ai-determinism", "AI rerun hash mismatch")

static func legal_enum(bounded: Dictionary, full: Dictionary, add: Callable) -> void:
	if bounded.actor != full.actor: add.call("legal-enum", "actor differs from session enumeration")
	for cell: String in bounded.reachable:
		if full.reachable.get(cell) != bounded.reachable[cell]: add.call("legal-enum", "reachable differs from session enumeration " + cell)
	for kind: String in ["wait", "retreat", "eject", "end"]:
		if bounded[kind] and not full[kind]: add.call("legal-enum", "action absent from session enumeration " + kind)
	for ability: Dictionary in bounded.abilities:
		var targets: Array = []
		for entry: Dictionary in full.abilities:
			if entry.ability == ability.ability:
				for target: Dictionary in entry.targets:
					var encoded := Canonical.canonical_json(target)
					if encoded.ok: targets.append(encoded.value)
		for target: Dictionary in ability.targets:
			var encoded := Canonical.canonical_json(target)
			if not encoded.ok or encoded.value not in targets: add.call("legal-enum", "target absent from session enumeration " + ability.ability)

static func pool_bounds(ctx: Dictionary, add: Callable) -> void:
	var owners: Array = []
	for id: String in ctx.s.units: owners.append({"unit": id})
	for id: String in ctx.s.persons: owners.append({"person": id})
	for owner: Dictionary in owners:
		var container: Dictionary = ctx.s.units[owner.unit] if owner.has("unit") else ctx.s.persons[owner.person]
		var declarations: Array = Rules.pool_decls(ctx, owner)
		var fallback: Array = []
		if owner.has("unit"):
			for part: Dictionary in container.parts.values():
				for component: Variant in part.components.values():
					if component != null: fallback.append_array(ctx.db.get_def("component", component).pools)
		for id: String in container.pools:
			var pool: Dictionary = container.pools[id]
			var matches: Array = (declarations + fallback).filter(func(d: Dictionary) -> bool: return d.id == id)
			if matches.is_empty():
				if owner.has("unit") and ctx.s.rt.unitStatus[owner.unit] == "captured": continue
				add.call("pool-bounds", "missing pool declaration %s.%s" % [container.id, id]); continue
			var decl: Dictionary = matches[0]
			for key: String in ["cur", "max", "regen"]:
				var value: Variant = pool.get(key)
				if not (value is int or value is float) or is_nan(float(value)) or key != "max" and not is_finite(float(value)): add.call("pool-bounds", "invalid pool number %s.%s.%s=%s" % [container.id, id, key, value])
			if pool.cur < decl.min or decl.capKind == "hard" and pool.cur > pool.max: add.call("pool-bounds", "pool outside bounds %s.%s" % [container.id, id])

static func layer_hp(ctx: Dictionary, add: Callable) -> void:
	for unit: Dictionary in ctx.s.units.values():
		var captured: bool = ctx.s.rt.unitStatus[unit.id] == "captured"
		for id: String in unit.parts:
			var part: Dictionary = unit.parts[id]
			var defs: Array = [] if captured else Rules.layer_defs(ctx, unit.id, id)
			var structural: Array = []
			for i: int in part.layers.size():
				var layer: Dictionary = part.layers[i]
				if not is_finite(float(layer.hp)) or layer.hp < 0 or not captured and (i >= defs.size() or layer.hp > defs[i].hp): add.call("layer-hp", "layer hp outside definition %s.%s[%s]" % [unit.id, id, i])
				if layer.broken and layer.hp != 0: add.call("layer-hp", "broken layer has hp %s.%s[%s]" % [unit.id, id, i])
				if not captured and i < defs.size() and defs[i].structural: structural.append(i)
			if not captured and ctx.s.rt.unitStatus[unit.id] != "derelict" and not structural.is_empty() and part.broken != structural.all(func(i: int) -> bool: return part.layers[i].broken): add.call("layer-hp", "structural/part mismatch %s.%s" % [unit.id, id])

static func death_consistency(ctx: Dictionary, add: Callable) -> void:
	for id: String in ctx.s.units:
		if ctx.s.rt.unitStatus[id] == "active" and Rules.is_dead(ctx, id): add.call("death-consistency", "active unit has destroyed cores " + id)
	for id: String in ctx.s.rt.unitStatus:
		if ctx.s.rt.unitStatus[id] == "presence" and id in ctx.s.order: add.call("death-consistency", "presence in order " + id)
	var actor: Variant = Rules.current_actor(ctx.s)
	if actor != null and ctx.s.rt.unitStatus[actor] in ["presence", "dead", "retreated", "captured"]: add.call("death-consistency", "inactive unit selected from order " + actor)

static func positions(ctx: Dictionary, add: Callable) -> void:
	var occupied: Array = []
	for u: Dictionary in ctx.s.units.values():
		if ctx.s.rt.unitStatus[u.id] not in ["active", "presence"]: continue
		var pos: Dictionary = u.pos
		var key := "%s,%s" % [pos.x, pos.y]
		if floor(pos.x) != pos.x or floor(pos.y) != pos.y or pos.x < 0 or pos.y < 0 or pos.x >= ctx.s.map.width or pos.y >= ctx.s.map.height: add.call("positions", "out of bounds %s %s" % [u.id, key])
		if key in occupied: add.call("positions", "overlap %s %s" % [u.id, key])
		occupied.append(key)

static func seats(ctx: Dictionary, add: Callable) -> void:
	var seen: Array = []
	for unit: Dictionary in ctx.s.units.values():
		for seat: String in unit.seats:
			var id: Variant = unit.seats[seat]
			if id == null: continue
			if id in seen or ctx.s.persons.get(id, {}).get("seat", {}).get("mech") != unit.id: add.call("seats", "seat link mismatch %s.%s %s" % [unit.id, seat, id])
			seen.append(id)
	for p: Dictionary in ctx.s.persons.values():
		if p.get("seat") != null and p.id not in ctx.s.units.get(p.seat.mech, {}).get("seats", {}).values(): add.call("seats", "person seat missing reverse link " + p.id)

static func check_state(ctx: Dictionary, add: Callable, mem: Dictionary) -> void:
	pool_bounds(ctx, add)
	layer_hp(ctx, add)
	death_consistency(ctx, add)
	positions(ctx, add)
	seats(ctx, add)
	Extra.check(ctx, add, mem)

static func preview_pure(session: Variant, command: Dictionary, execute: Callable, add: Callable) -> Dictionary:
	var before := state_json(session.state)
	var preview: Dictionary = session.preview(command)
	if Run.failed(preview): return preview
	if Run.failed(preview.get("result")): return preview.result
	var after := state_json(session.state)
	if not before.ok or not after.ok or before.value != after.value: add.call("preview-pure", "preview mutated state: " + command.kind)
	var result: Dictionary = execute.call()
	if Run.failed(result): return result
	if result.ok != preview.get("result", {}).get("ok"): add.call("preview-pure", "preview/execute disagree: " + command.kind)
	return result

static func preview_rule_pure(ctx: Dictionary, command: Dictionary, execute: Callable, add: Callable) -> Dictionary:
	var before := state_json(ctx.s)
	var preview: Dictionary = Rules.preview_command(ctx, command)
	if Run.failed(preview): return preview
	var after := state_json(ctx.s)
	if not before.ok or not after.ok or before.value != after.value: add.call("preview-pure", "preview mutated state: " + command.kind)
	var result: Dictionary = execute.call()
	if Run.failed(result): return result
	if Run.failed(preview.result): return preview.result
	if result.ok != preview.result.ok: add.call("preview-pure", "preview/execute disagree: " + command.kind)
	return result

static func replay_hash(db: Variant, setup: Dictionary, seed: Variant, commands: Array, state: Dictionary, add: Callable) -> void:
	var replayed := Replay.replay(db, setup, seed, commands)
	if not replayed.ok: add.call("replay-hash", replayed.error); return
	var left := state_json(replayed.value)
	var right := state_json(state)
	if not left.ok or not right.ok or left.value != right.value: add.call("replay-hash", "replay whole state mismatch")

static func save_roundtrip(db: Variant, setup: Dictionary, seed: Variant, commands: Array, state: Dictionary, add: Callable) -> void:
	var save := Save.create_save(db, {"scenario": null, "seed": seed, "commands": commands, "setup": setup, "snapshot": state})
	if not save.ok: add.call("save-roundtrip", save.error); return
	var encoded := Save.serialize_save(save.value)
	if not encoded.ok: add.call("save-roundtrip", encoded.error); return
	var parsed := Save.parse_save(encoded.value)
	if not parsed.ok: add.call("save-roundtrip", parsed.error); return
	var loaded := Save.load_save(db, parsed.value, {"verifySnapshot": true})
	if not loaded.ok: add.call("save-roundtrip", loaded.error); return
	var left := state_json(loaded.value.state)
	var right := state_json(state)
	if not loaded.value.warnings.is_empty() or not left.ok or not right.ok or left.value != right.value: add.call("save-roundtrip", "saved state mismatch or verification skipped")
