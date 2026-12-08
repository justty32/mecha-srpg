extends RefCounted
const Result=preload("res://game/core/result.gd")
const Save=preload("res://game/ops/sim/save.gd")
const Commands=preload("res://game/ops/time/commands.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const PB=preload("res://game/rules/index.gd")
const Clone=preload("res://game/core/clone_state.gd")
const LORD="base:monster/tidespine-chittagong"

static func _short_world(world: Variant) -> Dictionary:
	var tables: Dictionary={}
	for kind: String in load("res://game/ops/content/load.gd").WORLD_KINDS:
		var entries: Dictionary={}
		for definition: Dictionary in world.all(kind): entries[definition.id]=definition.duplicate(true)
		tables[kind]=entries
	var calendar: Dictionary=tables.calendar.values()[0]
	calendar["daysPerMonth"]=1; calendar["spring"]=[1]; calendar["neap"]=[]
	for omen: Dictionary in tables.omen.values():
		omen.erase("emerge"); omen.erase("at"); omen.erase("tideDelta")
		omen["cycle"]={"periodMonths":1,"offsetDays":0,"durationDays":1}; omen["setTide"]=3
	tables.start["base:start/default"]["cash"]=1e9
	tables.start["base:start/default"]["debt"]=0
	var regions: Array=[]
	for region: String in tables.map["base:map/longland"].region.legend.values():
		if region not in regions: regions.append(region)
	tables.action["base:action/wanchao-script"].lordScript.gate["allowedRegions"]=regions
	return load("res://game/ops/content/worlddb.gd").create_world_db(world.packs,tables)

static func _capture_result(db: Variant) -> Dictionary:
	var scenario: Dictionary=load("res://game/sim/run.gd").scenario_to_setup(db,"scenario/skirmish-whitegloves",1)
	if not Result.is_ok(scenario): return scenario
	var setup: Dictionary=scenario.value.setup
	var player: Dictionary={}
	for unit: Dictionary in setup.units:
		if unit.id!="player-2": continue
		var copied_player:=Clone.clone_value(unit)
		if not copied_player.ok: return copied_player
		player=copied_player.value; break
	if player.is_empty(): return Result.failure("missing original lord player fixture")
	player["id"]="p"; player["pos"]={"x":1,"y":1}
	setup["id"]="wanchao-presence-test"; setup["maxRounds"]=3
	setup["map"]={"width":6,"height":4,"fill":"terrain/plain","exits":[]}
	setup["units"]=[player,{"id":"e","owner":"enemy","pos":{"x":5,"y":3},"monster":{"species":"species/hound","grade":"D"}},{"id":"lord","owner":"enemy","pos":{"x":2,"y":1},"monster":{"species":"species/tidespine","grade":"S","def":"monster/tidespine-chittagong"},"presence":{"aura":"effect/kx-tidal-dread","engageable":true}}]
	setup["objectives"]=[{"kind":"survive","params":{"rounds":3},"for":"player","onComplete":"win"},{"kind":"eliminate","params":{"slots":["player"]},"for":"enemy","onComplete":"win"}]
	var runtime: Dictionary=PB.create_battle(db,setup,1)
	if runtime.get("ok")==false: return runtime
	var ctx: Dictionary={"db":db,"s":runtime}
	var started: Variant=PB.start_battle(ctx)
	if started is Dictionary and started.get("ok")==false: return started
	var engaged: Dictionary=PB.try_command(ctx,{"kind":"engagePresence","actor":"p","target":"lord"})
	if not engaged.ok: return engaged
	var species: Dictionary=db.require_def("species","species/tidespine")
	if not Result.is_ok(species): return species
	var parts: Variant=PB.part_defs(ctx,"lord")
	if parts is Dictionary and parts.get("ok")==false: return parts
	for part: Dictionary in parts:
		if not part.functions.any(func(function: String) -> bool: return function in species.value.capture.requireBroken): continue
		var state: Dictionary=runtime.units.lord.parts[part.id]; state["broken"]=true
		for layer: Dictionary in state.layers: layer["hp"]=0; layer["broken"]=true
	var captured: Variant=PB.capture(ctx,"p","lord")
	if captured is Dictionary and captured.get("ok")==false: return captured
	var result: Variant=PB.battle_result(ctx)
	if result==null: return Result.failure("lord capture did not yield original battle result")
	if result.get("ok")==false: return result
	var copied_events:=Clone.clone_value(runtime.log.events)
	if not copied_events.ok: return copied_events
	result["events"]=copied_events.value
	result["units"]=result.units.filter(func(unit: Dictionary) -> bool: return unit.id=="lord")
	result["persons"]=[]
	return Result.success(result)

static func _verify(t: Variant,db: Variant,world: Variant,records: Array,state: Dictionary,label: String) -> bool:
	var saved: Dictionary=Save.create_campaign_blob("start/default",1,records,state)
	t.ok(saved.ok,"lord replay blob "+label)
	if not saved.ok: return false
	var encoded: Dictionary=Save.serialize_campaign(saved.value)
	t.ok(encoded.ok,"lord replay serialized "+label)
	if not encoded.ok: return false
	var calls: Dictionary={"n":0}
	var restored: Dictionary=Save.load_campaign(db,world,encoded.value,func(_s: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		calls["n"]+=1; return Result.failure("不可重跑戰鬥"))
	t.ok(restored.ok,"lord replay loaded "+label)
	if not restored.ok: return false
	t.eq(calls.n,0,"lord replay never reruns battle "+label)
	Compare.compare(t,restored.value,state,"lord replay complete state "+label)
	t.eq(Save.campaign_hash(restored.value),Save.campaign_hash(state),"lord replay hash "+label)
	return true

static func _gate_context(loaded: Dictionary) -> Dictionary:
	var created: Dictionary=load("res://game/ops/content/start.gd").new_campaign(loaded.db,loaded.world,"start/default",1)
	if not created.ok: return created
	var s: Dictionary=created.value
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(s,loaded.db,loaded.world)
	var script: Dictionary=load("res://game/ops/world/lords.gd").lord_scripts(ctx)[0]
	var calendar: Dictionary=loaded.world.require_def("calendar",s.calendar)
	if not calendar.ok: return calendar
	var sky: Dictionary=load("res://game/ops/state/clock.gd").sky_at(1120,calendar.value,loaded.world.all("omen"))
	if not sky.ok: return sky
	s["clock"]=sky.value.clock
	load("res://game/ops/state/omens.gd").sync_omen_flags(s.flags,sky.value.omens)
	var location: Dictionary=load("res://game/ops/war/loc.gd").loc_at(ctx,script.gate.map,{"x":126,"y":100})
	if not location.ok: return location
	s.ship["pos"]=location.value
	var offered: Dictionary=load("res://game/ops/world/lords.gd").named_lords_daily4(s,ctx)
	return Result.success({"s":s,"ctx":ctx,"script":script,"lord":s.namedLords[LORD]}) if offered.ok else offered

static func run_gate(t: Variant) -> bool:
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"lord E5 base content")
	if not loaded.errors.is_empty(): return true
	var made: Dictionary=_gate_context(loaded)
	t.ok(made.ok,"lord E5 real gate context")
	if not made.ok: return true
	var f: Dictionary=made.value
	t.eq(f.s.pendingChoices[0].text,f.script.gate.text,"lord gate invitation offered")
	var declined: Dictionary=load("res://game/ops/world/lords.gd").apply_lord_choice(f.s,f.ctx,{"lord":LORD,"choice":"decline"})
	t.ok(declined.ok and declined.value,"lord gate decline accepted")
	t.ok(not f.s.has("pendingBattle") and not f.s.log.any(func(e: Dictionary) -> bool: return e.type=="BattleResolved"),"declined lord gate never enters battle")
	made=_gate_context(loaded)
	if not made.ok: t.ok(false,"lord accept context"); return true
	f=made.value
	var before: Dictionary=Clone.clone_value(f.s.ship.pos)
	if not before.ok: t.ok(false,"lord ship position graph clone"); return true
	var accepted: Dictionary=Commands.apply_command(f.s,loaded.db,loaded.world,{"v":"choose","choice":2})
	t.ok(accepted.result.ok,"lord gate choose accept")
	if not accepted.result.ok: return true
	Compare.compare(t,accepted.state.ship.pos,before.value,"remote lord defence never teleports ship")
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(accepted.state,loaded.db,loaded.world)
	var units: Dictionary=load("res://game/ops/sim/policy_units.gd").all_units(accepted.state,ctx)
	t.ok(units.ok and not units.value.is_empty(),"lord core legal formation exists")
	if not units.ok or units.value.is_empty(): return true
	var copied: Dictionary=Clone.clone_value(accepted.state.pendingBattle)
	if not copied.ok: t.ok(false,"lord gate sortie clone"); return true
	var draft: Dictionary=copied.value; draft["units"]=units.value
	t.ok(load("res://game/ops/sortie/validate.gd").validate_sortie(accepted.state,ctx,draft).ok,"lord remote gate formation validates")
	t.eq(draft.supplies.shipOverhead,false,"lord remote defence no ship overhead")
	var battle: Dictionary=load("res://game/ops/sortie/run.gd").sortie_battle_setup(accepted.state,ctx,draft)
	t.ok(battle.ok,"lord gate true scenario setup")
	if not battle.ok: return true
	var sources: Array=battle.sim.setup.units.filter(func(unit: Dictionary) -> bool: return unit.has("presence"))
	t.eq(sources.size(),1,"lord gate has one presence")
	if sources.size()!=1: return true
	var source: Dictionary=sources[0]
	t.eq(source.presence.engageable,true,"lord gate explicitly permits engagement")
	var runtime: Dictionary=PB.create_battle(loaded.db,battle.sim.setup,battle.seed)
	if runtime.get("ok")==false: t.ok(false,"lord gate runtime create"); return true
	t.eq(runtime.rt.unitStatus[source.id],"presence","lord remains presence before explicit command")
	t.ok(source.id not in runtime.order,"lord presence outside turn order")
	t.eq(PB.can_capture({"db":loaded.db,"s":runtime},source.id),false,"lord cannot capture before engagement")
	var seen: Dictionary={}
	var dispatched: Dictionary=Commands.apply_command(accepted.state,loaded.db,loaded.world,{"v":"sortie","sortie":draft},{"battle":func(_s: Dictionary,_ctx: Dictionary,sortie: Dictionary) -> Dictionary:
		seen["lordEncounter"]=sortie.lordEncounter; return {"ok":true}})
	t.ok(dispatched.result.ok,"lord command delivers gate sortie")
	Compare.compare(t,seen.lordEncounter,draft.lordEncounter,"lord encounter delivered intact")
	var forged: Dictionary=draft.duplicate(); forged["id"]="forged"
	t.eq(load("res://game/ops/sortie/validate.gd").validate_sortie(accepted.state,ctx,forged).ok,false,"lord forged sortie rejected")
	f.s.pendingChoices=[]; f.lord["gate"]="unseen"; f.s.ship.pos["region"]="absent"
	var away: Dictionary=load("res://game/ops/world/lords.gd").named_lords_daily4(f.s,f.ctx)
	t.ok(away.ok and f.lord.gate=="closed" and not f.s.has("pendingBattle"),"lord outside bay gate closes without battle")
	return _gate_settlement(t,loaded)

static func _gate_settlement(t: Variant,loaded: Dictionary) -> bool:
	var made: Dictionary=_gate_context(loaded)
	if not made.ok: t.ok(false,"lord settlement context"); return true
	var f: Dictionary=made.value
	var accepted: Dictionary=load("res://game/ops/world/lords.gd").apply_lord_choice(f.s,f.ctx,{"lord":LORD,"choice":"accept"})
	if not accepted.ok or not accepted.value: t.ok(false,"lord settlement accept"); return true
	f.s.pendingChoices=[]
	var units: Dictionary=load("res://game/ops/sim/policy_units.gd").all_units(f.s,f.ctx)
	var copied: Dictionary=Clone.clone_value(f.s.pendingBattle)
	if not units.ok or units.value.is_empty() or not copied.ok: t.ok(false,"lord settlement legal sortie"); return true
	var sortie: Dictionary=copied.value; sortie["units"]=[units.value[0]]
	var captured: Dictionary=_capture_result(loaded.db)
	var city: Dictionary=Clone.clone_value(f.s.places[f.script.gate.place])
	if not captured.ok or not city.ok: t.ok(false,"lord real captured result and city clone"); return true
	var applied: Dictionary=load("res://game/ops/sortie/run.gd").apply_sortie_result(f.s,f.ctx,sortie,captured.value)
	t.ok(applied.ok,"lord captured battle settles")
	if not applied.ok: return true
	t.ok(f.lord.captured and f.lord.battleFinished and f.lord.gate=="closed" and f.lord.wallOutcome=="won","lord captured gate locks and wall won")
	Compare.compare(t,f.s.places[f.script.gate.place],city.value,"lord wall outcome never changes city ownership")
	var after: Dictionary=Save.campaign_hash(f.s); var count: int=f.s.mechs.size()
	t.ok(load("res://game/ops/sortie/run.gd").apply_sortie_result(f.s,f.ctx,sortie,captured.value).ok,"lord duplicate same sortie accepted idempotently")
	t.eq(Save.campaign_hash(f.s),after,"lord duplicate full state hash unchanged"); t.eq(f.s.mechs.size(),count,"lord captured mech added once")
	var forged: Dictionary=sortie.duplicate(); forged["id"]="second-sortie"
	var rejected: Dictionary=load("res://game/ops/sortie/run.gd").apply_sortie_result(f.s,f.ctx,forged,captured.value)
	t.ok(not rejected.ok and "invalid lord" in rejected.error,"lord different sortie result rejected")
	forged=sortie.duplicate(); forged["id"]="fake"; forged["lordEncounter"]=preload("res://game/core/undefined.gd").value()
	rejected=load("res://game/ops/sortie/run.gd").apply_sortie_result(f.s,f.ctx,forged,captured.value)
	t.ok(not rejected.ok and ("invalid named lord result" in rejected.error or "requires gate" in rejected.error),"lord non-gate forged result rejected")
	var wire: Dictionary=preload("res://game/core/js_json.gd").stringify(f.s)
	if not wire.ok: t.ok(false,"lord settlement JSON wire"); return true
	var parsed: Dictionary=preload("res://game/platform/content_files.gd").parse_json(wire.value)
	if not parsed.ok: t.ok(false,"lord settlement JSON parse"); return true
	t.ok(load("res://game/ops/world/blight.gd").rebuild_blight_index(parsed.value).ok and parsed.value.namedLords[LORD].captured,"lord JSON rebuild preserves capture lock")
	var initial: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(loaded.db,loaded.world,"start/default",1)
	if not initial.ok: t.ok(false,"lord source playable initial"); return true
	_verify(t,loaded.db,loaded.world,[],initial.value,"E5 playable opening empty commands")
	return true

static func run(t: Variant) -> bool:
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"lord replay true content")
	if not loaded.errors.is_empty(): return true
	var short: Dictionary=_short_world(loaded.world)
	t.ok(short.ok,"lord replay short WorldDB factory")
	if not short.ok: return true
	var world: RefCounted=short.value
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(loaded.db,world,"start/default",1)
	t.ok(created.ok,"lord replay short calendar begin")
	if not created.ok: return true
	var state: Dictionary=created.value
	var records: Array=[]
	var saved_north:=false
	var script: Dictionary=world.get_def("action","action/wanchao-script").lordScript
	for i in 200:
		if state.clock.month>40 or state.pendingChoices.any(func(prompt: Dictionary) -> bool: return prompt.text==script.gate.text): break
		var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,loaded.db,world)
		var choice: Dictionary=load("res://game/ops/sim/policies.gd").idle(state,ctx)
		t.ok(choice.ok,"lord replay source idle command "+str(i))
		if not choice.ok: return true
		var output: Dictionary=Commands.apply_command(state,loaded.db,world,choice.value)
		t.ok(output.result.ok,"lord replay source command applied "+str(i))
		if not output.result.ok: return true
		records.append(choice.value); state=output.state
		if not saved_north and state.namedLords[LORD].get("moved",false):
			if not _verify(t,loaded.db,world,records,state,"northward"): return true
			saved_north=true
	t.ok(saved_north,"lord northward checkpoint reached")
	t.eq(state.namedLords[LORD].gate,"offered","lord gate offered after short calendar")
	if not saved_north or state.namedLords[LORD].gate!="offered": return true
	if not _verify(t,loaded.db,world,records,state,"gate offered"): return true
	var accept: Dictionary={"v":"choose","choice":2}
	var accepted: Dictionary=Commands.apply_command(state,loaded.db,world,accept)
	t.ok(accepted.result.ok,"lord gate accepted by real choose")
	if not accepted.result.ok: return true
	records.append(accept); state=accepted.state
	if not _verify(t,loaded.db,world,records,state,"gate accepted"): return true
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,loaded.db,world)
	var units: Dictionary=load("res://game/ops/sim/policy_units.gd").all_units(state,ctx)
	t.ok(units.ok and not units.value.is_empty(),"lord replay legal native formation")
	if not units.ok or units.value.is_empty(): return true
	var copied_sortie:=Clone.clone_value(state.pendingBattle)
	t.ok(copied_sortie.ok,"lord pending sortie full graph clone")
	if not copied_sortie.ok: return true
	var sortie: Dictionary=copied_sortie.value; sortie["units"]=units.value
	t.ok(load("res://game/ops/sortie/validate.gd").validate_sortie(state,ctx,sortie).ok,"lord replay native formation accepted")
	var captured: Dictionary=_capture_result(loaded.db)
	t.ok(captured.ok,"lord true presence engagement and capture result")
	if not captured.ok: return true
	var record: Dictionary={"v":"sortie","sortie":sortie}
	var settled: Dictionary=Commands.apply_command(state,loaded.db,world,record,{"battle":func(s: Dictionary,actual_ctx: Dictionary,actual: Dictionary) -> Dictionary:
		var recorded_sortie:=Clone.clone_value(actual)
		if not recorded_sortie.ok: return recorded_sortie
		var recorded_result:=Clone.clone_value(captured.value)
		if not recorded_result.ok: return recorded_result
		var recorded_rng:=Clone.clone_value(s.rng)
		if not recorded_rng.ok: return recorded_rng
		record["battle"]={"sortie":recorded_sortie.value,"outcome":{"ok":true},"result":recorded_result.value,"rng":recorded_rng.value,"effectCounter":s.effectCounter}
		var applied: Dictionary=load("res://game/ops/sortie/run.gd").apply_sortie_result(s,actual_ctx,actual,captured.value)
		return {"ok":true} if applied.ok else applied})
	t.ok(settled.result.ok,"lord capture settlement through command wrapper")
	if not settled.result.ok: return true
	records.append(record); state=settled.state
	t.eq(state.namedLords[LORD].captured,true,"lord capture lock persists in campaign")
	_verify(t,loaded.db,world,records,state,"captured lock")
	return true
