extends RefCounted
const Checks = preload("res://game/tools/fuzz_invariants.gd")
const Extra = preload("res://game/tools/fuzz_invariants_extra.gd")
const Rules = preload("res://game/rules/index.gd")
const Generator = preload("res://game/tools/fuzz_generator.gd")
const Clone = preload("res://game/core/clone_state.gd")
var runner: Variant
var db: Variant
var state: Dictionary
var sim: Dictionary

static func run(test: Variant) -> bool:
	var loaded: Dictionary = preload("res://game/platform/content_files.gd").load_content_dirs(["content/base"])
	test.check(loaded.errors.is_empty(), "fuzz selftest content")
	if not loaded.errors.is_empty(): return false
	var generated := Generator.generate(loaded.db, 2218, "random")
	test.check(generated.ok, "fuzz generated setup")
	if not generated.ok: return false
	var created: Dictionary = Rules.create_battle(loaded.db, generated.value.setup, 2218)
	test.check(created.ok, "fuzz create battle")
	if not created.ok: return false
	var start: Dictionary = Rules.start_battle({"db":loaded.db,"s":created.value})
	test.check(start.ok, "fuzz start")
	if not start.ok: return false
	var suite := new()
	suite.runner = test
	suite.db = loaded.db
	suite.state = created.value
	suite.sim = generated.value
	return suite.execute()

func pair(name: String, check: Callable, corrupt: Callable) -> void:
	var clean: Array = []
	check.call({"db":db,"s":state}, func(invariant: String, _message: String, _warning: bool = false) -> void: clean.append(invariant))
	runner.check(clean.is_empty(), name + " clean " + str(clean))
	var cloned := Clone.clone_value(state)
	runner.check(cloned.ok, name + " clone")
	if not cloned.ok: return
	var ctx := {"db":db,"s":cloned.value}
	corrupt.call(ctx)
	var dirty: Array = []
	check.call(ctx, func(invariant: String, _message: String, _warning: bool = false) -> void: dirty.append(invariant))
	runner.check(name in dirty, name + " corrupt must fail " + str(dirty))

func execute() -> bool:
	pair("pool-bounds", Checks.pool_bounds, func(ctx: Dictionary) -> void:
		for unit: Dictionary in ctx.s.units.values():
			for decl: Dictionary in Rules.pool_decls(ctx, {"unit":unit.id}):
				if decl.capKind == "hard" and unit.pools.has(decl.id) and is_finite(float(unit.pools[decl.id].max)):
					unit.pools[decl.id]["cur"] = unit.pools[decl.id].max + 1
					return
		for person: Dictionary in ctx.s.persons.values():
			for decl: Dictionary in Rules.pool_decls(ctx, {"person":person.id}):
				if decl.capKind == "hard" and person.pools.has(decl.id) and is_finite(float(person.pools[decl.id].max)):
					person.pools[decl.id]["cur"] = person.pools[decl.id].max + 1
					return)
	pair("layer-hp", Checks.layer_hp, func(ctx: Dictionary) -> void:
		var layer: Dictionary = ctx.s.units.values()[0].parts.values()[0].layers[0]
		layer["broken"] = true
		layer["hp"] = 5)
	pair("death-consistency", Checks.death_consistency, func(ctx: Dictionary) -> void:
		var unit: Dictionary = ctx.s.units.values()[0]
		for part: Dictionary in Rules.part_defs(ctx, unit.id):
			if "core" in part.functions: unit.parts[part.id]["broken"] = true
		ctx.s.rt.unitStatus[unit.id] = "active")
	pair("positions", Checks.positions, func(ctx: Dictionary) -> void: ctx.s.units.values()[0].pos["x"] = -1)
	pair("seats", Checks.seats, func(ctx: Dictionary) -> void: ctx.s.units.values()[0].seats["corrupt"] = "missing-person")
	var extra: Callable = func(ctx: Dictionary, add: Callable) -> void: Extra.check(ctx, add, Checks.memory())
	pair("contrib-valid", extra, func(ctx: Dictionary) -> void: ctx.s.units.values()[0].contribs.append({"id":"corrupt","source":"missing-source","path":"self.attrs.initiative","op":"add","value":1}))
	pair("effects-valid", extra, func(ctx: Dictionary) -> void: ctx.s.pending.append({"uid":999,"effect":db.ids("effect")[0],"source":"test","scope":"mech","owner":{"unit":"missing-unit"},"remaining":-1,"magnitude":1,"stacks":0,"contribIds":[]}))
	pair("cooldowns", extra, func(ctx: Dictionary) -> void: ctx.s.units.values()[0].cooldowns["corrupt"] = -1)
	pair("dead-dont-act", func(ctx: Dictionary, add: Callable) -> void: Extra.dead_dont_act(ctx, add, Checks.memory()), func(ctx: Dictionary) -> void:
		var id: String = ctx.s.units.keys()[0]
		ctx.s.rt["active"] = id
		ctx.s.rt.unitStatus[id] = "dead")
	pair("events", func(ctx: Dictionary, add: Callable) -> void: Extra.events(ctx, add, Checks.memory()), func(ctx: Dictionary) -> void: ctx.s.log.events.pop_front())
	pair("termination", Extra.termination, func(ctx: Dictionary) -> void:
		ctx.s.rt["outcome"] = {"winner":"missing-slot","reason":"test"}
		ctx.s["round"] = ctx.s.rt.maxRounds + 1)
	pair("replay-hash", func(ctx: Dictionary, add: Callable) -> void: Checks.replay_hash(db, sim.setup, 2218, [], ctx.s, add), func(ctx: Dictionary) -> void: ctx.s.log.events[0].payload["corrupt"] = 1)
	pair("replay-hash", func(ctx: Dictionary, add: Callable) -> void: Checks.replay_hash(db, sim.setup, 2218, [], ctx.s, add), func(ctx: Dictionary) -> void: ctx.s.units.values()[0].pos["x"] += 1)
	pair("save-roundtrip", func(ctx: Dictionary, add: Callable) -> void: Checks.save_roundtrip(db, sim.setup, 2218, [], ctx.s, add), func(ctx: Dictionary) -> void: ctx.s["round"] += 1)
	var errors: Array = []
	var add: Callable = func(invariant: String, _message: String, _warning: bool = false) -> void: errors.append(invariant)
	var normal: Variant = Checks.no_throw(add, "test", func() -> int: return 1)
	runner.check(normal.value == 1, "no_throw success")
	runner.check(Checks.no_throw(add, "test", func() -> Dictionary: return {"ok":false,"error":"intentional"}) == null and errors == ["no-throw"], "no_throw Result failure")
	errors.clear()
	var legal := {"actor":"u","reachable":{"0,1":1},"abilities":[{"ability":"a","targets":[{"unit":"u"}]}],"wait":true,"end":true,"retreat":false,"eject":false}
	Checks.legal_enum(legal, legal.duplicate(true), add)
	runner.check(errors.is_empty(), "legal-enum clean")
	var corrupt: Dictionary = legal.duplicate(true)
	corrupt.reachable["-1,-1"] = 1
	Checks.legal_enum(corrupt, legal, add)
	runner.check(errors == ["legal-enum"], "legal-enum corrupt")
	errors.clear()
	Checks.ai_legal(0, add)
	runner.check(errors.is_empty(), "ai legal zero")
	Checks.ai_legal(1, add)
	runner.check(errors == ["ai-rejected"], "ai legal warning")
	errors.clear()
	var one: Dictionary = preload("res://game/sim/run.gd").run_battle({"db":db,"sim":sim,"seed":2218,"maxSteps":1})
	runner.check(one.ok, "one AI command prefix")
	if not one.ok: return false
	Checks.ai_determinism(db, sim, 2218, one.value.hash, 1, add)
	runner.check(errors.is_empty(), "ai deterministic prefix")
	Checks.ai_determinism(db, sim, 2218, "corrupt-hash", 1, add)
	runner.check(errors == ["ai-determinism"], "ai hash checker red")
	errors.clear()
	var session: Dictionary = preload("res://game/sim/session.gd").create_session({"db":db,"sim":sim,"seed":2218,"human":sim.slotProfiles.keys()})
	runner.check(session.ok, "preview session")
	if not session.ok: return false
	var command := {"kind":"end","actor":session.value.current_actor()}
	Checks.preview_pure(session.value, command, func() -> Dictionary: return {"ok":true}, add)
	runner.check(errors.is_empty(), "preview pure clean")
	Checks.preview_pure(session.value, command, func() -> Dictionary: return {"ok":false}, add)
	runner.check(errors == ["preview-pure"], "preview mismatch red")
	return true
