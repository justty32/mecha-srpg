extends RefCounted
const Result=preload("res://game/core/result.gd")
const Json=preload("res://game/core/js_json.gd")
const Tick=preload("res://game/ops/time/tick.gd")
const Clone=preload("res://game/core/clone_state.gd")
const Actors=preload("res://game/ops/world/actors.gd")
const Undefined=preload("res://game/core/undefined.gd")

var options: Dictionary
var state: Dictionary
var commands: Array=[]
var summary: Array=[]
var first_day: Variant
var period: Variant
var target: Variant

static func run_campaign(opts: Dictionary) -> Dictionary:
	if not Tick.safe_integer(opts.get("months")) or opts.months<0: return Result.failure("invalid-months")
	var policy: Variant=opts.get("policy")
	if policy is String and not policy in ["idle","greedy","random","merc"] or not (policy is String or policy is Callable): return Result.failure("unknown-policy")
	var ownership: Variant=opts.get("stateCacheOwnership","auto")
	if not ownership is String or ownership not in ["auto","runner","retain"]: return Result.failure("invalid-state-cache-ownership")
	var runner:=new(); runner.options=opts
	return runner._finish(runner._run())

func _owns_state_cache() -> bool:
	var mode: String=options.get("stateCacheOwnership","auto")
	if mode=="runner": return true
	if mode=="retain" or not options.policy is String: return false
	for key: String in ["onDay","onTick"]:
		var callback: Variant=options.get(key)
		if callback!=null and not Undefined.is_undefined(callback): return false
	var battle: Variant=options.get("battle")
	return battle==null or Undefined.is_undefined(battle) or battle is Callable and battle==load("res://game/ops/sim/battle.gd").default_battle_runner

func _forget(states: Array) -> void:
	var seen: Array=[]
	for value: Variant in states:
		if not value is Dictionary or value.is_empty() or seen.any(func(old: Dictionary) -> bool: return is_same(old,value)): continue
		seen.append(value); Actors.forget_state_cache(value,options.world)

func _finish(result: Dictionary) -> Dictionary:
	if not result.ok and _owns_state_cache(): _forget([state])
	return result

func _verify(s: Dictionary) -> Dictionary:
	var checked: Dictionary=load("res://game/ops/sim/invariants.gd").check_invariants(s,options.world)
	if not Result.is_ok(checked): return checked
	if not checked.value.is_empty(): return Result.failure("seed=%s day=%s: %s"%[int(options.seed),int(s.clock.day),"; ".join(checked.value)])
	return Result.success(null)

func _execute(cmd: Dictionary) -> Dictionary:
	var cloned:=Clone.clone_value(cmd)
	if not cloned.ok: return cloned
	var record: Dictionary=cloned.value; commands.append(record)
	var owns: bool=_owns_state_cache()
	var opts: Dictionary={"releaseTransientCache":owns}
	var callback_error: Dictionary={"value":null}
	if options.get("battle") is Callable:
		opts["battle"]=func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
			var outcome: Dictionary=options.battle.call(s,ctx,sortie)
			var result: Variant=null
			if outcome.ok and outcome.get("result"):
				var cloned_result:=Clone.clone_value(outcome.result)
				if not cloned_result.ok: callback_error["value"]=cloned_result; return cloned_result
				result=cloned_result.value
			if result!=null:
				for entry: Dictionary in result.units+result.persons:
					for pool: Dictionary in entry.state.pools.values():
						if pool.max==INF: pool["max"]=9007199254740991
			var cloned_sortie:=Clone.clone_value(sortie)
			if not cloned_sortie.ok: callback_error["value"]=cloned_sortie; return cloned_sortie
			var rng:=Clone.clone_value(s.rng)
			if not rng.ok: callback_error["value"]=rng; return rng
			var battle: Dictionary={"sortie":cloned_sortie.value,"outcome":{"ok":true} if outcome.ok else {"ok":false,"error":outcome.error},"rng":rng.value,"effectCounter":s.effectCounter}
			if result!=null: battle["result"]=result
			record["battle"]=battle
			return outcome
	if options.get("onTick") is Callable: opts["onTick"]=options.onTick
	opts["onDay"]=func(s: Dictionary) -> Dictionary:
		var verified:=_verify(s)
		if not Result.is_ok(verified): callback_error["value"]=verified; return verified
		if options.get("onDay") is Callable:
			var output: Variant=options.onDay.call(s)
			if output is Dictionary and output.get("ok")==false: callback_error["value"]=output; return output
		var elapsed: Variant=s.clock.day-first_day
		if elapsed>0 and fmod(elapsed,period)==0 and s.clock.day<=target:
			var row: Dictionary={"month":elapsed/float(period),"day":s.clock.day}
			row.merge(Tick.daily_summary(s,load("res://game/ops/content/start.gd").create_ops_ctx(s,options.db,options.world)),true); summary.append(row)
		return Result.success(null)
	var output: Dictionary=load("res://game/ops/time/commands.gd").apply_command(state,options.db,options.world,cmd,opts)
	if callback_error.value!=null:
		if owns: _forget([state,output.state]); state={}
		return callback_error.value
	var previous: Dictionary=state
	state=output.state
	if owns and not is_same(previous,state): _forget([previous])
	var verified:=_verify(state)
	if not Result.is_ok(verified): return verified
	return Result.success(output.result)

func _prompt() -> Dictionary: return Json.stringify([state.pendingChoices,state.get("pendingEncounter"),state.get("pendingBattle")])

func _run() -> Dictionary:
	var start: String=options.start if options.start.contains("/") else "start/"+options.start
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(options.db,options.world,start,options.seed)
	if not Result.is_ok(created): return created
	state=created.value; first_day=state.clock.day
	var calendar: Dictionary=options.world.require_def("calendar",state.calendar)
	if not Result.is_ok(calendar): return calendar
	period=calendar.value.daysPerMonth; target=first_day+options.months*period
	if not Tick.safe_integer(target): return Result.failure("invalid-months")
	var verified:=_verify(state)
	if not Result.is_ok(verified): return verified
	while (state.clock.day<target or not state.pendingChoices.is_empty() or state.get("pendingEncounter") or state.get("pendingBattle") or state.get("time")) and (options.get("continueAfterEnd",false) or not state.log.any(func(e: Dictionary) -> bool: return e.type=="CampaignEnd")):
		var before_day: Variant=state.clock.day
		var before_prompt:=_prompt()
		if not Result.is_ok(before_prompt): return before_prompt
		var ended: bool=state.log.any(func(e: Dictionary) -> bool: return e.type=="CampaignEnd")
		var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,options.db,options.world); ctx["battleAvailable"]=options.get("battle") is Callable
		var finishing: bool=state.clock.day>=target and state.has("time") and state.pendingChoices.is_empty() and not state.get("pendingEncounter") and not state.get("pendingBattle")
		var cmd: Dictionary
		if finishing: cmd={"v":"wait","days":0}
		else:
			var selected: Variant="idle" if ended else options.policy
			var owns_policy: bool=options.get("stateCacheOwnership","auto")=="runner" or selected is String and options.get("stateCacheOwnership","auto")!="retain"
			var policy_state:=Clone.clone_value(state)
			if not policy_state.ok: return policy_state
			var chosen: Dictionary=selected.call(policy_state.value,ctx) if selected is Callable else load("res://game/ops/sim/policies.gd").call(selected,policy_state.value,ctx)
			if owns_policy: _forget([policy_state.value])
			if not Result.is_ok(chosen): return chosen
			cmd=chosen.value
		var executed:=_execute(cmd)
		if not Result.is_ok(executed): return executed
		var result: Dictionary=executed.value
		if finishing and not result.ok: return Result.failure("day-resume-failed seed=%s day=%s: %s"%[int(options.seed),int(state.clock.day),result.error])
		if not state.pendingChoices.is_empty() or state.get("pendingEncounter") or state.get("pendingBattle"):
			var after_prompt:=_prompt()
			if not Result.is_ok(after_prompt): return after_prompt
			if not result.ok or before_prompt.value==after_prompt.value:
				var encoded:=Json.stringify(cmd)
				if not Result.is_ok(encoded): return encoded
				return Result.failure("policy-stalled seed=%s day=%s command=%s error=%s"%[int(options.seed),int(state.clock.day),encoded.value,"unchanged-prompt" if result.ok else result.error])
			continue
		if state.clock.day==before_day and state.clock.day<target and (options.get("continueAfterEnd",false) or not state.log.any(func(e: Dictionary) -> bool: return e.type=="CampaignEnd")):
			var advanced:=_execute({"v":"wait","days":1})
			if not Result.is_ok(advanced): return advanced
	return Result.success({"state":state,"commands":commands,"summary":summary})
