extends RefCounted
const Result=preload("res://game/core/result.gd")
const Files=preload("res://game/platform/content_files.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Setup=preload("res://tests/godot/ops/sim/golden_setup.gd")
const Save=preload("res://game/ops/sim/save.gd")
const Commands=preload("res://game/ops/time/commands.gd")
const Actors=preload("res://game/ops/world/actors.gd")
const WAR_ONLY: Array=["OperationStarted","OperationEngaged","OperationResolved","RiftPhase","ShellSeized","LineageOpened","ModelReleased","ContractAccepted","ContractCancelled","Arrived","BattleResolved","JoinSettled","Betrayed","MechLoaned","TechLeaked"]

static func _contains_order(log: Array,steps: Array) -> bool:
	var next:=0
	for event: Dictionary in log:
		if not event.type in WAR_ONLY or next>=steps.size(): continue
		var step: Dictionary=steps[next]
		if event.type==step.type and (not step.get("field") or str(event.payload.get(step.field))==step.value): next+=1
	return next==steps.size()

static func _market(db: Variant,world: Variant,state: Dictionary,model: String) -> Dictionary:
	var market: Dictionary=world.require_def("market","market/war-armory")
	if not Result.is_ok(market): return market
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,db,world)
	var listings: Dictionary=load("res://game/ops/world/market.gd").market_listings(state,ctx,market.value)
	return Result.success(listings.value.any(func(l: Dictionary) -> bool: return l.item.get("model")==model)) if Result.is_ok(listings) else listings

static func apply_owned(state: Dictionary,db: Variant,world: Variant,command: Dictionary) -> Dictionary:
	# This golden driver discards its previous root and has no custom callbacks.
	# Public apply_command itself continues to preserve every caller input.
	var output:=Commands.apply_command(state,db,world,command,{"releaseTransientCache":true})
	if not is_same(state,output.state): Actors.forget_state_cache(state,world)
	return output

static func run(t: Variant,name: String="all") -> bool:
	var fixtures:=Files.read_json("res://tests/godot/oracles/ops/integration/sim/goldens.json")
	t.ok(fixtures.ok,"seven original campaign golden fixtures")
	if not fixtures.ok: return true
	t.eq(fixtures.value.cases.size(),6,"six command campaign goldens")
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"campaign golden formal base")
	if not loaded.errors.is_empty(): return true
	if name in ["all","grid-actors"]:
		if _grid(t,loaded,fixtures.value.gridActors)!=true: return false
	for key: String in fixtures.value.cases:
		if not name in ["all",key]: continue
		print("OPS_GOLDEN "+key)
		var fixture: Dictionary=fixtures.value.cases[key]
		var input: Dictionary=fixture.input
		var state: Dictionary
		if input.has("setup"):
			var created:=Setup.setup_state(loaded.db,loaded.world,input)
			t.ok(created.ok,"golden setup "+key)
			if not created.ok: continue
			state=created.value
			for command: Dictionary in input.commands:
				var output:=apply_owned(state,loaded.db,loaded.world,command)
				t.ok(output.result.ok,"golden command "+key+" "+str(command))
				state=output.state
				if input.setup.get("loan") and command.v=="trade":
					t.eq(state.factions[input.setup.loan.issuer].rep,-15,"loan trade reputation")
					var available:=_market(loaded.db,loaded.world,state,input.setup.loan.model)
					t.ok(available.ok,"loan trade listing query")
					if available.ok: t.eq(available.value,false,"restricted loan withheld before leak")
		else:
			var replayed: Dictionary=load("res://game/ops/sim/replay.gd").replay_campaign(loaded.db,loaded.world,input.start,input.seed,input.commands)
			t.ok(replayed.ok,"golden replay "+key)
			if not replayed.ok: continue
			state=replayed.value
		t.ok(_contains_order(state.log,fixture.sequence),"original event subsequence "+key)
		if key=="ops-merc-join":
			t.ok(state.contracts.get("contract-261",{}).get("merc",{}).get("attachedLoss",0)>0,"join attached loss")
			t.ok(state.ledger.entries.any(func(e: Dictionary) -> bool: return e.reason=="join-pay" and bool(e.get("ref"))),"join pay has source")
		if key=="ops-betrayal":
			t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="ReputationChanged" and e.payload.get("reason")=="player-betray" and e.payload.get("delta")==-40),"betrayal reputation -40")
			t.ok(state.flags.get("blacklist:base:faction-ops/residual-league",0)>state.clock.day,"betrayal blacklist")
		if key=="ops-leak":
			var loan: Dictionary=input.setup.loan
			t.eq(state.factions[loan.issuer].rep,-15,"leak reputation")
			t.ok(not loan.id in state.inventory.mechs and not state.mechs.has(loan.id),"leaked loan removed")
			t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="TechLeaked" and e.payload.get("model")==loan.model and e.payload.get("by")=="player"),"player leaked model")
			t.eq(state.clock.phase,"neap","leak restock at neap")
			var available:=_market(loaded.db,loaded.world,state,loan.model)
			t.ok(available.ok,"leaked model query")
			if available.ok: t.eq(available.value,true,"leaked model now available")
		var hash:=Save.campaign_hash(state.log)
		t.ok(hash.ok,"golden log canonical "+key)
		if hash.ok: Compare.compare(t,{"logHash":hash.value,"events":state.log.size(),"day":state.clock.day},fixture.expected,"original exact golden "+key)
		if key=="campaign":
			t.ok(input.commands.size()>=30 and input.commands.size()<=60,"base campaign original command count")
			t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="Chosen"),"base campaign choices")
			t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="DaySummary"),"base campaign day summaries")
		Actors.forget_state_cache(state,loaded.world)
	return true

static func _grid(t: Variant,loaded: Dictionary,expected: Dictionary) -> bool:
	print("OPS_GOLDEN grid-actors")
	var initial:=Setup.isolated_world(loaded.db,loaded.world,123)
	t.ok(initial.ok,"grid source isolated initial state")
	if not initial.ok: return true
	var holder: Dictionary={"state":initial.value}
	for actor: Dictionary in holder.state.actors.values(): actor["stance"]="friendly"
	var start: Dictionary=holder.state.ship.pos.duplicate(true)
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(holder.state,loaded.db,loaded.world)
	var at: Dictionary=load("res://game/ops/war/loc.gd").loc_at(ctx,start.map,{"x":start.cell.x+3,"y":start.cell.y})
	t.ok(at.ok,"grid encounter location")
	if not at.ok: return true
	var spawned: Dictionary=load("res://game/ops/world/actors.gd").spawn_actor(holder.state,ctx,{"kind":"swarm","at":at.value,"id":"golden-swarm","str":10})
	t.ok(spawned.ok and spawned.value!=null,"grid source swarm")
	if not spawned.ok or spawned.value==null: return true
	spawned.value["expires"]=2
	var execute: Callable=func(cmd: Dictionary) -> void:
		var output:=apply_owned(holder.state,loaded.db,loaded.world,cmd)
		t.ok(output.result.ok,"grid command "+str(cmd)); holder["state"]=output.state
	execute.call({"v":"sail","to":{"x":start.cell.x+4,"y":start.cell.y}})
	execute.call({"v":"wait","days":1})
	t.eq(holder.state.get("pendingEncounter",{}).get("actor"),spawned.value.id,"grid actual encounter")
	execute.call({"v":"choose","choice":1})
	var guard:=0
	while not holder.state.pendingChoices.is_empty() and guard<50: execute.call({"v":"choose","choice":1}); guard+=1
	t.ok(holder.state.log.any(func(e: Dictionary) -> bool: return e.type=="Evaded"),"grid evaded")
	execute.call({"v":"sail","to":"place/chittagong"})
	for day in 5:
		if not holder.state.ship.get("path"): break
		execute.call({"v":"wait","days":1})
		while not holder.state.pendingChoices.is_empty() and guard<50: execute.call({"v":"choose","choice":1}); guard+=1
	t.ok(not holder.state.ship.get("path"),"grid arrived")
	var events: Array=holder.state.log.filter(func(e: Dictionary) -> bool: return e.type in ["EncounterOffered","Evaded","Arrived"])
	t.eq(events.map(func(e: Dictionary) -> String: return e.type),["EncounterOffered","Evaded","Arrived"],"grid exact event sequence")
	var hash:=Save.campaign_hash(holder.state.log)
	t.ok(hash.ok,"grid full log hash")
	if hash.ok: Compare.compare(t,{"hash":hash.value,"events":events.map(func(e: Dictionary) -> Dictionary: return {"day":e.day,"type":e.type}),"day":holder.state.clock.day},expected,"original grid actor golden")
	Actors.forget_state_cache(holder.state,loaded.world)
	return true
