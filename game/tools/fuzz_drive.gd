extends RefCounted
const Generator = preload("res://game/tools/fuzz_generator.gd")
const Checks = preload("res://game/tools/fuzz_invariants.gd")
const Extra = preload("res://game/tools/fuzz_invariants_extra.gd")
const Rules = preload("res://game/rules/index.gd")
const Session = preload("res://game/sim/session.gd")
const Run = preload("res://game/sim/run.gd")
const Rng = preload("res://game/core/rng.gd")
const Clone = preload("res://game/core/clone_state.gd")
const MAX_STEPS := 4000

static func group_key(invariant: String, message: String) -> String:
	return invariant + ":" + RegEx.create_from_string("\\d+").sub(message.get_slice("\n", 0), "#", true)

static func trial(db: Variant, seed: Variant, mode: String) -> Dictionary:
	var trial := {"seed": seed, "mode": mode, "scenario": null, "steps": 0, "round": 0, "issues": [], "midSaveStep": null}
	var local := {"state": null, "command": null, "checkpoint": null}
	var seen: Dictionary = {}
	var add: Callable = func(invariant: String, message: String, warning: bool = false) -> void:
		var key := group_key(invariant, message)
		if seen.has(key): return
		seen[key] = true
		var finding := {"seed": seed, "mode": mode, "invariant": invariant, "message": message, "warning": warning, "step": trial.steps}
		if local.state != null: finding["round"] = local.state.round
		if local.command != null: finding["command"] = local.command.duplicate(true)
		trial.issues.append(finding)
	var generated := Generator.generate(db, seed, mode)
	if not generated.ok: add.call("gen-error", generated.error); return trial
	var sim: Dictionary = generated.value
	trial["scenario"] = sim.scenario
	var created: Dictionary = Rules.create_battle(db, sim.setup, seed)
	if not created.ok: add.call("setup-rejected", created.error); add.call("no-throw", "createBattle: " + created.error); return trial
	local["state"] = created.value
	var memory := Checks.memory()
	var inspect: Callable = func() -> void:
		trial["round"] = local.state.round
		Checks.check_state({"db": db, "s": local.state}, add, memory)
	var remember: Callable = func(commands: Array) -> void:
		if trial.midSaveStep != null or local.state.rt.outcome != null: return
		var copied := Clone.clone_value(local.state)
		if not copied.ok: add.call("no-throw", copied.error); return
		local["checkpoint"] = {"state": copied.value, "commands": commands.duplicate(true), "step": trial.steps}
		if trial.steps >= int(seed) % maxi(1, sim.setup.units.size()):
			trial["midSaveStep"] = trial.steps
			Checks.save_roundtrip(db, sim.setup, seed, commands, copied.value, add)
			local["checkpoint"] = null
	var commands: Array = []
	if mode == "ai":
		var started: Dictionary = Rules.start_battle({"db": db, "s": local.state})
		if not started.ok: add.call("no-throw", "startBattle: " + started.error); return trial
		inspect.call()
		remember.call(commands)
		var run := Run.run_battle({"db": db, "sim": sim, "seed": seed, "maxSteps": MAX_STEPS})
		if not run.ok: add.call("no-throw", "runBattle: " + run.error); return trial
		commands = run.value.commands
		if run.value.rejected > 0: add.call("ai-rejected", "AI rejected %s commands" % run.value.rejected, true)
		for command: Dictionary in commands:
			local["command"] = command
			var execute: Callable = func() -> Dictionary: return Rules.try_command({"db": db, "s": local.state}, command)
			var attempt: Callable = func() -> Dictionary: return Checks.preview_rule_pure({"db": db, "s": local.state}, command, execute, add) if trial.steps % 10 == 0 else execute.call()
			var guarded: Variant = Checks.no_throw(add, "tryCommand/previewCommand", attempt)
			if guarded == null: return trial
			var executed: Dictionary = guarded.value
			if not executed.ok: add.call("replay-hash", "recorded AI command rejected during reconstruction"); break
			trial["steps"] += 1
			inspect.call()
			remember.call(commands.slice(0, trial.steps))
		local["state"] = run.value.state
		if int(seed) % 5 == 0:
			var repeated := Run.run_battle({"db": db, "sim": sim, "seed": seed, "maxSteps": MAX_STEPS})
			if not repeated.ok or repeated.value.hash != run.value.hash: add.call("ai-determinism", "AI rerun hash mismatch")
	else:
		var human: Array = sim.setup.factions.keys()
		if "berserk" not in human: human.append("berserk")
		var session := Session.create_session({"db": db, "sim": sim, "seed": seed, "human": human, "maxSteps": MAX_STEPS})
		if not session.ok: add.call("no-throw", "createSession: " + session.error); return trial
		var s: Variant = session.value
		local["state"] = s.state
		inspect.call()
		remember.call(s.commands)
		var random := Rng.create_rng(seed, 802)
		if not random.ok: add.call("no-throw", random.error); return trial
		var counts: Dictionary = {}
		for attempt: int in MAX_STEPS:
			if s.outcome() != null: break
			var actor: Variant = s.current_actor()
			if actor == null: break
			var key := "%s:%s" % [s.state.round, actor]
			var count: int = counts.get(key, 0)
			var legal: Dictionary = preload("res://game/tools/fuzz_legal.gd").bounded(s) if mode == "scenario" else s.legal_actions()
			if Run.failed(legal): add.call("no-throw", "legalActions/previewCommand/submit: " + legal.error); return trial
			if mode == "scenario" and attempt % 50 == 0:
				var full: Dictionary = s.legal_actions()
				if Run.failed(full): add.call("no-throw", "legalActions/previewCommand/submit: " + full.error); return trial
				preload("res://game/tools/fuzz_legal.gd").compare(legal, full, add)
			var candidates: Array = []
			if count >= 12: candidates.append({"kind": "end", "actor": actor})
			else:
				var cells: Array = legal.reachable.keys()
				cells.sort()
				for cell: String in cells:
					var xy := cell.split(",")
					candidates.append({"kind": "move", "actor": actor, "path": [{"x": int(xy[0]), "y": int(xy[1])}]})
				for ability: Dictionary in legal.abilities:
					for target: Dictionary in ability.targets: candidates.append({"kind": "useAbility", "actor": actor, "ability": ability.ability, "target": target})
				for kind: String in ["wait", "end", "retreat", "eject"]:
					if legal[kind]: candidates.append({"kind": kind, "actor": actor})
			if candidates.is_empty(): add.call("legal-rejected", "no legal actions for actor " + actor); break
			var buckets: Array = [candidates.filter(func(c: Dictionary) -> bool: return c.kind == "useAbility"), candidates.filter(func(c: Dictionary) -> bool: return c.kind == "move"), candidates.filter(func(c: Dictionary) -> bool: return c.kind in ["wait", "end"]), candidates.filter(func(c: Dictionary) -> bool: return c.kind in ["retreat", "eject"])]
			var weights: Array = [60, 25, 13, 2]
			var total: int = 0
			for i: int in weights.size():
				if buckets[i].is_empty(): weights[i] = 0
				total += weights[i]
			var roll: int = Rng.next_int(random.value, total).value
			var bucket := 0
			while roll >= weights[bucket]: roll -= weights[bucket]; bucket += 1
			var command: Dictionary = buckets[bucket][Rng.next_int(random.value, buckets[bucket].size()).value].duplicate(true)
			if command.kind == "move":
				var path: Variant = s.rules_query.path_to(s.state, actor, command.path[0])
				if Run.failed(path): add.call("no-throw", "legalActions/previewCommand/submit: " + path.error); return trial
				if path == null: add.call("legal-rejected", "reachable destination has no path " + actor); break
				command["path"] = path
			local["command"] = command
			var execute: Callable = func() -> Dictionary: return s.submit(command)
			var submit: Callable = func() -> Dictionary: return Checks.preview_pure(s, command, execute, add) if attempt % 10 == 0 else execute.call()
			var guarded: Variant = Checks.no_throw(add, "legalActions/previewCommand/submit", submit)
			if guarded == null: return trial
			var submitted: Dictionary = guarded.value
			if not submitted.ok: add.call("legal-rejected", "legal action rejected " + command.kind)
			counts[key] = count + 1
			if submitted.ok: trial["steps"] += 1; inspect.call(); remember.call(s.commands)
		commands = s.commands.duplicate(true)
	local["command"] = null
	trial["events"] = {}
	for e: Dictionary in local.state.log.events: trial.events[e.type] = trial.events.get(e.type, 0) + 1
	if local.checkpoint != null and trial.midSaveStep == null:
		trial["midSaveStep"] = local.checkpoint.step
		Checks.save_roundtrip(db, sim.setup, seed, local.checkpoint.commands, local.checkpoint.state, add)
	if local.state.rt.outcome == null: add.call("no-termination", "battle did not terminate round=%s steps=%s limit=%s" % [local.state.round, trial.steps, MAX_STEPS])
	Extra.termination({"db": db, "s": local.state}, add)
	Checks.replay_hash(db, sim.setup, seed, commands, local.state, add)
	Checks.save_roundtrip(db, sim.setup, seed, commands, local.state, add)
	return trial
