extends "res://game/sim/session.gd"

const UndefinedValue = preload("res://game/core/undefined.gd")
const Replay = preload("res://game/sim/replay.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")

const SCENARIO := "scenario/skirmish-whitegloves"


func _plan_turn(actor: String) -> Variant:
	var reply: Variant = super._plan_turn(actor)
	if not Run.failed(reply):
		_pending.entries.append({"cmd": {"kind": "end", "actor": actor}, "ok": false})
	return reply


static func session_edges(t: Variant, db: Variant) -> bool:
	var sim := Run.scenario_to_setup(db, SCENARIO, 1, {"rounds": 3})
	if not _good(t, sim, "session scenario"):
		return false
	var config := {"db": db, "sim": sim.value, "seed": 1, "maxSteps": 4}
	var created := create_session(config)
	if not _good(t, created, "bounded session"):
		return false
	var session: Variant = created.value
	t.eq(session.content_db, db, "same content database")
	var observations: Array = []
	var busy: Array = []
	var unwatch: Callable = session.observe(func(step: Dictionary) -> void:
		observations.append({"step": step, "recorded": session.commands[-1]})
		busy.append(session.submit(step.cmd)))
	for index in range(4):
		var from: int = session.state.log.events.size()
		var advanced: Variant = session.step_ai()
		t.ok(advanced is Dictionary and advanced.has("cmd"), "bounded AI step")
		if not advanced is Dictionary or not advanced.has("cmd"):
			return false
		t.eq(session.commands.size(), index + 1, "one command per step")
		t.eq(observations.size(), index + 1, "one notification per step")
		Oracle.match_full(t, advanced.events, session.state.log.events.slice(from), "observed step event range")
		Oracle.match_full(t, observations[index].recorded, advanced.cmd, "notified after recording command")
		t.eq(busy[index].rejection.code, "busy", "reentrant submit")
	unwatch.call()
	t.eq(session.step_ai(), null, "exhausted AI budget")
	t.eq(session.run_ai_until_human(), 0, "no progress after limit")
	var exhausted: Dictionary = session.legal_actions()
	t.ok(exhausted.abilities.is_empty() and exhausted.reachable.is_empty() and not exhausted.end, "exhausted budget exposes no legal actions")
	var run := Run.run_battle(config)
	if not _good(t, run, "bounded run"):
		return false
	t.eq(run.value.stopped, "maxSteps", "run maxSteps distinction")
	t.eq(session.hash(), Result.success(run.value.hash), "bounded run and session agree")
	var zero := Run.run_battle({"db": db, "sim": sim.value, "seed": 1, "maxSteps": 0})
	if not _good(t, zero, "zero budget"):
		return false
	t.eq(zero.value.stopped, "maxSteps", "zero stops immediately")
	t.eq(zero.value.commands, [], "zero commands")
	t.eq(Run.run_battle({"db": db, "sim": sim.value, "seed": 1, "maxSteps": -1}).get("error"), "maxSteps 必須是非負整數", "negative maxSteps")
	var initial := create_session({"db": db, "sim": sim.value, "seed": 1})
	if not _good(t, initial, "turn order"):
		return false
	var first_slot: String = initial.value.state.units[initial.value.current_actor()].owner
	var human: Array = initial.value.state.factions.keys().filter(func(slot: String) -> bool: return slot != first_slot)
	var mixed := create_session({"db": db, "sim": sim.value, "seed": 1, "human": human})
	if not _good(t, mixed, "mixed session"):
		return false
	var actor: Variant = mixed.value.current_actor()
	var before: Dictionary = mixed.value.state.duplicate(true)
	t.eq(mixed.value.submit({"kind": "end", "actor": actor}).rejection.code, "not-active", "AI turn rejects human command")
	Oracle.match_full(t, mixed.value.state, before, "rejected human command state")
	t.ok(mixed.value.run_ai_until_human() > 0 and mixed.value.is_human_turn(), "run until human")
	t.eq(mixed.value.step_ai(), null, "AI does not play human slot")
	t.eq(mixed.value.submit({"kind": "end", "actor": mixed.value.current_actor()}).ok, true, "human submit")
	var immediate := create_session({"db": db, "sim": sim.value, "seed": 1, "human": [first_slot], "maxSteps": 0})
	if not _good(t, immediate, "human first with zero budget"):
		return false
	t.eq(immediate.value.submit({"kind": "end", "actor": immediate.value.current_actor()}).rejection.code, "max-steps", "human exhausted budget")
	return true


static func queries(t: Variant, db: Variant) -> bool:
	var units: Array = []
	for index in range(2):
		var owner: String = ["player", "enemy"][index]
		units.append({"id": owner, "owner": owner, "pos": {"x": index + 1, "y": 1}, "frame": "frame/hound-mk2",
			"components": {"right-weapon": "component/autocannon-30"},
			"persons": [{"id": owner + "-pilot", "def": "person/ren-kasai", "seat": "pilot"}]})
	var sim := {"scenario": null, "slotProfiles": {}, "unitPolicies": {},
		"setup": {"id": "session-targets", "maxRounds": 3, "objectives": [], "units": units,
			"map": {"width": 4, "height": 3, "fill": "terrain/plain", "exits": []}}}
	var config := {"db": db, "sim": sim, "seed": 1, "human": ["player", "enemy"]}
	var created := create_session(config)
	if not _good(t, created, "query session"):
		return false
	var session: Variant = created.value
	var initial: Dictionary = session.state.duplicate(true)
	var hash_before: Dictionary = session.hash()
	var legal: Dictionary = session.legal_actions()
	if Run.failed(legal):
		t.eq(legal.error, "", "legal query")
		return false
	t.ok(legal.actor != null and legal.end and not legal.reachable.is_empty(), "basic legal actions")
	t.eq(session.legal_actions("missing").abilities, [], "unknown actor legal list")
	t.eq(session.legal_actions(null).actor, null, "explicit absent actor")
	t.ok(not session.rules_query.abilities_of(session.state, legal.actor).is_empty(), "read-only query abilities")
	var checked := 0
	for capability in legal.abilities:
		for target in capability.targets:
			var fresh := create_session(config)
			if not _good(t, fresh, "fresh legal query session"):
				return false
			var reply: Dictionary = fresh.value.submit({"kind": "useAbility", "actor": legal.actor,
				"ability": capability.ability, "target": target})
			t.eq(reply.ok, true, "submit enumerated target " + str(target))
			checked += 1
	t.ok(checked > 0, "nonempty legal target check")
	var target: String = "enemy" if legal.actor == "player" else "player"
	var part: String = session.state.units[target].parts.keys()[0]
	var budget: Variant = session.movement_budget(legal.actor)
	t.ok(budget is Dictionary and not Run.failed(budget) and budget.has("reachableBudget"), "movement budget query")
	var factor: Variant = session.damage_factor(legal.actor, "ability/burst-30", target)
	t.ok(factor is float or factor is int, "damage factor query")
	var info: Dictionary = session.part_target_info(legal.actor, "ability/burst-30", target, part)
	t.ok(not Run.failed(info) and info.has("layers") and info.has("disabledAbilities"), "part target info query")
	var command := {"kind": "end", "actor": legal.actor}
	var untouched: Dictionary = command.duplicate(true)
	var previewed: Dictionary = session.preview(command)
	Oracle.match_full(t, command, untouched, "preview preserves command input")
	var rejected: Dictionary = session.preview({"kind": "end", "actor": "invalid-unit"})
	t.eq(rejected.result.get("rejection", {}).get("code"), "bad-actor", "preview reports ordinary rejection")
	t.ok(previewed.result.ok and not previewed.result.events.is_empty(), "preview planned events")
	t.ok(not Oracle.first_diff(previewed.state, initial).is_empty(), "preview produces different state")
	Oracle.match_full(t, session.state, initial, "preview and legal preserve complete state and RNG")
	t.eq(session.hash(), hash_before, "query preserves hash")
	t.eq(session.commands, [], "query leaves history empty")
	return true


static func script_and_tail(t: Variant, db: Variant) -> bool:
	var built := Run.scenario_to_setup(db, SCENARIO, 1, {"rounds": 2})
	if not _good(t, built, "script scenario"):
		return false
	var config := {"db": db, "sim": built.value, "seed": 1}
	var made: Dictionary = Rules.create_battle(db, built.value.setup, 1)
	if not _good(t, made, "tail battle create"):
		return false
	var context := {"db": db, "s": made.value}
	if not _good(t, Rules.start_battle(context), "tail battle ready"):
		return false
	var tailed: Variant = new(config, 10000, made.value)
	var ai := Run.run_battle(config)
	if not _good(t, ai, "ordinary run"):
		return false
	t.eq(tailed.run_ai_until_human(), ai.value.commands.size(), "successful steps survive rejected tail")
	t.ok(tailed.outcome(), "rejected tail never stalls pre-outcome")
	t.eq(tailed.hash(), Result.success(ai.value.hash), "rejected tail unchanged digest")
	var scripts: Dictionary = {"player": {"kind": "script", "commands": []}, "enemy": {"kind": "script", "commands": []}}
	for cmd in ai.value.commands:
		var owner: String = ai.value.state.units[cmd.actor].owner
		scripts[owner].commands.append(cmd)
	var replayed := Run.run_battle({"db": db, "sim": built.value, "seed": 1, "players": scripts})
	if not _good(t, replayed, "script run"):
		return false
	t.eq(replayed.value.hash, ai.value.hash, "script replay hash")
	t.eq(replayed.value.rejected, 0, "valid script has no rejection")
	scripts.player["commands"] = []
	scripts.enemy["commands"] = []
	var fallback := Run.run_battle({"db": db, "sim": built.value, "seed": 1, "players": scripts})
	if not _good(t, fallback, "script fallback"):
		return false
	t.ok(fallback.value.commands.all(func(command: Dictionary) -> bool: return command.kind == "end"), "empty script fallback end")
	t.eq(fallback.value.stopped, "outcome", "script fallback outcome")
	var first_actor: String = fallback.value.commands[0].actor
	var first_slot: String = fallback.value.state.units[first_actor].owner
	scripts[first_slot]["commands"] = [{"kind": "end", "actor": "missing-unit"}]
	var stalled := Run.run_battle({"db": db, "sim": built.value, "seed": 1, "players": scripts})
	if not _good(t, stalled, "rejected script run"):
		return false
	t.eq(stalled.value.stopped, "stalled", "rejection without progress stalls")
	t.eq(stalled.value.rejected, 1, "rejected attempt counted")
	t.eq(stalled.value.commands, [], "rejection never enters history")
	scripts[first_slot]["commands"] = []
	var compared := Replay.rerun_ai_and_compare({"db": db, "sim": built.value, "seed": 1, "players": scripts}, [UndefinedValue.value()])
	t.eq(compared, Result.success({"ok": false, "firstDiff": 0}), "rerun compares first missing command")

	var rift := Run.scenario_to_setup(db, "scenario/rift-edge-nest", 1, {"rounds": 3})
	var expected := Oracle.vector("other-run")
	if not _good(t, rift, "rift scenario") or not _good(t, expected, "rift oracle"):
		return false
	var expedition := create_session({"db": db, "sim": rift.value, "seed": 1})
	if not _good(t, expedition, "rift session"):
		return false
	var advanced: Variant = expedition.value.run_ai_until_human()
	t.eq(advanced, expected.value.rift.commands.size(), "rift no intermediate null")
	Oracle.match_full(t, expedition.value.commands, expected.value.rift.commands, "rift oracle commands")
	t.eq(expedition.value.hash(), Result.success(expected.value.rift.hash), "rift oracle hash")
	t.ok(expedition.value.outcome() != null, "rift reaches outcome")
	return true


static func seed_difference(t: Variant, db: Variant) -> bool:
	var expected := Oracle.vector("ai")
	var second := Run.scenario_to_setup(db, SCENARIO, 2, {"rounds": 3})
	if not _good(t, expected, "seed 1 oracle") or not _good(t, second, "seed 2 setup"):
		return false
	var ran := Run.run_battle({"db": db, "sim": second.value, "seed": 2})
	if not _good(t, ran, "seed 2 run"):
		return false
	t.ok(expected.value.hash != ran.value.hash, "different seed yields different hash")
	return true


static func knowledge_lifecycle(t: Variant, db: Variant) -> bool:
	var built := Run.scenario_to_setup(db, SCENARIO, 1, {"rounds": 3})
	if not _good(t, built, "knowledge scenario"):
		return false
	var config := {"db": db, "sim": built.value, "seed": 1}
	var tracked := create_session(config)
	var canceled := create_session(config)
	if not _good(t, tracked, "knowledge session") or not _good(t, canceled, "canceled knowledge session"):
		return false
	var stop: Variant = tracked.value.track_knowledge("player")
	var cancel: Variant = canceled.value.track_knowledge("player")
	if not stop is Callable or not cancel is Callable:
		t.ok(false, "knowledge observer callable")
		return false
	cancel.call()
	var was_visible := false
	while true:
		var step: Variant = tracked.value.step_ai()
		if Run.failed(step):
			t.eq(step.error, "", "knowledge action")
			return false
		if step == null:
			break
		was_visible = was_visible or not tracked.value.state.knowledge.player.visible.is_empty()
	stop.call()
	var drained: Variant = canceled.value.run_ai_until_human()
	if Run.failed(drained):
		t.eq(drained.error, "", "canceled knowledge action")
		return false
	t.ok(was_visible, "tracking saw enemies")
	t.ok(not tracked.value.state.knowledge.player.lastSeen.is_empty(), "tracking retains last seen")
	t.eq(tracked.value.state.knowledge.enemy.visible, [], "other slot untracked")
	t.eq(canceled.value.state.knowledge.player.visible, [], "unsubscribe stops tracking")
	t.eq(tracked.value.hash(), canceled.value.hash(), "knowledge does not alter hash")
	return true


static func _good(t: Variant, reply: Variant, label: String) -> bool:
	var ok := Result.is_ok(reply)
	t.ok(ok, "%s %s" % [label, str(reply).left(160)] if not ok else label)
	return ok
