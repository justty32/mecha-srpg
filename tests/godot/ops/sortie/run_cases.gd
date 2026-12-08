extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Run=preload("res://game/ops/sortie/run.gd")
const Sim=preload("res://game/sim/run.gd")
const PB=preload("res://game/rules/index.gd")
const Save=preload("res://game/ops/sim/save.gd")

static func _fixture(t: Variant,loaded: Dictionary) -> Dictionary:
	var created:=Fixture.create(loaded); t.ok(created.ok,"entry exact source fixture")
	return created.value if created.ok else {}

static func _setup(t: Variant,loaded: Dictionary) -> Dictionary:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return {}
	var scenario: Dictionary=load("res://game/ops/sortie/scenario.gd").generate_scenario(f.s,f.ctx,f.sortie)
	t.ok(scenario.ok,"entry dynamic scenario")
	if not scenario.ok: return {}
	var sim:=Sim.scenario_to_setup(loaded.db,scenario.value,scenario.value.seed)
	t.ok(sim.ok,"entry dynamic scenario setup")
	if not sim.ok: return {}
	var units: Array=sim.value.setup.units.filter(func(u: Dictionary) -> bool: return u.owner=="player")
	t.ok(not units.is_empty(),"entry setup player exists")
	if units.is_empty(): return {}
	f.merge({"scenario":scenario.value,"sim":sim.value,"unit":units[0]},true)
	return f

static func run(t: Variant,loaded: Dictionary,which: String) -> bool:
	match which:
		"entry": return _entry(t,loaded)
		"run": return _run(t,loaded)
		"recorded": return _recorded(t,loaded)
		"intent": return _intent(t,loaded)
	t.ok(false,"known run integration case "+which)
	return true

static func _intent(t: Variant,loaded: Dictionary) -> bool:
	if not _detail(t,loaded): return false
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	f.contract.target.snapshot["monsters"]=["monster/mite-d","monster/reaper-c","monster/nestmother-landlord"]
	var original: Dictionary=loaded.db.require_def("monster","monster/mite-d")
	if not original.ok: return false
	var species: Dictionary=loaded.db.require_def("species",original.value.species)
	if not species.ok: return false
	var body: Dictionary=loaded.db.require_def("bodyplan",species.value.bodyPlan)
	if not body.ok: return false
	var part: Dictionary=body.value.parts[0]; var layers: Array=[]
	for layer: Dictionary in part.layers:
		var copy: Dictionary=layer.duplicate(); copy["hp"]=layer.hp+17; layers.append(copy)
	var raw: Dictionary=load("res://game/platform/content_files.gd").read_json("res://content/base/monsters/mite-d.json")
	if not raw.ok: return false
	raw.value["partsOverride"]=[{"id":part.id,"layers":layers}]; raw.value["attrMods"]=[{"source":"ability/restrain","path":"self.attrs.accuracy","op":"add","value":6}]
	var db:=Fixture.load_modified_pack(t,{"monsters/mite-d.json":raw.value})
	if not db.ok: return true
	f.ctx["db"]=db.value
	var mech: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_mech(db.value,"captured-mite","frame/bio-mite",{"restraint":"component/shell-pin-restraint"})
	if not mech.ok: return false
	var admitted: Dictionary=load("res://game/ops/crew/restraint.gd").admit_beast(f.s,f.ctx,mech.value)
	t.ok(admitted.ok and admitted.value,"intent captured beast admitted")
	if not admitted.ok or not admitted.value: return true
	mech.value.parts[part.id].layers[0]["hp"]-=3; f.sortie["units"]=[{"mech":mech.value.id,"seats":{},"controlMode":"instinct"}]
	var setup:=Run.sortie_battle_setup(f.s,f.ctx,f.sortie)
	t.ok(setup.ok,"intent override sortie setup")
	if not setup.ok: return true
	var state: Dictionary=PB.create_battle(db.value,setup.sim.setup,setup.seed)
	if state.get("ok")==false: t.ok(false,"intent override battle creates"); return true
	var monsters: Array=setup.sim.setup.units.filter(func(u: Dictionary) -> bool: return u.has("monster"))
	t.ok(monsters.all(func(u: Dictionary) -> bool: return bool(u.monster.get("def"))),"all operational monsters retain individual def")
	var enemies: Array=monsters.filter(func(u: Dictionary) -> bool: return u.owner=="enemy" and u.monster.def==original.value.id)
	t.ok(not enemies.is_empty(),"modified enemy individual selected")
	if enemies.is_empty(): return true
	Compare.compare(t,state.units[enemies[0].id].parts[part.id].layers.map(func(layer: Dictionary) -> Variant: return layer.hp),layers.map(func(layer: Dictionary) -> Variant: return layer.hp),"monster individual partsOverride applies")
	t.eq(PB.unit_attr({"db":db.value,"s":state},enemies[0].id,"accuracy"),species.value.baseAttrsByGrade[original.value.grade].accuracy+6,"enemy individual attribute modifier applies")
	var own: Array=monsters.filter(func(u: Dictionary) -> bool: return u.id==mech.value.id)
	t.ok(not own.is_empty() and own[0].monster.def==original.value.id,"captured own monster preserves individual def")
	t.eq(PB.unit_attr({"db":db.value,"s":state},mech.value.id,"accuracy"),species.value.baseAttrsByGrade[original.value.grade].accuracy+6,"captured individual attribute modifier applies")
	Compare.compare(t,state.units[mech.value.id].parts[part.id].layers,mech.value.parts[part.id].layers,"saved captured damage takes precedence over fresh monster HP")
	return _captured_names(t,loaded)

static func _captured_names(t: Variant,loaded: Dictionary) -> bool:
	for captured: String in ["mirror-a","intent-mirror","legacy"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		var first: Dictionary=loaded.db.require_def("monster","monster/nestmother-landlord" if captured=="legacy" else "monster/mirror-a")
		if not first.ok: return false
		var files: Dictionary={}
		if captured!="legacy":
			var raw: Dictionary=load("res://game/platform/content_files.gd").read_json("res://content/base/monsters/mirror-a.json")
			if not raw.ok: return false
			raw.value["id"]="monster/intent-mirror"; raw.value["epithet"]="第二面鏡"; files["monsters/intent-mirror.json"]=raw.value
		var db:=Fixture.load_modified_pack(t,files)
		if not db.ok: return true
		f.ctx["db"]=db.value
		var ids: Array=[first.value.id]
		if captured!="legacy":
			var second: Dictionary=db.value.require_def("monster","monster/intent-mirror")
			if not second.ok: return false
			ids.append(second.value.id)
		var battle: Dictionary={"winner":"player","reason":"eliminate","rounds":3,"units":[],"persons":[],"loot":[],"log":{"events":1,"hash":"manual-battle"}}
		for id: String in ids:
			var monster: Dictionary=db.value.require_def("monster",id)
			if not monster.ok: return false
			var species: Dictionary=db.value.require_def("species",monster.value.species)
			if not species.ok: return false
			var mech: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_mech(db.value,id,species.value.capture.frame)
			if not mech.ok: return false
			var caught: bool=captured=="legacy" or id=="base:monster/"+captured
			mech.value["owner"]="player" if caught else "enemy"
			var entry: Dictionary={"id":id,"status":"captured" if caught else "alive","state":mech.value}
			if captured!="legacy": entry["monster"]=id
			battle.units.append(entry)
		t.ok(load("res://game/ops/sortie/apply.gd").apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"named capture battle applies "+captured)
		var beasts: Array=f.s.restraint.beasts.values().filter(func(beast: Dictionary) -> bool: return bool(f.s.flags.get("captured:"+beast.mech)))
		t.ok(not beasts.is_empty(),"captured named beast exists "+captured)
		if beasts.is_empty(): continue
		var names: Array=f.s.roster.names.get(beasts[0].mech,[]).filter(func(name: Dictionary) -> bool: return name.kind=="epithet")
		t.ok(not names.is_empty(),"captured individual epithet exists "+captured)
		if not names.is_empty(): t.eq(names[0].name,"第二面鏡" if captured=="intent-mirror" else first.value.epithet,"captured individual epithet retained "+captured)
	return true

static func _detail(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var state: Dictionary=PB.create_battle(loaded.db,{"id":"repelled","units":[],"objectives":[],"map":{"width":1,"height":1,"fill":"terrain/plain","exits":[]}},1)
	if state.get("ok")==false: t.ok(false,"detail minimal battle creates"); return true
	for winner: String in ["player","ally","enemy"]:
		state.rt["outcome"]={"winner":winner,"reason":"eliminate","detail":"repelled"}
		var battle: Variant=PB.battle_result({"db":loaded.db,"s":state})
		if battle==null or battle.get("ok")==false: t.ok(false,"detail battle result exists"); return true
		var own:=Clone.clone_value(f.s.mechs[f.mech]); var enemy:=Clone.clone_value(f.s.mechs[f.mech])
		if not own.ok or not enemy.ok: return false
		enemy.value["owner"]="enemy"
		battle["units"]=[{"id":f.mech,"status":"alive" if winner=="enemy" else "retreated","state":own.value},{"id":"enemy","status":"retreated" if winner=="enemy" else "alive","state":enemy.value}]
		t.eq(load("res://game/ops/sortie/outcome.gd").classify_outcome(battle,f.sortie).outcome,"withdrew" if winner=="enemy" else "repelled","formal detail overrides contradictory unit inference "+winner)
	var legacy:=Clone.clone_value(f.s.mechs[f.mech])
	if not legacy.ok: return false
	legacy.value["owner"]="enemy"
	var old: Dictionary={"winner":"player","reason":"eliminate","rounds":3,"units":[{"id":"enemy","status":"retreated","state":legacy.value}],"persons":[],"loot":[],"log":{"events":1,"hash":"manual-battle"}}
	t.eq(load("res://game/ops/sortie/outcome.gd").classify_outcome(old,f.sortie).outcome,"repelled","legacy result still infers retreat")
	return true

static func _entry(t: Variant,loaded: Dictionary) -> bool:
	var f:=_setup(t,loaded)
	if f.is_empty(): return true
	f.unit["parts"]={}
	for id: String in f.s.mechs[f.mech].parts:
		var source_part: Dictionary=f.s.mechs[f.mech].parts[id]
		var cloned_part:=Clone.clone_value({"layers":source_part.layers,"broken":source_part.broken})
		if not cloned_part.ok: t.ok(false,"entry source part graph clone"); return true
		f.unit.parts[id]=cloned_part.value
	var damaged_part: Dictionary=f.unit.parts.values()[0]; damaged_part.layers[0]["hp"]-=7
	if damaged_part.layers.size()<2: damaged_part.layers.resize(2)
	damaged_part.layers[1]={"hp":0,"broken":true}; damaged_part["broken"]=true
	var state: Dictionary=PB.create_battle(loaded.db,f.sim.setup,7)
	t.ok(state.get("ok")!=false,"entry damaged parts create battle")
	if state.get("ok")==false: return true
	state.rt["outcome"]={"winner":"player","reason":"test"}
	var result: Variant=PB.battle_result({"db":loaded.db,"s":state})
	t.ok(result!=null and result.get("ok")!=false,"entry damaged parts battle result")
	if result==null or result.get("ok")==false: return true
	var actual: Array=result.units.filter(func(u: Dictionary) -> bool: return u.id==f.unit.id)
	if actual.is_empty(): t.ok(false,"entry result player exists"); return true
	for id: String in f.unit.parts:
		Compare.compare(t,actual[0].state.parts[id].layers,f.unit.parts[id].layers,"UnitInit layers retained "+id)
		t.eq(actual[0].state.parts[id].broken,f.unit.parts[id].broken,"UnitInit broken state retained "+id)
	t.ok(not is_same(state.units[f.unit.id].parts,f.unit.parts),"UnitInit parts copied independently")
	f=_setup(t,loaded)
	if f.is_empty(): return true
	var person: Dictionary=f.scenario.personStates[f.person]
	person.pools.hp["cur"]-=4; person["morale"]="shaken"; person["xp"]=9; person["level"]=2
	person.attrsBase["resolve"]=12; person.will.resonance["example"]=17
	var effect: Dictionary=loaded.db.require_def("effect","effect/morale-shaken")
	if not effect.ok: t.ok(false,"entry morale effect"); return true
	person.effects.append({"uid":42,"effect":effect.value.id,"source":"test","scope":"person","owner":{"person":f.person},"remaining":null,"magnitude":1,"stacks":1,"contribIds":["c42"]})
	person.contribs.append({"id":"c42","source":"test","path":"self.attrs.resolve","op":"add","value":3})
	t.eq(loaded.db.get_def("person",f.person),null,"instance person absent from ContentDB")
	var sim:=Sim.scenario_to_setup(loaded.db,f.scenario,f.scenario.seed)
	t.ok(sim.ok,"entry modified person setup")
	if not sim.ok: return true
	state=PB.create_battle(loaded.db,sim.value.setup,7)
	if state.get("ok")==false: t.ok(false,"entry modified person battle"); return true
	for key: String in ["pools","effects","contribs","morale","will","attrsBase","xp","level"]: Compare.compare(t,state.persons[f.person][key],person[key],"person full current state "+key)
	t.ok(not is_same(state.persons[f.person].effects,person.effects),"person effects detached")
	t.eq(state.rt.nextUid,43,"imported effect next uid"); t.eq(state.rt.nextContrib,43,"imported contribution next id")
	f=_setup(t,loaded)
	if f.is_empty(): return true
	f.unit["controlMode"]="none"
	f.unit["effects"]=[{"uid":10,"effect":"effect/morale-shaken","source":"test","scope":"mech","owner":{"unit":f.unit.id},"remaining":null,"magnitude":1,"stacks":1,"contribIds":[]}]
	state=PB.create_battle(loaded.db,f.sim.setup,7)
	if state.get("ok")==false: t.ok(false,"entry explicit control battle"); return true
	t.eq(state.units[f.unit.id].controlMode,"none","explicit control mode wins seat inference")
	Compare.compare(t,state.units[f.unit.id].effects,f.unit.effects,"explicit unit effects retained")
	t.ok(not is_same(state.units[f.unit.id].effects,f.unit.effects),"unit effects detached")
	f=_setup(t,loaded)
	if f.is_empty(): return true
	f.sim.setup["maxRounds"]=1
	var run_result:=Sim.run_battle({"db":loaded.db,"sim":f.sim,"seed":7,"players":{"player":{"kind":"script","commands":[]},"enemy":{"kind":"script","commands":[]}}})
	t.ok(run_result.ok and run_result.value.result!=null,"scripted single round yields result")
	if run_result.ok and run_result.value.result!=null:
		t.ok(not run_result.value.state.log.events.is_empty(),"single round has events")
		Compare.compare(t,run_result.value.result.events,run_result.value.state.log.events,"result complete events match state")
		t.ok(not is_same(run_result.value.result.events,run_result.value.state.log.events),"result events independent from state log")
	return true

static func _run(t: Variant,loaded: Dictionary) -> bool:
	var first:=_fixture(t,loaded)
	if first.is_empty(): return true
	var original: Variant=first.ctx.db
	var run_result:=Run.run_sortie(first.s,first.ctx,first.sortie)
	t.ok(run_result.ok and run_result.get("result")!=null,"runSortie full AI battle reaches result")
	if not run_result.ok or run_result.get("result")==null: return true
	t.ok(run_result.result.rounds>0,"full AI battle advances rounds")
	t.ok(first.s.log.any(func(e: Dictionary) -> bool: return e.type=="BattleResolved" and e.payload.hash==run_result.result.log.hash),"full AI battle resolved hash event")
	t.ok(is_same(first.ctx.db,original),"ops run retains exact ctx.db object")
	t.ok(not loaded.db.ids("map").any(func(id: String) -> bool: return id.begins_with("ops:")),"ops run never injects map into ContentDB")
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var before:=Save.campaign_hash(f.s)
	t.ok(before.ok,"interactive setup initial hash")
	if not before.ok: return true
	var setup:=Run.sortie_battle_setup(f.s,f.ctx,f.sortie)
	t.ok(setup.ok,"interactive setup succeeds")
	t.eq(Save.campaign_hash(f.s),before,"interactive setup preserves full state hash")
	if not setup.ok: return true
	t.ok(setup.sim.setup.units.any(func(u: Dictionary) -> bool: return u.id==f.mech),"interactive setup maps player ID to campaign mech")
	var battle:=Sim.run_battle({"db":loaded.db,"sim":setup.sim,"seed":setup.seed,"players":{"player":{"kind":"ai"},"enemy":{"kind":"ai"}}})
	t.ok(battle.ok and battle.value.result!=null,"interactive AI replay yields result")
	if battle.ok and battle.value.result!=null: t.eq(battle.value.result.log.hash,run_result.result.log.hash,"interactive setup versus runSortie identical AI log hash")
	var bad: Dictionary=f.sortie.duplicate(); bad["units"]=[]
	t.eq(Run.sortie_battle_setup(f.s,f.ctx,bad),{"ok":false,"error":"empty-sortie"},"interactive setup rejects invalid composition")
	return true

static func _recorded(t: Variant,loaded: Dictionary) -> bool:
	var campaign: Dictionary=load("res://game/ops/sim/campaign.gd").run_campaign({"db":loaded.db,"world":loaded.world,"start":"default","seed":7,"months":2,"policy":"greedy","battle":load("res://game/ops/sim/battle.gd").default_battle_runner})
	t.ok(campaign.ok,"recorded real greedy two month campaign")
	if not campaign.ok: return true
	var commands: Array=campaign.value.commands
	t.ok(commands.any(func(cmd: Dictionary) -> bool: return bool(cmd.get("battle",{}).get("result"))),"recorded campaign contains actual battle result")
	var observed: Dictionary={"calls":0}
	var forbidden: Callable=func(_s: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		observed["calls"]+=1; return Result.failure("戰鬥不得重跑")
	var replayed: Dictionary=load("res://game/ops/sim/replay.gd").replay_campaign(loaded.db,loaded.world,"default",7,commands,forbidden)
	t.ok(replayed.ok,"actual battle records replay")
	t.eq(observed.calls,0,"actual battle records never rerun battle")
	if replayed.ok: Compare.compare(t,replayed.value,campaign.value.state,"actual battle recorded replay full state")
	var blob:=Save.create_campaign_blob("default",7,commands,campaign.value.state)
	t.ok(blob.ok,"actual battle campaign blob")
	if not blob.ok: return true
	var serialized:=Save.serialize_campaign(blob.value)
	t.ok(serialized.ok,"actual battle campaign wire JSON")
	if not serialized.ok: return true
	Compare.compare(t,Save.parse_campaign(serialized.value),{"ok":true,"value":blob.value},"actual battle save JSON round trip")
	var loaded_save:=Save.load_campaign(loaded.db,loaded.world,serialized.value,forbidden)
	t.ok(loaded_save.ok,"actual battle save restores")
	t.eq(observed.calls,0,"actual battle save never reruns battle")
	if loaded_save.ok: Compare.compare(t,loaded_save.value,campaign.value.state,"actual battle save full state")
	var copied_bad: Dictionary=Clone.clone_value(commands)
	t.ok(copied_bad.ok,"full graph fixture clone bad")
	if not copied_bad.ok: return true
	var bad: Array=copied_bad.value
	for cmd: Dictionary in bad:
		if cmd.get("battle",{}).get("result"): cmd.battle.sortie["id"]="wrong-sortie"; break
	t.eq(load("res://game/ops/sim/replay.gd").replay_campaign(loaded.db,loaded.world,"default",7,bad),{"ok":false,"error":"battle-record-sortie-mismatch"},"actual battle mismatched recorded sortie rejected")
	var copied_missing: Dictionary=Clone.clone_value(blob.value)
	t.ok(copied_missing.ok,"full graph fixture clone missing")
	if not copied_missing.ok: return true
	var missing: Dictionary=copied_missing.value
	for cmd: Dictionary in missing.commands: cmd.erase("battle")
	t.eq(Save.load_campaign(loaded.db,loaded.world,missing),{"ok":false,"error":"snapshot-hash-mismatch"},"missing actual battle records fail snapshot verification")
	var copied_invalid: Dictionary=Clone.clone_value(blob.value)
	t.ok(copied_invalid.ok,"full graph fixture clone invalid")
	if not copied_invalid.ok: return true
	var invalid: Dictionary=copied_invalid.value
	for cmd: Dictionary in invalid.commands:
		if cmd.has("battle"): cmd.battle["effectCounter"]=-1; break
	serialized=Save.serialize_campaign(invalid)
	if serialized.ok: t.eq(Save.parse_campaign(serialized.value),{"ok":false,"error":"invalid-campaign-battle-record"},"actual battle invalid recorded counter rejected")
	else: t.ok(false,"invalid counter is still serializable JSON")
	return true
