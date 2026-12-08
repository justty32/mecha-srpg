extends RefCounted
const Decision = preload("res://game/ai/agent_decision.gd")
const ObjectiveCache = preload("res://game/ai/objective_cache.gd")
const Policy = preload("res://game/ai/policy.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Danger = preload("res://game/ai/danger.gd")
const Retreat = preload("res://game/ai/retreat.gd")
const Search = preload("res://game/ai/search.gd")
const Support = preload("res://game/ai/support.gd")
const DEFAULTS := {"maxActions": 8, "maxRetries": 3, "maxPureMoves": 1, "band": 0.8}

var _env: Dictionary
var _agent: Dictionary
var _cached: Variant
var _external_snapshot := false
var _decision: Dictionary = {}
var _commands: Array = []
var _frame: Variant
var _pure_moves := 0

static func create_agent(unit: String, policy: String, memory: Dictionary = {}) -> Dictionary:
	var copied := Clone.clone_value(memory)
	if not Result.is_ok(copied):
		return copied
	return {"unit": unit, "policy": policy, "memory": copied.value}

static func policy_for(q: Variant, s: Dictionary, unit: String, fallback: String, params: Dictionary = {}) -> Variant:
	if Query.unit(s, unit).get("controlMode") == "berserk":
		return "berserk"
	var commander: Variant = q.commander_of(s, unit)
	if Query.failed(commander):
		return commander
	if not Query.runtime(s).get("noRetreat", false) and commander != null and Query.person(s, commander).get("morale") == "fleeing":
		var ready: Variant = Retreat.individual_retreat_ready(q, s, unit, params)
		if Query.failed(ready):
			return ready
		if ready:
			return "flee"
	return fallback

static func take_turn(env: Dictionary, agent: Dictionary, opts: Dictionary = {}) -> Variant:
	var turn := new()
	turn._env = env
	turn._agent = agent
	var result: Variant = turn._run(opts)
	turn._clear_snapshot()
	return result

func _active() -> Variant:
	return _env.q.is_active(_env.s, _agent.unit)

func _over() -> bool:
	return Query.runtime(_env.s).get("outcome") != null

func _clear_snapshot() -> void:
	if _cached != null and not _external_snapshot and Query.uses_native_adapter(_env.q):
		ObjectiveCache.release(_cached.view)
	_cached = null
	_external_snapshot = false

func _context() -> Dictionary:
	if _cached != null:
		return _cached
	var view := Knowledge.masked_state(_env.q, _env.s, _env.slot, _env.know, true)
	if Query.failed(view):
		return view
	var query: Variant = _env.q.for_snapshot(view) if _env.q.has_method("for_snapshot") else null
	if Query.failed(query):
		return query
	if query == null:
		query = _env.q
	var danger := Danger.danger_map(query, view, _env.slot, _env.know)
	if Query.failed(danger):
		return danger
	_cached = {"q": query, "s": _env.s, "view": view, "slot": _env.slot, "know": _env.know, "danger": danger,
		"assignment": _env.assignment, "params": _env.params, "rng": _env.rng}
	return _cached

func _decision_context() -> Dictionary:
	var context := _context()
	if Query.failed(context):
		return context
	var ctx := context.duplicate()
	_external_snapshot = _external_snapshot or not Policy.uses_native_callbacks(_decision.policy)
	if _decision.useFrame:
		ctx["params"] = _env.params.merged(_frame.params, true)
	var enabled: Variant = Search.search_allowed(ctx, _agent, _decision.policy.id, _env.params)
	if Query.failed(enabled):
		return enabled
	ctx["searchEnabled"] = enabled
	return ctx

func _commit_search() -> Variant:
	if _decision.is_empty():
		return null
	var active: Variant = _active()
	if Query.failed(active):
		return active
	if not active:
		return null
	var ctx := _decision_context()
	if Query.failed(ctx):
		return ctx
	if not ctx.searchEnabled:
		return null
	var hostile: Variant = Search.pursuit_hostile_only(ctx, _agent, _decision.policy.id)
	if Query.failed(hostile):
		return hostile
	var known: Variant = Knowledge.known_pursuit_cells(ctx, _agent.unit, hostile)
	if Query.failed(known):
		return known
	if not known.is_empty():
		return null
	var memory: Variant = Search.read_search_memory(_agent)
	if Query.failed(memory):
		return memory
	if memory == null:
		memory = Search.build_search_route(ctx, _agent)
		if Query.failed(memory):
			return memory
	var next := Search.reduce_search_progress(ctx, _agent, memory)
	if Query.failed(next):
		return next
	_agent.memory["search"] = next
	_clear_snapshot()
	return null

func _execute(cmd: Dictionary) -> Dictionary:
	_clear_snapshot()
	var result: Dictionary = _env.exec.call(_env.s, cmd)
	if not result.ok:
		return result
	var support := false
	if cmd.kind == "useAbility":
		var def: Variant = _env.q.ability_def(cmd.ability)
		if Query.failed(def):
			return def
		support = Support.is_support(def)
	var copied := Clone.clone_value(cmd)
	if not Result.is_ok(copied):
		return copied
	var knowledge := Knowledge.update_knowledge(_env.q, _env.s, _env.slot, _env.know)
	if Query.failed(knowledge):
		return knowledge
	knowledge = Knowledge.observe(_env.q, _env.s, knowledge, _env.slot, result.events)
	if Query.failed(knowledge):
		return knowledge
	_env["know"] = knowledge
	var error: Variant = _commit_search()
	if Query.failed(error):
		return error
	if support:
		Support.remember_support(_agent, _env.s.round, cmd.ability)
	_commands.append(copied.value)
	return result

func _end() -> Variant:
	if _over():
		return _commands
	var result := _execute({"kind": "end", "actor": _agent.unit})
	return result if Query.failed(result) or result.get("stop", false) else _commands

func _run(opts: Dictionary) -> Variant:
	var active: Variant = _active()
	if Query.failed(active):
		return active
	if not active:
		return _commands
	if _agent.policy == "tactical" and _env.q.has_method("frame_ai_profile"):
		_frame = _env.q.frame_ai_profile(_env.s, _agent.unit)
		if Query.failed(_frame):
			return _frame
	var max_actions := maxi(0, floori(opts.get("maxActions", DEFAULTS.maxActions)))
	var max_retries := maxi(1, floori(opts.get("maxRetries", DEFAULTS.maxRetries)))
	var max_moves := maxi(0, floori(_env.params.get("maxPureMoves", DEFAULTS.maxPureMoves)))
	for action: int in max_actions:
		if _over():
			return _commands
		var ctx := _context()
		if Query.failed(ctx):
			return ctx
		var base: Variant = policy_for(_env.q, _env.s, _agent.unit, _agent.policy, ctx.params)
		_decision = Decision.choose(_env, _agent, _frame, ctx, base)
		if Query.failed(_decision):
			return _decision
		var error: Variant = _commit_search()
		if Query.failed(error):
			return error
		ctx = _decision_context()
		if Query.failed(ctx):
			return ctx
		var policy: Dictionary = _decision.policy
		var candidates: Variant = policy.propose.call(ctx, _agent)
		if Query.failed(candidates):
			return candidates
		if policy.id in ["tactical", "sentinel", "swarm"] and _pure_moves >= max_moves:
			candidates = candidates.filter(func(c: Dictionary) -> bool: return c.cmd.kind != "move")
		if policy.id not in ["scripted", "flee"]:
			candidates = candidates.filter(func(c: Dictionary) -> bool:
				return c.cmd.kind != "useAbility" or not Support.support_used(_agent, _env.s.round, c.cmd.ability))
		var done: Variant = _try_candidates(policy, candidates, max_retries)
		if Query.failed(done) or done is Array:
			return done
	return _end()

func _try_candidates(policy: Dictionary, candidates: Array, max_retries: int) -> Variant:
	for failure: int in max_retries:
		var ctx := _decision_context()
		if Query.failed(ctx):
			return ctx
		var scored: Array = []
		var can_act := false
		for c: Dictionary in candidates:
			var score: Variant = policy.score.call(ctx, _agent, c)
			if Query.failed(score):
				return score
			scored.append({"c": c, "score": score})
			can_act = can_act or (c.cmd.kind != "end" and is_finite(float(score)) and score > 0)
		if can_act:
			scored = scored.filter(func(row: Dictionary) -> bool: return row.c.cmd.kind != "end")
		var band: float = policy.get("band", ctx.params.get("band", DEFAULTS.band))
		var candidate: Variant = Policy.select_candidate(_env.rng, scored, band)
		if Query.failed(candidate):
			return candidate
		if candidate == null:
			return _end()
		var outcome: Variant = _apply_candidate(policy, candidate)
		if Query.failed(outcome) or outcome is Array:
			return outcome
		if outcome == true:
			return null
		var key: Variant = Policy.candidate_key(candidate)
		if Query.failed(key):
			return key
		var remaining: Array = []
		for other: Dictionary in candidates:
			var other_key: Variant = Policy.candidate_key(other)
			if Query.failed(other_key):
				return other_key
			if other_key != key:
				remaining.append(other)
		candidates = remaining
	return _end()

func _apply_candidate(policy: Dictionary, candidate: Dictionary) -> Variant:
	var q: Variant = _env.q
	var s: Dictionary = _env.s
	var move: Variant = candidate.get("move")
	if move != null and q.distance(s.units[_agent.unit].pos, move) != 0:
		var path: Variant = q.path_to(s, _agent.unit, move)
		if Query.failed(path):
			return path
		if path == null:
			return false
		var moved := _execute({"kind": "move", "actor": _agent.unit, "path": path})
		if Query.failed(moved) or moved.get("stop", false):
			return moved
		if not moved.ok:
			return false
		var active: Variant = _active()
		if Query.failed(active):
			return active
		if not active:
			return _commands
	var result := _execute(candidate.cmd)
	if Query.failed(result) or result.get("stop", false):
		return result
	if not result.ok:
		return false
	if candidate.cmd.kind == "move":
		_pure_moves += 1
	if policy.has("onExecuted"):
		policy.onExecuted.call(_agent, candidate)
	if candidate.cmd.kind in ["end", "wait", "retreat", "eject"]:
		return _commands
	var active: Variant = _active()
	if Query.failed(active):
		return active
	return true if active else _commands
