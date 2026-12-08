extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Loader = preload("res://game/content/loader.gd")
const Ai = preload("res://game/ai/index.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Rules = preload("res://game/rules/index.gd")
const Replay = preload("res://game/sim/replay.gd")
const Run = preload("res://game/sim/run.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")
const ProfileQuery = preload("res://tests/godot/sim/profile_query.gd")

const PREFIX := 30


static func run(t: Variant) -> bool:
	var trace := Oracle.trace("ai")
	if not _require(t, trace, "load exact AI fixture"):
		return false
	var meta: Dictionary = trace.value
	var schema := Files.read_schema_defs()
	var pack := Files.read_pack_dir("content/base")
	var errors: Array = schema.errors + pack.errors
	t.eq(errors, [], "profile input content")
	if not errors.is_empty():
		return false
	var loaded := Loader.load_packs([pack], schema.defs)
	t.eq(loaded.errors, [], "profile compiled content")
	if not loaded.errors.is_empty():
		return false
	var commands: Array = []
	for record in meta.steps.slice(0, PREFIX):
		commands.append(record.step.cmd)
	var db: Variant = loaded.db
	var restored := Replay.replay(db, meta.sim.setup, meta.seed, commands)
	if not _require(t, restored, "battle state at the end of the 30-command prefix"):
		return false
	var state: Dictionary = restored.value
	var actor: Variant = Rules.current_actor(state)
	t.eq(actor, meta.steps[PREFIX].step.actor, "profile actor from replay prefix")
	if actor != meta.steps[PREFIX].step.actor:
		return false
	var slot: String = state.units[actor].owner
	var profile: Dictionary = meta.sim.slotProfiles.get(slot, {})
	var options: Dictionary = {"slot": slot, "seed": meta.seed, "policy": profile.get("policy", "tactical"),
		"params": profile.get("params", {}), "unitPolicies": meta.sim.unitPolicies.get(slot, {})}
	var metrics := ProfileQuery.counters()
	print("SIM_AI_PROFILE begin actor=", actor, " round=", state.round, " prefix=", PREFIX,
		" context=fresh AI seeded from fixture")
	var baseline := _actor_turn(db, Adapter.create_rules_query(db), state, actor, options)
	if not _require(t, baseline, "unmodified adapter actor turn"):
		return false
	print("SIM_AI_PROFILE original_us=", baseline.value.elapsedUs)
	var profiled := _actor_turn(db, ProfileQuery.new(db, null, metrics), state, actor, options, metrics)
	if not _require(t, profiled, "metered adapter actor turn"):
		return false
	var remainder: int = profiled.value.elapsedUs - metrics.previewCloneUs - metrics.previewExecutionUs \
		- metrics.predictionCloneUs - metrics.abilityCheckUs
	print("SIM_AI_PROFILE end elapsed_us=", profiled.value.elapsedUs, " unclassified_us=", remainder,
		" metrics=", metrics)
	t.ok(metrics.previewCalls > 0, "one or more actual ability previews")
	var detail := "RNG input=%s original=%s metered=%s" % [state.rng, baseline.value.state.rng, profiled.value.state.rng]
	return Oracle.match_full(t, profiled.value.commands, baseline.value.commands, "profile commands", detail) \
		and Oracle.match_full(t, profiled.value.aiRng, baseline.value.aiRng, "profile faction AI RNG", detail) \
		and Oracle.match_state(t, profiled.value.state, baseline.value.state, "profile state", detail)


static func _actor_turn(db: Variant, query: Variant, source: Dictionary, actor: String, options: Dictionary, metrics: Dictionary = {}) -> Dictionary:
	var copied := Clone.clone_value(source)
	if not Result.is_ok(copied):
		return copied
	var ai: Variant = Ai.create_faction_ai(options)
	if Run.failed(ai):
		return ai
	var initialized: Variant = Ai.start_round(ai, query, copied.value)
	if initialized != null:
		return initialized
	for key in metrics:
		metrics[key] = 0
	var exec := Adapter.create_rules_exec(db)
	var began := Time.get_ticks_usec()
	var commands: Variant = Ai.run_unit_turn(ai, query, copied.value, actor, exec)
	var elapsed := Time.get_ticks_usec() - began
	if not commands is Array:
		return commands
	return Result.success({"commands": commands, "state": copied.value, "aiRng": ai.rng, "elapsedUs": elapsed})


static func _require(t: Variant, reply: Dictionary, label: String) -> bool:
	var ok := Result.is_ok(reply)
	t.ok(ok, label if ok else "%s: %s" % [label, reply.get("error", reply)])
	return ok
