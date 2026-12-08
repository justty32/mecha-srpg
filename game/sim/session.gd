extends RefCounted

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Scenario = preload("res://game/sim/scenario.gd")
const Run = preload("res://game/sim/run.gd")
const Queries = preload("res://game/sim/session_queries.gd")
const Rules = preload("res://game/rules/index.gd")
const Observers = preload("res://game/sim/session_observers.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Plan = preload("res://game/sim/session_plan.gd")
const PlanAsync = preload("res://game/sim/session_plan_async.gd")

var state: Dictionary:
	get:
		return _state
var commands: Array:
	get:
		return _commands
var content_db: Variant:
	get:
		return _db
var rules_query: Variant:
	get:
		return _query

var _state: Dictionary
var _db: Variant
var _sim: Dictionary
var _seed: Variant
var _human: Array
var _max_steps: Variant
var _query: Variant
var _commands: Array = []
var _ais: Dictionary = {}
var _observers := Observers.new()
var _round_number: int = -1
var _attempts: int = 0
var _pending: Dictionary = {}
var _stalled: bool = false
var _busy: bool = false
var _async := PlanAsync.new()

static func create_session(opts: Dictionary) -> Dictionary:
	var limit: Variant = Run._or_default(opts.get("maxSteps"), 10000)
	if not Scenario.integer(limit) or limit < 0:
		return Result.failure("maxSteps 必須是非負整數")
	var created: Dictionary = Rules.create_battle(opts.db, opts.sim.setup, opts.seed)
	if not Result.is_ok(created):
		return created
	var started: Dictionary = Rules.start_battle({"db": opts.db, "s": created.value})
	if not Result.is_ok(started):
		return started
	return Result.success(new(opts, limit, created.value))

func _init(opts: Dictionary, limit: Variant, initial: Dictionary) -> void:
	_state = initial
	_db = opts.db
	_sim = opts.sim
	_seed = opts.seed
	_human = opts.get("human", []).duplicate()
	_max_steps = limit
	_query = Adapter.create_rules_query(_db)

func _ctx() -> Dictionary:
	return {"db": _db, "s": _state}

func current_actor() -> Variant:
	return Rules.current_actor(_state)

func is_human_turn() -> Variant:
	var current: Variant = outcome()
	if Run.failed(current):
		return current
	var actor: Variant = current_actor()
	if Run.failed(actor):
		return actor
	return current == null and _human_actor(actor)

func _human_actor(actor: Variant) -> bool:
	return actor != null and _state.units[actor].owner in _human

func outcome() -> Variant:
	var runtime: Variant = Rules.rt(_state)
	return runtime if Run.failed(runtime) else runtime.outcome

func result() -> Variant:
	return Rules.battle_result(_ctx())

func hash() -> Dictionary:
	return EventLog.hash_log(_state.log)

func preview(cmd: Dictionary) -> Dictionary:
	return Rules.preview_command(_ctx(), cmd)

func damage_factor(actor: String, ability: String, target: String) -> Variant:
	return Rules.damage_factor(_ctx(), actor, ability, target)

func movement_budget(id: String) -> Variant:
	return Rules.movement_budget(_ctx(), id)

func part_target_info(actor: String, ability: String, target: String, part: Variant = null) -> Dictionary:
	return Queries.part_target_info(_ctx(), actor, ability, target, part)


# 省略參數時取目前 actor，顯式 null 保留無 actor 的查詢。

func legal_actions(unit: Variant = false) -> Dictionary:
	var actor: Variant = current_actor()
	if Run.failed(actor):
		return actor
	var current: Variant = outcome()
	if Run.failed(current):
		return current
	var selected: Variant = actor if is_same(unit, false) else unit
	return Queries.legal_actions(_ctx(), _query, selected, actor, current != null or _attempts >= _max_steps)

func observe(observer: Callable) -> Callable:
	return _observers.observe(observer)

func start_ai_plan() -> Dictionary:
	return _async.start(self)

func accept_ai_plan(job: Variant) -> Dictionary:
	return _async.accept(self, job)

func has_pending_ai() -> bool:
	return not _pending.is_empty()

func cancel_ai_plan(job: Variant = null) -> void:
	_async.cancel(job)

func close() -> void:
	_async.closed = true
	_async.cancel()
	_async.pending_native = false
	_pending = {}

func submit(cmd: Dictionary) -> Dictionary:
	var current: Variant = outcome()
	if Run.failed(current):
		return current
	if current != null:
		return _reject("battle-over")
	if _async.closed:
		return _reject("closed")
	if _busy or _async.active():
		return _reject("busy")
	var actor: Variant = current_actor()
	if Run.failed(actor):
		return actor
	if not _human_actor(actor):
		return _reject("not-active")
	if _attempts >= _max_steps:
		return _reject("max-steps")
	_busy = true
	var reply := _submit_active(cmd, actor)
	_busy = false
	return reply

func _submit_active(cmd: Dictionary, actor: String) -> Dictionary:
	var ready: Variant = _prepare()
	if Run.failed(ready):
		return ready
	var slot: String = _state.units[actor].owner
	var from: int = _state.log.events.size()
	var reply := _execute(cmd)
	if Run.failed(reply):
		return reply
	var observed: Variant = Run.observe_others(_ais, slot, _query, _state, from)
	if Run.failed(observed):
		return observed
	if reply.ok:
		var reported := _notify(cmd, reply.events)
		if Run.failed(reported):
			return reported
	return reply

func step_ai() -> Variant:
	if _busy or _async.closed or _async.active() or _attempts >= _max_steps or _stalled:
		return null
	var current: Variant = outcome()
	if Run.failed(current):
		return current
	var actor: Variant = current_actor()
	if Run.failed(actor):
		return actor
	if actor == null or current != null or _human_actor(actor):
		return null
	_busy = true
	var reply: Variant = _step_active(actor)
	_busy = false
	return reply

func _step_active(actor: String) -> Variant:
	if not _async.can_replay():
		return Result.failure("ai-plan-custom-rules")
	if _pending.is_empty():
		var planned: Variant = _plan_turn(actor)
		if Run.failed(planned):
			return planned
	var pending := _pending
	while pending.index < pending.entries.size():
		var entry: Dictionary = pending.entries[pending.index]
		pending["index"] += 1
		var reply := _execute_entry(entry)
		if Run.failed(reply):
			return reply
		if not reply.ok:
			continue
		if not pending.entries.slice(pending.index).any(func(next: Dictionary) -> bool: return next.ok):
			while pending.index < pending.entries.size():
				var tail := _execute_entry(pending.entries[pending.index])
				pending["index"] += 1
				if Run.failed(tail):
					return tail
			var finished: Variant = _finish_turn()
			if Run.failed(finished):
				return finished
		return _notify(entry.cmd, reply.events)
	return _finish_turn()

func _plan_context(source: Dictionary) -> Dictionary:
	return {"state": source, "ais": _ais, "human": _human, "seed": _seed,
		"slotProfiles": _sim.slotProfiles, "unitPolicies": _sim.unitPolicies,
		"roundNumber": _round_number, "attempts": _attempts, "maxSteps": _max_steps}

func _prepare() -> Variant:
	var context := _plan_context(_state)
	var ready: Variant = Plan.prepare(context, _query)
	_round_number = context.roundNumber
	return ready

func _plan_turn(actor: String) -> Variant:
	var ready: Variant = _prepare()
	if Run.failed(ready):
		return ready
	var copied := Clone.clone_value(_state)
	if not Result.is_ok(copied):
		return copied
	var planned := Plan.plan(_plan_context(copied.value), actor, _db, _query)
	if not Result.is_ok(planned):
		return planned
	_pending = planned.value
	return null

func _finish_turn() -> Variant:
	var pending := _pending
	_pending = {}
	_async.pending_native = false
	var actor: Variant = current_actor()
	if Run.failed(actor):
		return actor
	_stalled = not pending.entries.any(func(entry: Dictionary) -> bool: return entry.ok) and actor == pending.actor
	if not pending.limited:
		return Run.observe_others(_ais, pending.slot, _query, _state, pending.from)
	return null

func _execute(cmd: Dictionary) -> Dictionary:
	var recorded := Clone.clone_value(cmd)
	if not Result.is_ok(recorded):
		return recorded
	_attempts += 1
	var reply: Dictionary = Rules.try_command(_ctx(), cmd)
	if reply.ok:
		_commands.append(recorded.value)
	return reply

func _execute_entry(entry: Dictionary) -> Dictionary:
	var reply := _execute(entry.cmd)
	if not Run.failed(reply) and reply.ok != entry.ok:
		return Result.failure("AI 佇列與真狀態不一致；state 僅供讀取")
	return reply

func _notify(cmd: Dictionary, events: Array) -> Dictionary:
	return _observers.notify(cmd, events)

func track_knowledge(slot: String) -> Variant:
	return _observers.track_knowledge(_state, _query, slot)

func run_ai_until_human() -> Variant:
	var before := _commands.size()
	while true:
		var step: Variant = step_ai()
		if Run.failed(step):
			return step
		if step == null:
			return _commands.size() - before
	return _commands.size() - before

static func _reject(code: String) -> Dictionary:
	return {"ok": false, "rejection": {"code": code}}
