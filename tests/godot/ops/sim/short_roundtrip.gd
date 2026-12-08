extends SceneTree
const Support=preload("res://tests/godot/test_support.gd")
const Result=preload("res://game/core/result.gd")
const Campaign=preload("res://game/ops/sim/campaign.gd")
const Save=preload("res://game/ops/sim/save.gd")
const Sortie=preload("res://game/ops/sortie/run.gd")
const Sim=preload("res://game/sim/run.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Actors=preload("res://game/ops/world/actors.gd")

func _initialize() -> void:
	var t: RefCounted=Support.new()
	if _run(t)!=true: t.ok(false,"short operational roundtrip completed")
	print("RESULT ops short roundtrip passed=",t.passed," failed=",t.failed)
	quit(1 if t.failed else 0)

# Bounded integration only: genuine rules/result, one round of scripted end-turns.
# This does not replace full AI combat, source goldens or a long campaign.
static func _battle(state: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
	print("OPS_SHORT battle setup")
	var generated: Dictionary=load("res://game/ops/sortie/scenario.gd").generate_scenario(state,ctx,sortie)
	if not generated.ok: return generated
	var setup: Dictionary=Sim.scenario_to_setup(ctx.db,generated.value,generated.value.seed)
	if not setup.ok: return setup
	var prepared: Dictionary=Sortie._prepare_setup(state,ctx,sortie,generated.value,setup.value)
	if not prepared.ok: return prepared
	setup.value.setup["maxRounds"]=1
	var battle: Dictionary=Sim.run_battle({"db":ctx.db,"sim":setup.value,"seed":generated.value.seed,"maxSteps":5000,"players":{"player":{"kind":"script","commands":[]},"enemy":{"kind":"script","commands":[]}}})
	if not battle.ok: return battle
	if battle.value.result==null: return Result.failure("short battle not complete: "+str(battle.value.stopped))
	print("OPS_SHORT battle result rounds=",battle.value.result.rounds," hash=",battle.value.result.log.hash)
	var applied: Dictionary=Sortie.apply_sortie_result(state,ctx,sortie,battle.value.result)
	return {"ok":true,"result":battle.value.result} if applied.ok else applied

static func _run(t: RefCounted) -> bool:
	print("OPS_SHORT load")
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"real base loads")
	if not loaded.errors.is_empty(): return false
	print("OPS_SHORT begin")
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(loaded.db,loaded.world,"start/default",5)
	t.ok(created.ok,"real campaign begins "+str(created.get("error","")))
	if not created.ok: return false
	var runner: RefCounted=Campaign.new()
	runner.options={"db":loaded.db,"world":loaded.world,"start":"default","seed":5,"policy":"idle","stateCacheOwnership":"runner","battle":_battle}
	runner.state=created.value; runner.first_day=runner.state.clock.day
	created["value"]=null
	var calendar: Dictionary=loaded.world.require_def("calendar",runner.state.calendar)
	if not calendar.ok: t.ok(false,"campaign calendar"); return false
	runner.period=calendar.value.daysPerMonth; runner.target=runner.first_day
	for index: int in range(8):
		if runner.state.pendingChoices.is_empty(): break
		var chosen: Dictionary=runner._execute({"v":"choose","choice":1})
		t.ok(chosen.get("ok",false) and chosen.get("value",{}).get("ok",false),"opening command "+str(index)+" "+str(chosen.get("error","")))
		if not chosen.get("ok",false) or not chosen.get("value",{}).get("ok",false): return false
	t.eq(runner.state.pendingChoices.size(),0,"opening choices complete")
	if not runner.state.pendingChoices.is_empty(): return false
	var state: Dictionary=runner.state
	var mechs: Array=state.hangar.bays.filter(func(id: Variant) -> bool: return id!=null)
	var people: Array=state.roster.persons.keys(); people.sort()
	people=people.filter(func(id: String) -> bool: return state.roster.employment.get(id,{}).get("role")=="pilot")
	t.ok(not mechs.is_empty() and not people.is_empty(),"real pilot and mech available")
	if mechs.is_empty() or people.is_empty(): return false
	var seats: Array=state.mechs[mechs[0]].seats.keys(); seats.sort()
	seats=seats.filter(func(id: String) -> bool: return id.contains("pilot"))
	if seats.is_empty(): t.ok(false,"real pilot seat"); return false
	state={}
	print("OPS_SHORT sortie command")
	var performed: Dictionary=runner._execute({"v":"sortie","sortie":{"units":[{"mech":mechs[0],"seats":{seats[0]:people[0]},"controlMode":"pilot"}]}})
	t.ok(performed.get("ok",false) and performed.get("value",{}).get("ok",false),"formal sortie command "+str(performed.get("error",performed.get("value",{}).get("error",""))))
	if not performed.get("ok",false) or not performed.get("value",{}).get("ok",false): return false
	var record: Dictionary=runner.commands[-1].get("battle",{})
	t.ok(record.has("result") and record.result.rounds>0 and record.result.log.events>0,"actual battle result recorded")
	if not record.has("result"): return false
	t.ok(runner.state.log.any(func(event: Dictionary) -> bool: return event.type=="BattleResolved" and event.payload.hash==record.result.log.hash),"battle hash applied to campaign log")
	var before: Dictionary=Save.campaign_hash(runner.state)
	if not before.ok: t.ok(false,"post-battle state hash"); return false
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(runner.state,loaded.db,loaded.world)
	var duplicate: Dictionary=Sortie.apply_sortie_result(runner.state,ctx,record.sortie,record.result)
	t.ok(duplicate.ok,"duplicate battle result accepted without another application")
	t.eq(Save.campaign_hash(runner.state),before,"duplicate result leaves complete state hash unchanged")
	print("OPS_SHORT save")
	var blob: Dictionary=Save.create_campaign_blob("default",5,runner.commands,runner.state)
	if not blob.ok: t.ok(false,"campaign blob "+blob.error); return false
	var encoded: Dictionary=Save.serialize_campaign(blob.value)
	if not encoded.ok: t.ok(false,"campaign serialize "+encoded.error); return false
	var path: String="res://.godot-tools/ops/short-campaign.json"
	var file: FileAccess=FileAccess.open(path,FileAccess.WRITE)
	if file==null: t.ok(false,"repo-local campaign save file"); return false
	file.store_string(encoded.value); file.close()
	var wire: String=FileAccess.get_file_as_string(path)
	t.eq(wire,encoded.value,"saved file exact wire text")
	t.ok(Save.parse_campaign(wire).ok,"saved campaign parses")
	print("OPS_SHORT load saved campaign")
	var calls: Dictionary={"count":0}
	var restored: Dictionary=Save.load_campaign(loaded.db,loaded.world,wire,func(_s: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		calls.count+=1; return Result.failure("recorded battle must not rerun"))
	t.ok(restored.ok,"recorded campaign restores "+str(restored.get("error","")))
	t.eq(calls.count,0,"load consumes recorded result without rerunning battle")
	if restored.ok:
		Compare.compare(t,restored.value,runner.state,"restored complete state RNG events and aliases")
		t.eq(Save.campaign_hash(restored.value),before,"restored full state hash")
		Actors.forget_state_cache(restored.value,loaded.world)
	Actors.forget_state_cache(runner.state,loaded.world)
	print("OPS_SHORT done")
	return true
