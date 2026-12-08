extends RefCounted
const Result=preload("res://game/core/result.gd")
const Campaign=preload("res://game/ops/sim/campaign.gd")
const Invariants=preload("res://game/ops/sim/invariants.gd")
const Metrics=preload("res://game/ops/sim/war_metrics.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Save=preload("res://game/ops/sim/save.gd")
const Commands=preload("res://game/ops/time/commands.gd")

static func _fixed(s: Dictionary,ctx: Dictionary,sortie: Dictionary,include_result: bool=false) -> Dictionary:
	var result: Dictionary={"winner":"player","reason":"eliminate","rounds":3,"units":[],"persons":[],"loot":[],"log":{"events":0,"hash":"war-test-fixed"}}
	var applied: Dictionary=load("res://game/ops/sortie/run.gd").apply_sortie_result(s,ctx,sortie,result)
	if not applied.ok: return applied
	return {"ok":true,"result":result} if include_result else {"ok":true}

static func run(t: Variant,loaded: Dictionary) -> bool:
	var counts: Dictionary={"relation":0,"rnd":0}
	for policy: String in ["idle","random","merc"]:
		for seed in [1,7]:
			var initial: Dictionary=load("res://tests/godot/ops/sim/golden_setup.gd").isolated_world(loaded.db,loaded.world,seed)
			t.ok(initial.ok,"war source initial fixture")
			if not initial.ok: return true
			var holder: Dictionary={"metrics":Metrics.initial_war_metrics(initial.value)}
			# Metrics keep numbers/error strings; _fixed retains no input root/ctx.
			var result:=Campaign.run_campaign({"db":loaded.db,"world":loaded.world,"start":"default","seed":seed,"months":4,"policy":policy,"continueAfterEnd":true,"stateCacheOwnership":"runner","battle":func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary: return _fixed(s,ctx,sortie),"onDay":func(s: Dictionary) -> Dictionary:
				if int(s.clock.day)%7==0:
					var checked:=Invariants.check_invariants(s,loaded.world)
					if not checked.ok: return checked
					if not checked.value.is_empty(): return Result.failure("war weekly invariant: "+str(checked.value))
				holder["metrics"]=Metrics.update_war_metrics(holder.metrics,s)
				return Result.success(null)})
			var label: String="%s/%s"%[policy,seed]
			t.ok(result.ok,"war four month campaign "+label)
			if not result.ok: continue
			t.eq(result.value.summary.size(),4,"war four complete summaries "+label)
			t.eq(Invariants.check_invariants(result.value.state,loaded.world),{"ok":true,"value":[]},"war final invariants "+label)
			t.eq(holder.metrics.errors,[],"war complete metric trajectory "+label)
			var relations: Array=result.value.state.log.filter(func(e: Dictionary) -> bool: return e.type=="RelationChanged")
			t.ok(relations.all(func(e: Dictionary) -> bool: return e.payload.stage==2),"relations only second daily stage "+label)
			var rnd: Array=result.value.state.log.filter(func(e: Dictionary) -> bool: return e.type=="ModelReleased")
			t.ok(rnd.all(func(e: Dictionary) -> bool: return int(e.day)%28==0),"research only month first day "+label)
			counts["relation"]+=relations.size(); counts["rnd"]+=rnd.size()
	t.ok(counts.relation>0,"war source campaigns observed diplomacy changes")
	t.ok(counts.rnd>0,"war source campaigns observed model releases")
	return true

static func _settle(input: Dictionary,loaded: Dictionary) -> Dictionary:
	var state: Dictionary=input
	for guard in 512:
		if state.pendingChoices.is_empty() and not state.get("pendingEncounter"): return Result.success(state)
		var encounter: Dictionary=state.get("pendingEncounter",{})
		var actor: Variant=state.actors.get(encounter.get("actor",""))
		var output:=Commands.apply_command(state,loaded.db,loaded.world,{"v":"choose","choice":3 if actor!=null and actor.kind!="swarm" else 1})
		if not output.result.ok: return output.result
		state=output.state
	return Result.failure("war source settle exceeded guard")

static func batch(t: Variant,loaded: Dictionary) -> bool:
	var initial: Dictionary=load("res://tests/godot/ops/sim/golden_setup.gd").isolated_world(loaded.db,loaded.world,3)
	t.ok(initial.ok,"war batch seed three source fixture")
	if not initial.ok: return true
	var output:=Commands.apply_command(initial.value,loaded.db,loaded.world,{"v":"wait","days":7})
	t.ok(output.result.ok,"war seven day wait accepted")
	if not output.result.ok: return true
	var batch_state:=_settle(output.state,loaded)
	t.ok(batch_state.ok,"war seven day batch settles")
	if not batch_state.ok: return true
	var single: Dictionary=initial.value
	for i in 7:
		output=Commands.apply_command(single,loaded.db,loaded.world,{"v":"wait","days":1})
		t.ok(output.result.ok,"war single day wait "+str(i))
		if not output.result.ok: return true
		var settled:=_settle(output.state,loaded)
		t.ok(settled.ok,"war single day settles "+str(i))
		if not settled.ok: return true
		single=settled.value
	var pattern:=RegEx.create_from_string("Operation|Relation|Treaty")
	var selected: Callable=func(e: Dictionary) -> bool: return pattern.search(e.type)!=null
	Compare.compare(t,batch_state.value.log.filter(selected),single.log.filter(selected),"war batch and singles exact diplomacy events")
	Compare.compare(t,batch_state.value,single,"war batch and singles complete state")
	t.eq(Save.campaign_hash(batch_state.value),Save.campaign_hash(single),"war batch and singles full hash")
	return true

static func replay_recorded(t: Variant,loaded: Dictionary) -> bool:
	# _fixed returns an independent result record with empty entity arrays.
	var result:=Campaign.run_campaign({"db":loaded.db,"world":loaded.world,"start":"default","seed":7,"months":4,"policy":"merc","continueAfterEnd":true,"stateCacheOwnership":"runner","battle":func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary: return _fixed(s,ctx,sortie,true)})
	t.ok(result.ok,"war merc recorded four month source campaign")
	if not result.ok: return true
	var state: Dictionary=result.value.state
	t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="OperationEngaged"),"war replay includes operation engagement")
	t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="ContractAccepted" and e.payload.get("kind")=="join"),"war replay includes accepted join")
	t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="BattleResolved" and bool(e.payload.get("operation"))),"war replay includes operation battle")
	t.ok(result.value.commands.any(func(c: Dictionary) -> bool: return c.has("battle")),"war replay has recorded battle result")
	var observed: Dictionary={"battle":0}
	var restored: Dictionary=load("res://game/ops/sim/replay.gd").replay_campaign(loaded.db,loaded.world,"default",7,result.value.commands,func(_s: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		observed["battle"]+=1; return Result.failure("battle reran"))
	t.ok(restored.ok,"war operation battle replays")
	t.eq(observed.battle,0,"war recorded replay never calls runner")
	if restored.ok:
		Compare.compare(t,restored.value,state,"war replay bit-exact complete state")
		t.eq(Save.campaign_hash(restored.value),Save.campaign_hash(state),"war replay source full hash")
	return true
