extends RefCounted
const Result=preload("res://game/core/result.gd")
const Json=preload("res://game/core/js_json.gd")
const Format=preload("res://game/ops/text/format.gd")
const Metrics=preload("res://game/ops/sim/war_metrics.gd")

static func _finish_owned(result: Dictionary,state: Dictionary,world: Variant) -> Dictionary:
	load("res://game/ops/world/actors.gd").forget_state_cache(state,world)
	return result

static func _number(value: String) -> float:
	return preload("res://game/core/number_text.gd").number(value)

static func _json_print(prefix: String,value: Variant) -> Dictionary:
	var encoded:=Json.stringify(value)
	if not Result.is_ok(encoded): return encoded
	print(prefix+encoded.value)
	return Result.success(null)

static func _merc_statistics(result: Dictionary) -> Dictionary:
	var events: Array=result.state.log
	var joins: Array=events.filter(func(e: Dictionary) -> bool: return e.type=="ContractAccepted" and e.payload.get("kind")=="join")
	var battles: Array=events.filter(func(e: Dictionary) -> bool: return e.type=="BattleResolved" and bool(e.payload.get("operation")))
	var pay: float=0
	for entry: Dictionary in result.state.ledger.entries:
		if entry.reason=="join-pay": pay+=entry.delta
	var printed:=_json_print("merc統計 ",{"joins":joins.size(),"wins":battles.filter(func(e: Dictionary) -> bool: return e.payload.get("winner") in ["player","ally"]).size(),"losses":battles.filter(func(e: Dictionary) -> bool: return not e.payload.get("winner") in ["player","ally"]).size(),"pay":pay})
	if not Result.is_ok(printed): return printed
	for accepted: Dictionary in joins:
		var contract: Variant=accepted.payload.contract
		var operation: Variant=accepted.payload.operation
		var sequence: Array=events.filter(func(e: Dictionary) -> bool: return is_same(e,accepted) or e.type=="BattleResolved" and e.payload.get("contract")==contract or e.type in ["OperationResolved","OperationFailed","OperationAborted"] and e.payload.get("operation")==operation or e.type=="AllySupplied" and e.payload.get("contract")==contract and e.payload.get("reason") in ["settlement","departure"] or e.type=="JoinSettled" and e.payload.get("contract")==contract)
		var refs: Dictionary={}
		for event: Dictionary in sequence:
			if event.type in ["OperationResolved","AllySupplied"]: refs["event-%s"%int(event.seq)]=true
		var rows: Array=[]
		for event: Dictionary in sequence:
			var row: Dictionary={"day":event.day,"type":event.type}; row.merge(event.payload,true); rows.append(row)
		printed=_json_print("join事件 ",{"contract":contract,"operation":operation,"sequence":rows,"ledger":result.state.ledger.entries.filter(func(e: Dictionary) -> bool: return e.reason=="join-pay" and bool(e.get("ref")) and refs.has(e.ref))})
		if not Result.is_ok(printed): return printed
	return Result.success(null)

static func main(args: Array) -> Dictionary:
	var start: String="default"
	var months: Variant=12
	var seed: Variant=7
	var policy: String="greedy"
	var no_battle:=false
	var continue_after_end:=false
	var i:=0
	while i<args.size():
		var key: String=args[i]; i+=1
		if key=="--no-battle": no_battle=true; continue
		if key=="--continue-after-end": continue_after_end=true; continue
		var value: Variant=args[i] if i<args.size() else null; i+=1
		if value==null or value.begins_with("--"): return Result.failure("missing value: "+key)
		match key:
			"--start": start=value
			"--months": months=_number(value)
			"--seed": seed=_number(value)
			"--policy":
				if not value in ["idle","greedy","random","merc"]: return Result.failure("unknown policy: "+value)
				policy=value
			_: return Result.failure("unknown option: "+key)
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	if not loaded.errors.is_empty():
		var encoded:=Json.stringify(loaded.errors)
		return Result.failure(encoded.value) if Result.is_ok(encoded) else encoded
	var start_id: String=start if start.contains("/") else "start/"+start
	var definition: Dictionary=loaded.world.require_def("start",start_id)
	if not Result.is_ok(definition): return definition
	var first_day: Variant=definition.value.day
	var initial: Dictionary=load("res://game/ops/content/start.gd").new_campaign(loaded.db,loaded.world,start_id,seed)
	if not Result.is_ok(initial): return initial
	var data: Dictionary={"metrics":Metrics.initial_war_metrics(initial.value),"minActors":INF,"maxActors":0,"maxEncounters":0,"maxTickMs":0,"tickMs":0,"ticks":0}
	load("res://game/ops/world/actors.gd").forget_state_cache(initial.value,loaded.world)
	var calendar: Dictionary=loaded.world.require_def("calendar",definition.value.get("calendar",loaded.world.all("calendar")[0].id))
	if not Result.is_ok(calendar): return calendar
	var idle_target: Variant=first_day+months*calendar.value.daysPerMonth
	var selected: Variant=policy
	if policy=="idle":
		selected=func(s: Dictionary,ctx: Dictionary) -> Dictionary:
			var chosen: Dictionary=load("res://game/ops/sim/policies.gd").idle(s,ctx)
			if not Result.is_ok(chosen): return chosen
			return Result.success({"v":"wait","days":maxf(1,idle_target-s.clock.day)}) if chosen.value.v=="wait" else chosen
	var opts: Dictionary={"db":loaded.db,"world":loaded.world,"start":start,"months":months,"seed":seed,"policy":selected,"continueAfterEnd":continue_after_end,"stateCacheOwnership":"runner","onTick":func(ms: Variant) -> void:
		data["ticks"]+=1; data["tickMs"]+=ms; data["maxTickMs"]=maxf(data.maxTickMs,ms),"onDay":func(s: Dictionary) -> Dictionary:
		var errors: Dictionary=load("res://game/ops/sim/invariants.gd").check_invariants(s,loaded.world)
		if not Result.is_ok(errors): return errors
		if not errors.value.is_empty(): return Result.failure("day=%s: %s"%[int(s.clock.day),"; ".join(errors.value)])
		data["metrics"]=Metrics.update_war_metrics(data.metrics,s)
		data["minActors"]=minf(data.minActors,s.actors.size()); data["maxActors"]=maxf(data.maxActors,s.actors.size())
		data["maxEncounters"]=maxf(data.maxEncounters,s.log.filter(func(e: Dictionary) -> bool: return e.day==s.clock.day and e.type=="EncounterOffered").size())
		var cal: Dictionary=loaded.world.require_def("calendar",s.calendar)
		if not Result.is_ok(cal): return cal
		var elapsed: Variant=s.clock.day-first_day
		if elapsed>0 and fmod(elapsed,cal.value.daysPerMonth)==0:
			var row: Dictionary=load("res://game/ops/time/tick.gd").daily_summary(s,load("res://game/ops/content/start.gd").create_ops_ctx(s,loaded.db,loaded.world))
			row["month"]=elapsed/float(cal.value.daysPerMonth); row["day"]=s.clock.day
			var fields: Array=[row.month,row.day,row.cash,row.debt,row.persons,row.beasts,row.blighted,row.rifts,row.actors,row.encounters,data.metrics.operations,data.metrics.war,data.metrics.allied,data.metrics.released,data.metrics.joins]
			print("蝕月 %s day=%s cash=%s debt=%s 人數=%s 拘束艙生物機甲數=%s 蝕格數=%s 裂縫數=%s 行動者=%s 累計遭遇=%s 作戰=%s war=%s allied=%s 釋出=%s join=%s"%fields.map(func(value: Variant) -> String: return Format.number_string(value)))
		return Result.success(null)}
	if not no_battle: opts["battle"]=load("res://game/ops/sim/battle.gd").default_battle_runner
	var campaign: Dictionary=load("res://game/ops/sim/campaign.gd").run_campaign(opts)
	if not Result.is_ok(campaign): return campaign
	var result: Dictionary=campaign.value
	var end: Variant=null
	for event: Dictionary in result.state.log:
		if event.type=="CampaignEnd": end=event; break
	if result.summary.size()!=months:
		if end==null: return _finish_owned(Result.failure("campaign-ended-early: requested=%s completed=%s day=%s"%[Format.number_string(months),result.summary.size(),Format.number_string(result.state.clock.day)]),result.state,loaded.world)
		print("終局 day=%s reason=%s 完成蝕月=%s/%s（加 --continue-after-end 讓世界跑滿）"%[Format.number_string(end.day),end.payload.get("reason",""),result.summary.size(),Format.number_string(months)])
	if policy=="merc":
		var merc:=_merc_statistics(result)
		if not Result.is_ok(merc): return _finish_owned(merc,result.state,loaded.world)
	var printed:=_json_print("war統計 ",Metrics.war_statistics(data.metrics,result.state.log))
	if not Result.is_ok(printed): return _finish_owned(printed,result.state,loaded.world)
	var active_days: float=maxf(1,(end.day if end!=null else result.state.clock.day)-first_day)
	var encounters: int=result.state.log.filter(func(e: Dictionary) -> bool: return e.type=="EncounterOffered" and (end==null or e.seq<end.seq)).size()
	printed=_json_print("actor統計 ",{"minActors":data.minActors,"maxActors":data.maxActors,"encounters":encounters,"activeDays":active_days,"endDay":end.day if end!=null else null,"encountersPerDay":encounters/active_days,"maxEncounters":data.maxEncounters,"maxTickMs":data.maxTickMs,"meanTickMs":data.tickMs/maxf(1,data.ticks)})
	if not Result.is_ok(printed): return _finish_owned(printed,result.state,loaded.world)
	print("OK")
	return _finish_owned(Result.success(0),result.state,loaded.world)
