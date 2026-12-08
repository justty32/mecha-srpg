extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Campaign=preload("res://game/ops/sim/campaign.gd")
const Invariants=preload("res://game/ops/sim/invariants.gd")
const Metrics=preload("res://game/ops/sim/war_metrics.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Save=preload("res://game/ops/sim/save.gd")
const Commands=preload("res://game/ops/time/commands.gd")

static func _state(t: Variant,loaded: Dictionary,seed: int=7) -> Dictionary:
	var initial: Dictionary=load("res://tests/godot/ops/sim/golden_setup.gd").isolated_world(loaded.db,loaded.world,seed)
	t.ok(initial.ok,"campaign original world fixture")
	return initial.value if initial.ok else {}

static func _checked(t: Variant,s: Dictionary,world: Variant=null,label: String="campaign invariants") -> Array:
	var result:=Invariants.check_invariants(s,world)
	t.ok(result.ok,label+" query")
	return result.value if result.ok else ["invariant query failed"]

static func run(t: Variant,which: String) -> bool:
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"campaign cases true content")
	if not loaded.errors.is_empty(): return true
	if which not in ["initial","idle","continue","war","batch","replay","health","cli"]: t.ok(false,"known campaign case "+which); return true
	return load("res://tests/godot/ops/sim/campaign_cases.gd").call("_"+which,t,loaded)

static func _initial(t: Variant,loaded: Dictionary) -> bool:
	var s:=_state(t,loaded)
	if s.is_empty(): return true
	t.eq(_checked(t,s,loaded.world),[],"initial complete invariants clean")
	var original: Dictionary=s.ship.pos.duplicate(true)
	s.ship.pos["map"]="map/missing"
	t.ok(_checked(t,s,loaded.world).any(func(e: String) -> bool: return e.begins_with("missing ship map")),"invariants reject missing ship map")
	s.ship["pos"]=original.duplicate(true)
	var grid: Dictionary=load("res://game/ops/world/grid.gd").grid_of(loaded.world,original.map)
	if not grid.ok: t.ok(false,"initial ship real grid"); return true
	s.ship.pos["cell"]={"x":grid.value.width,"y":0}
	t.ok("ship outside map" in _checked(t,s,loaded.world),"invariants reject ship outside map")
	var hull: Variant=s.ship.hull.cur; s.ship.hull["cur"]=0
	var blocked: Variant=null
	for y in grid.value.height:
		for x in grid.value.width:
			var terrain: Dictionary=load("res://game/ops/world/grid.gd").terrain_at(grid.value,{"x":x,"y":y})
			if not terrain.ok: t.ok(false,"initial ship terrain"); return true
			if terrain.value.groundCost==null: blocked={"x":x,"y":y}; break
		if blocked!=null: break
	t.ok(blocked!=null,"original map has impassable ground")
	if blocked==null: return true
	s.ship.pos["cell"]=blocked
	t.ok("ship on impassable cell" in _checked(t,s,loaded.world),"destroyed ship cannot occupy sea")
	s.ship["pos"]=original; s.ship.hull["cur"]=hull
	t.eq(_checked(t,s,loaded.world),[],"restored ship invariant clean")
	var copied_bad: Dictionary=Clone.clone_value(s)
	t.ok(copied_bad.ok,"full graph fixture clone bad")
	if not copied_bad.ok: return true
	var bad: Dictionary=copied_bad.value
	for faction: Dictionary in bad.factions.values():
		if faction.get("rnd")!=null: faction.rnd["points"]=-1; break
	bad.relations.values()[0]["value"]=101; bad.models.values()[0]["def"]="missing-model"
	var errors:=_checked(t,bad,loaded.world)
	for prefix: String in ["rnd points","relation out of range","missing model def"]: t.ok(errors.any(func(e: String) -> bool: return e.begins_with(prefix)),"war invariant negative "+prefix)
	var copied_exceeded: Dictionary=Clone.clone_value(s)
	t.ok(copied_exceeded.ok,"full graph fixture clone exceeded")
	if not copied_exceeded.ok: return true
	var exceeded: Dictionary=copied_exceeded.value
	for relation: Dictionary in exceeded.relations.values(): relation["state"]="war"
	t.ok("war ratio > 30%" in Metrics.update_war_metrics(Metrics.initial_war_metrics(s),exceeded).errors,"war metric catches ratio over 30 percent")
	s.ledger.balances["cash"]+=1
	s.restraint.beasts["missing"]={"mech":"missing","kind":"live","wear":0,"vitality":100,"bond":{}}
	s.roster.mastery["bad"]={"node":2}
	errors=_checked(t,s)
	for fragment: String in ["balance mismatch","missing beast","mastery"]: t.ok(errors.any(func(e: String) -> bool: return e.contains(fragment)),"campaign negative checker "+fragment)
	return true

static func _idle(t: Variant,loaded: Dictionary) -> bool:
	for seed in [7,1]:
		var observed: Array=[]
		# These callbacks retain only numeric observations and fresh command data.
		var opts: Dictionary={"db":loaded.db,"world":loaded.world,"start":"default","seed":seed,"months":12,"policy":"idle","stateCacheOwnership":"runner","onDay":func(s: Dictionary) -> Dictionary:
			observed.append(s.clock.day)
			var errors:=Invariants.check_invariants(s)
			if not errors.ok: return errors
			return Result.success(null) if errors.value.is_empty() else Result.failure("daily invariants: "+str(errors.value))}
		if seed==1:
			opts["policy"]=func(s: Dictionary,ctx: Dictionary) -> Dictionary:
				var chosen: Dictionary=load("res://game/ops/sim/policies.gd").idle(s,ctx)
				if chosen.ok and chosen.value.v=="wait": chosen.value["days"]=maxi(1,336-int(s.clock.day))
				return chosen
		var run:=Campaign.run_campaign(opts)
		t.ok(run.ok,"idle twelve months normal versus long wait "+str(seed))
		if not run.ok: continue
		var state: Dictionary=run.value.state
		var ends: Array=state.log.filter(func(e: Dictionary) -> bool: return e.type=="CampaignEnd")
		t.eq(ends.size(),1,"idle exactly one campaign end "+str(seed))
		if ends.size()!=1: continue
		var end_day: Variant=ends[0].day
		t.eq(ends[0].payload.reason,"no-pilots","idle no pilot end "+str(seed))
		t.ok(end_day>0 and end_day<336,"idle stops before full twelve months "+str(seed))
		t.eq(state.clock.day,end_day,"idle stops on campaign end day "+str(seed))
		t.eq(observed[-1],end_day,"last callback is end day "+str(seed))
		t.ok(observed.all(func(day: Variant) -> bool: return day<=end_day),"no callbacks after end "+str(seed))
		t.ok(state.log.all(func(e: Dictionary) -> bool: return e.day<=end_day),"no events after end "+str(seed))
		t.eq(state.pendingTicks,0,"idle pending ticks drained "+str(seed))
		t.eq(state.log[-1].type,"DaySummary","end day finishes summary "+str(seed))
		t.eq(state.log[-1].day,end_day,"end summary day "+str(seed))
		if seed==7: t.eq(observed.size(),end_day,"each completed day observed"); t.eq(run.value.summary.size(),int(floorf(observed.size()/28.0)),"complete monthly summary count")
	return true

static func _continue(t: Variant,loaded: Dictionary) -> bool:
	var observed: Dictionary={"afterEnd":0}
	# The policy records a count, never a state/ctx reference.
	var run:=Campaign.run_campaign({"db":loaded.db,"world":loaded.world,"start":"default","seed":1,"months":12,"continueAfterEnd":true,"stateCacheOwnership":"runner","policy":func(s: Dictionary,ctx: Dictionary) -> Dictionary:
		if s.log.any(func(e: Dictionary) -> bool: return e.type=="CampaignEnd"): observed["afterEnd"]+=1
		return load("res://game/ops/sim/policies.gd").idle(s,ctx)})
	t.ok(run.ok,"continue after campaign end")
	if not run.ok: return true
	t.eq(run.value.state.clock.day,336,"continued world reaches twelve months")
	t.eq(observed.afterEnd,0,"original policy never acts after end")
	var ends: Array=run.value.state.log.filter(func(e: Dictionary) -> bool: return e.type=="CampaignEnd")
	t.eq(ends.size(),1,"continued world has one campaign end")
	t.ok(ends.size()==1 and ends[0].payload.reason=="no-pilots","continued world end reason")
	t.ok(run.value.state.log.any(func(e: Dictionary) -> bool: return e.type=="DaySummary" and e.day>90),"world continues after end")
	return true

static func _war(t: Variant,loaded: Dictionary) -> bool:
	return load("res://tests/godot/ops/sim/war_campaign_cases.gd").run(t,loaded)

static func _batch(t: Variant,loaded: Dictionary) -> bool:
	return load("res://tests/godot/ops/sim/war_campaign_cases.gd").batch(t,loaded)

static func _replay(t: Variant,loaded: Dictionary) -> bool:
	return load("res://tests/godot/ops/sim/war_campaign_cases.gd").replay_recorded(t,loaded)

static func _health(t: Variant,_loaded: Dictionary) -> bool:
	var health: Script=load("res://game/ops/sim/health.gd")
	var first: Dictionary=health.measure_health("greedy",2,12)
	t.ok(first.ok,"health real twelve month source campaign")
	if first.ok:
		t.eq(health.health_failures(first.value),[],"health exact source gates")
		var zero: Dictionary=first.value.duplicate(); zero["encounters"]=0
		t.ok(not health.health_failures(zero).is_empty(),"health zero encounter negative control")
		for example: Array in [
			[{"blight12":first.value.land*0.15},"blight12>=15%"],
			[{"actorsMin":39},"actors-outside-40..200"],
			[{"encounters":first.value.sailingDays},"encounters-outside-0.1..0.4"],
			[{"encounters":2},"greedy-encounters<3"],
			[{"sailingDays":0,"encounters":0},"encounters-outside-0.1..0.4"],
			[{"maxEncounters":3},"daily-encounters>2"],
			[{"months":24,"cashLast":0},"cash24<=0"],
			[{"months":24,"endDay":1},"ended-before-month24"]]:
			var bad: Dictionary=first.value.duplicate(); bad.merge(example[0],true)
			t.ok(example[1] in health.health_failures(bad),"source health exact negative gate "+example[1])
		var idle: Dictionary=first.value.duplicate(); idle.merge({"policy":"idle","sailingDays":0,"encounters":0},true)
		t.eq(health.health_failures(idle),[],"source idle permits zero sailing and encounters")
	return true

static func _cli(t: Variant,_loaded: Dictionary) -> bool:
	t.eq(load("res://game/ops/sim/cli.gd").main(["--policy","idle","--seed","7","--months","1"]),{"ok":true,"value":0},"CLI idle one month exits zero")
	return true
