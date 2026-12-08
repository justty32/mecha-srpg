extends RefCounted
const JsValue = preload("res://game/core/js_value.gd")
const Result=preload("res://game/core/result.gd")
const Fixed=preload("res://game/ops/text/fixed_number.gd")
const Format=preload("res://game/ops/text/format.gd")

static func measure_health(policy: String,seed: Variant,months: Variant=12,on_month: Variant=null) -> Dictionary:
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	if not loaded.errors.is_empty():
		var encoded: Dictionary=preload("res://game/core/js_json.gd").stringify(loaded.errors)
		return Result.failure(encoded.value) if Result.is_ok(encoded) else encoded
	var initial: Dictionary=load("res://game/ops/content/start.gd").new_campaign(loaded.db,loaded.world,"start/default",seed)
	if not Result.is_ok(initial): return initial
	var first_day: Variant=initial.value.clock.day
	var calendar: Dictionary=loaded.world.require_def("calendar",initial.value.calendar)
	if not Result.is_ok(calendar):
		load("res://game/ops/world/actors.gd").forget_state_cache(initial.value,loaded.world)
		return calendar
	var period: Variant=calendar.value.daysPerMonth
	var map_def: Dictionary=loaded.world.require_def("map","map/longland")
	if not Result.is_ok(map_def):
		load("res://game/ops/world/actors.gd").forget_state_cache(initial.value,loaded.world)
		return map_def
	var map: String=map_def.value.id
	var grid: Dictionary=load("res://game/ops/world/grid.gd").grid_of(loaded.world,map)
	if not Result.is_ok(grid):
		load("res://game/ops/world/actors.gd").forget_state_cache(initial.value,loaded.world)
		return grid
	var previous: Dictionary={"blight":initial.value.maps[map].blight.size()}
	var sailing: Dictionary={}
	var row: Dictionary={"policy":policy,"seed":seed,"months":months,"endDay":null,"days":0,"land":grid.value.land,"blight12":0,"blightFinal":previous.blight,"maxGrowth12":0,"maxGrowthYear2":0,"actorsMin":initial.value.actors.size(),"actorsMax":initial.value.actors.size(),"encounters":0,"sailingDays":0,"maxEncounters":0,"cashFirst":initial.value.ledger.balances.cash,"cashLast":0,"cashYear2Mean":0,"monthly":[]}
	load("res://game/ops/world/actors.gd").forget_state_cache(initial.value,loaded.world)
	var campaign: Dictionary=load("res://game/ops/sim/campaign.gd").run_campaign({"db":loaded.db,"world":loaded.world,"start":"default","seed":seed,"months":months,"policy":policy,"battle":load("res://game/ops/sim/battle.gd").default_battle_runner,"continueAfterEnd":true,"stateCacheOwnership":"retain" if on_month is Callable else "runner","onDay":func(s: Dictionary) -> Dictionary:
		var elapsed: Variant=s.clock.day-first_day
		if elapsed<=12*period and s.flags.get("shipMovedDay")==s.clock.day and not s.log.any(func(e: Dictionary) -> bool: return e.type=="CampaignEnd" and e.day<s.clock.day): sailing[s.clock.day]=true
		if elapsed<=12*period: row["actorsMin"]=mini(row.actorsMin,s.actors.size()); row["actorsMax"]=maxi(row.actorsMax,s.actors.size())
		if elapsed>0 and fmod(elapsed,period)==0 and elapsed<=months*period:
			var month: float=elapsed/float(period)
			var blight: int=s.maps[map].blight.size()
			row.monthly.append({"month":month,"blight":blight,"cash":s.ledger.balances.cash})
			if on_month is Callable:
				var callback: Variant=on_month.call(row.monthly[-1],s)
				if callback is Dictionary and callback.get("ok")==false: return callback
			if month<=12: row["maxGrowth12"]=maxf(row.maxGrowth12,blight-previous.blight)
			else: row["maxGrowthYear2"]=maxf(row.maxGrowthYear2,blight-previous.blight)
			if month==12: row["blight12"]=blight
			previous["blight"]=blight; row["blightFinal"]=blight
		return Result.success(null)})
	if not Result.is_ok(campaign): return campaign
	var state: Dictionary=campaign.value.state
	var end: Variant=null
	for event: Dictionary in state.log:
		if event.type=="CampaignEnd": end=event; break
	row["endDay"]=end.day if end!=null else null; row["days"]=state.clock.day-first_day; row["sailingDays"]=sailing.size()
	var daily: Dictionary={}
	var encounters:=0
	for event: Dictionary in state.log:
		if event.type=="EncounterOffered" and event.day<=first_day+12*period and (end==null or event.seq<end.seq): encounters+=1; daily[event.day]=daily.get(event.day,0)+1
	row["encounters"]=encounters
	for count: Variant in daily.values(): row["maxEncounters"]=maxf(row.maxEncounters,count)
	row["cashLast"]=state.ledger.balances.cash
	row["cashYear2Mean"]=(row.monthly[23].cash-row.monthly[11].cash)/12.0 if months==24 else 0
	if not on_month is Callable: load("res://game/ops/world/actors.gd").forget_state_cache(state,loaded.world)
	return Result.success(row)

static func health_failures(row: Dictionary) -> Array:
	var failures: Array=[]
	for pair: Array in [[row.monthly.size()!=row.months,"incomplete-months"],[float(row.blight12)/row.land>=0.15,"blight12>=15%"],[float(row.maxGrowth12)/row.land>=0.03,"growth1..12>=3%"],[row.actorsMin<40 or row.actorsMax>200,"actors-outside-40..200"]]:
		if pair[0]: failures.append(pair[1])
	var rate: float=float(row.encounters)/row.sailingDays if row.sailingDays else 0
	if row.policy!="idle" and (rate<0.1 or rate>0.4): failures.append("encounters-outside-0.1..0.4")
	if row.policy=="greedy" and row.encounters<3: failures.append("greedy-encounters<3")
	if row.maxEncounters>2: failures.append("daily-encounters>2")
	if row.months==24 and row.policy=="greedy":
		if row.endDay!=null and row.endDay<row.days: failures.append("ended-before-month24")
		if row.cashLast<=0: failures.append("cash24<=0")
		if float(row.blightFinal)/row.land>=0.25: failures.append("blight24>=25%")
		if float(row.maxGrowthYear2)/row.land>=0.03: failures.append("growth13..24>=3%")
	return failures

static func format_health(row: Dictionary) -> String:
	var failures:=health_failures(row)
	var pct: Callable=func(n: Variant) -> String: return Fixed.fixed(100.0*n/row.land,2)+"%"
	var out: String="%s seed=%s months=%s end=%s"%[row.policy,Format.number_string(row.seed),Format.number_string(row.months),Format.number_string(row.endDay) if row.endDay!=null else "none"]
	out+=" blight12="+pct.call(row.blight12)+(" blight24="+pct.call(row.blightFinal) if row.months==24 else "")
	out+=" maxGrowth12="+pct.call(row.maxGrowth12)+" maxGrowth13..24="+pct.call(row.maxGrowthYear2)
	out+=" actors=%s..%s encounters=%s/%s=%s/sailing-day maxDaily=%s"%[Format.number_string(row.actorsMin),Format.number_string(row.actorsMax),Format.number_string(row.encounters),Format.number_string(row.sailingDays),Fixed.fixed(float(row.encounters)/row.sailingDays if row.sailingDays else 0,4),Format.number_string(row.maxEncounters)]
	out+=" cash=%s->%s cashMean13..24=%s %s"%[Fixed.fixed(row.cashFirst,2),Fixed.fixed(row.cashLast,2),Fixed.fixed(row.cashYear2Mean,2),"FAIL ("+",".join(failures)+")" if not failures.is_empty() else "PASS"]
	return out

static func main(args: Array) -> Dictionary:
	var months:=12
	var selected: Array=["idle","greedy","random"]
	var seeds: Array=[1,2,3]
	for i in range(0,args.size(),2):
		var key: String=args[i]
		var value: Variant=args[i+1] if i+1<args.size() else null
		var number: float=preload("res://game/core/number_text.gd").number(value) if value is String else NAN
		if key=="--months" and JsValue.includes([12,24],number): months=int(number)
		elif key=="--policy" and value in ["idle","greedy","random"]: selected=[value]
		elif key=="--seed" and JsValue.includes([1,2,3],number): seeds=[int(number)]
		else: return Result.failure("invalid option: %s %s"%[key,value if value!=null else "undefined"])
	var all_ok:=true
	for policy: String in selected:
		for seed: Variant in seeds:
			var row:=measure_health(policy,seed,months)
			if not Result.is_ok(row): return row
			print(format_health(row.value)); all_ok=all_ok and health_failures(row.value).is_empty()
	return Result.success(0 if all_ok else 1)
