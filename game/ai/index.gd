extends RefCounted

const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Policy = preload("res://game/ai/policy.gd")
const Agent = preload("res://game/ai/agent.gd")
const Strategy = preload("res://game/ai/strategy.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const ObjectiveCache = preload("res://game/ai/objective_cache.gd")
const Tactical = preload("res://game/ai/policies/tactical.gd")
const Berserk = preload("res://game/ai/policies/berserk.gd")
const Swarm = preload("res://game/ai/policies/swarm.gd")
const Sentinel = preload("res://game/ai/policies/sentinel.gd")
const Flee = preload("res://game/ai/policies/flee.gd")
const Regroup = preload("res://game/ai/policies/regroup.gd")
const Scripted = preload("res://game/ai/policies/scripted.gd")
const AI_RNG_STREAM := 101

static var _policies_ready := false

static func _ensure_policies() -> void:
	if _policies_ready:
		return
	for plugin: Variant in [Tactical, Berserk, Swarm, Sentinel, Flee, Regroup, Scripted]:
		Policy.register_native_policy(plugin.policy())
	_policies_ready = true


static func policy_ids() -> Array:
	_ensure_policies()
	return Policy.policy_ids()


static func get_policy(id: String) -> Dictionary:
	_ensure_policies()
	return Policy.get_policy(id)


static func register_policy(policy: Dictionary) -> void:
	_ensure_policies()
	Policy.register_policy(policy)


static func capture_policy_snapshot() -> Dictionary:
	_ensure_policies()
	return Policy.capture_native_config(["tactical", "berserk", "swarm", "sentinel", "flee", "regroup", "scripted"])


static func install_policy_snapshot(config: Dictionary) -> Dictionary:
	var plugins: Array = [Tactical, Berserk, Swarm, Sentinel, Flee, Regroup, Scripted]
	if config.size() != plugins.size():
		return Result.failure("async policy 快照件數不符")
	var registry: Dictionary = {}
	for plugin: Variant in plugins:
		var policy: Dictionary = plugin.policy()
		var values: Variant = config.get(policy.id)
		if not values is Dictionary or values.get("id") != policy.id:
			return Result.failure("async policy 快照 id 不符：" + policy.id)
		for key in ["propose", "score", "onExecuted"]:
			if values.has(key):
				return Result.failure("async policy 快照不得攜帶回呼")
		var copied := preload("res://game/core/clone_state.gd").clone_value(values)
		if not Result.is_ok(copied):
			return copied
		policy.merge(copied.value, true)
		registry[policy.id] = policy
	return Policy.install_thread_registry(registry)


static func clear_policy_snapshot() -> void:
	Policy.clear_thread_registry()


static func release_objective_snapshot(view: Dictionary) -> void:
	ObjectiveCache.release(view)


static func clear_objective_snapshot_thread_cache() -> void:
	ObjectiveCache.clear_thread()


static func create_faction_ai(opts: Dictionary) -> Dictionary:
	_ensure_policies()
	var rng := Rng.create_rng(opts.seed, AI_RNG_STREAM)
	if not Result.is_ok(rng):
		return rng
	var default_policy: String = opts.get("policy", "tactical")
	var units: Dictionary = opts.get("unitPolicies", {})
	var memory: Dictionary = opts.get("memory", {})
	var agents: Dictionary = {}
	for id: String in Query.keys(units.merged(memory)):
		var agent := Agent.create_agent(id, units.get(id, default_policy), memory.get(id, {}))
		if Query.failed(agent):
			return agent
		agents[id] = agent
	return {"slot": opts.slot, "strategy": Strategy.create_default_strategy(), "agents": agents, "know": Knowledge.empty_knowledge(),
		"rng": rng.value, "params": opts.get("params", {}).duplicate(), "defaultPolicy": default_policy, "assignments": {}}


static func start_round(ai: Dictionary, q: Variant, s: Dictionary) -> Variant:
	var know := Knowledge.update_knowledge(q, s, ai.slot, ai.know)
	if Query.failed(know):
		return know
	var view := Knowledge.masked_state(q, s, ai.slot, know)
	if Query.failed(view):
		return view
	var own: Variant = Knowledge.own_units(q, s, ai.slot)
	if Query.failed(own):
		return own
	var strategy: Variant = ai.strategy
	var private_view: bool = Query.uses_native_adapter(q) and strategy is Object and strategy.get_script() == Strategy
	var plans: Variant = strategy.round_plan({"q": q, "s": s, "view": view, "slot": ai.slot, "know": know, "params": ai.params})
	if private_view:
		ObjectiveCache.release(view)
	if Query.failed(plans):
		return plans
	var assignments: Dictionary = {}
	for assignment: Dictionary in plans:
		assignments[assignment.unit] = assignment
	for unit: String in own:
		if not ai.agents.has(unit):
			var agent := Agent.create_agent(unit, ai.defaultPolicy)
			if Query.failed(agent):
				return agent
			ai.agents[unit] = agent
	ai["know"] = know
	ai["assignments"] = assignments
	return null


static func run_unit_turn(ai: Dictionary, q: Variant, s: Dictionary, unit: String, exec: Callable, opts: Dictionary = {}) -> Variant:
	if Query.unit(s, unit).get("owner") != ai.slot:
		return []
	var active: Variant = q.is_active(s, unit)
	if Query.failed(active):
		return active
	if not active:
		return []
	var agent: Dictionary = ai.agents.get(unit, {})
	if agent.is_empty():
		agent = Agent.create_agent(unit, ai.defaultPolicy)
		if Query.failed(agent):
			return agent
	var know := Knowledge.update_knowledge(q, s, ai.slot, ai.know)
	if Query.failed(know):
		return know
	var forward := func(state: Dictionary, cmd: Dictionary) -> Dictionary:
		var result: Dictionary = exec.call(state, cmd)
		if result.ok:
			for event: Dictionary in result.events:
				ai.strategy.on_event(event)
		return result
	var env := {"q": q, "s": s, "slot": ai.slot, "know": know, "assignment": ai.assignments.get(unit),
		"params": ai.params, "rng": ai.rng, "exec": forward}
	var commands: Variant = Agent.take_turn(env, agent, opts)
	if Query.failed(commands):
		return commands
	ai.agents[unit] = agent
	ai["know"] = env.know
	return commands


static func observe_events(ai: Dictionary, q: Variant, s: Dictionary, events: Array) -> Variant:
	var know := Knowledge.update_knowledge(q, s, ai.slot, ai.know)
	if Query.failed(know):
		return know
	know = Knowledge.observe(q, s, know, ai.slot, events)
	if Query.failed(know):
		return know
	ai["know"] = know
	for event: Dictionary in events:
		ai.strategy.on_event(event)
	return null
