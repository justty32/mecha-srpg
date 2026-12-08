extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Commands=preload("res://game/ops/time/commands.gd")
const Tick=preload("res://game/ops/time/tick.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")

static func _equal(t: Variant,a: Variant,b: Variant,label: String) -> void:
	Compare.compare(t,a,b,label)

static func run(t: Variant) -> bool:
	var loaded_scripts: Array=[]
	t.ok(Tick.safe_integer(9007199254740991),"time exact maximum safe integer int")
	t.ok(Tick.safe_integer(load("res://game/core/number_text.gd").number("9007199254740991")),"time exact maximum safe integer float")
	t.ok(not Tick.safe_integer(9007199254740992) and not Tick.safe_integer(true),"time rejects unsafe integer and boolean")
	var calls: Dictionary={"dispatch":0}
	var nonpure: Dictionary={"invalid":func() -> void: pass}
	var refused:=Commands.apply_command(nonpure,null,null,{"v":"sortie","sortie":{}},{"battle":func(_s: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		calls["dispatch"]+=1; return {"ok":true}})
	t.eq(refused.result.ok,false,"nonpure campaign state clone rejected")
	t.ok(is_same(refused.state,nonpure),"nonpure rejection returns original state reference")
	t.ok(nonpure.size()==1 and nonpure.invalid is Callable,"nonpure rejection leaves input unchanged")
	t.eq(calls.dispatch,0,"nonpure clone failure never dispatches")
	for file: String in ["time/tick","time/commands","time/index","text/verbs","text/format","text/names","text/rooms","text/templates","text/template_filters","text/resolve","text/tokenize","text/parse","text/render","sortie/outcome","sortie/validate","sortie/run","sortie/scenario","sortie/scenario_people","sortie/scenario_map","sortie/scenario_objectives","sortie/scenario_actors","sortie/scenario_intercept","sortie/operation_scenario","sortie/apply_state","sortie/apply_units","sortie/apply_loot","sortie/apply_rift","sortie/apply","sortie/index"]:
		var path: String="res://game/ops/"+file+".gd"
		print("OPS_TIME_PARSE ",path)
		var script: Variant=load(path); loaded_scripts.append(script)
		t.ok(script is GDScript and script.can_instantiate(),"compile "+file)
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"time true content load")
	if not loaded.errors.is_empty(): return true
	var created: Dictionary=load("res://game/ops/content/start.gd").new_campaign(loaded.db,loaded.world,"start/default",7)
	t.ok(created.ok,"time true campaign creation")
	if not created.ok: return true
	var s: Dictionary=created.value
	if _opening_story(t,loaded)!=true: return false
	if load("res://tests/godot/ops/time/services_cross.gd").run(t,loaded)!=true: return false
	var copied_before: Dictionary=Clone.clone_value(s)
	t.ok(copied_before.ok,"full graph fixture clone before")
	if not copied_before.ok: return true
	var before: Dictionary=copied_before.value
	var denied:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"sail","to":"missing"})
	t.eq(denied.result.ok,false,"invalid sail refused")
	_equal(t,denied.state,before,"refused sail full rollback")
	t.eq(denied.events,[],"refused sail no events")
	var partial:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"sortie","sortie":{}},{"battle":func(state: Dictionary,ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		state.flags["bad"]=1
		ctx.emit.call("Bad",{})
		return {"ok":false,"error":"denied"}})
	_equal(t,partial.state,before,"runner partial mutation rollback")
	t.eq(partial.events,[],"runner partial events rollback")
	_equal(t,s,before,"input unchanged")
	var missing:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"sortie","sortie":{}})
	t.eq(missing.result,{"ok":false,"error":"no-battle-runner"},"missing battle runner")
	for invalid: Variant in [-1,0,1.5,INF,9007199254740992.0]:
		var rejected:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"wait","days":invalid})
		t.eq(rejected.result,{"ok":false,"error":"invalid-days"},"invalid wait "+str(invalid))
		_equal(t,rejected.state,s,"invalid wait rollback")
	var moved:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"wait","days":1})
	t.ok(moved.result.ok,"real wait 1")
	if not moved.result.ok: return true
	var state: Dictionary=moved.state
	var safety:=0
	while not state.pendingChoices.is_empty() and safety<20:
		var copied_frozen: Dictionary=Clone.clone_value(state)
		t.ok(copied_frozen.ok,"full graph fixture clone frozen")
		if not copied_frozen.ok: return true
		var frozen: Dictionary=copied_frozen.value
		var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,loaded.db,loaded.world)
		t.ok(Tick.tick(state,ctx).ok,"blocked tick returns success")
		_equal(t,state,frozen,"pending choice freezes full state RNG")
		var chosen:=Commands.apply_command(state,loaded.db,loaded.world,{"v":"choose","choice":1})
		t.ok(chosen.result.ok,"real choose resumes day")
		if not chosen.result.ok: break
		state=chosen.state; safety+=1
	t.eq(state.clock.day,1,"resume does not advance second day")
	t.eq(state.log.filter(func(e: Dictionary) -> bool: return e.type=="DaySummary").size(),1,"one summary for completed day")
	if FileAccess.file_exists("res://tests/godot/oracles/ops/integration/time/manifest.json"):
		if load("res://tests/godot/ops/time/oracle_suite.gd").run(t)!=true: return false
	else: t.ok(false,"time full source state/event/hash vectors required")
	return true

static func _opening_story(t: Variant,loaded: Dictionary) -> bool:
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(loaded.db,loaded.world,"start/default",5)
	t.ok(created.ok,"opening story begin campaign")
	if not created.ok: return true
	var s: Dictionary=created.value
	var funeral: Dictionary=loaded.world.require_def("event","event/funeral")
	var call: Dictionary=loaded.world.require_def("event","event/credit-call")
	t.ok(funeral.ok and call.ok,"opening story definitions")
	if not funeral.ok or not call.ok: return true
	t.eq(s.clock.day,0,"opening story day zero")
	t.eq(s.pendingChoices[0].get("event") if not s.pendingChoices.is_empty() else null,funeral.value.id,"opening funeral prompt")
	t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type=="EventOffered" and e.payload.get("event")==funeral.value.id),"opening funeral offered event")
	var called: Dictionary={"count":0}
	var denied:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"sortie","sortie":{"units":[]}},{"battle":func(_s: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		called["count"]+=1
		return {"ok":true}})
	t.eq(denied.result,{"ok":false,"error":"pending-choice"},"opening prompt blocks sortie")
	t.eq(called.count,0,"blocked opening never calls battle")
	var chosen:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"choose","choice":1})
	t.ok(chosen.result.ok,"opening funeral choice")
	var state: Dictionary=chosen.state
	t.eq(state.pendingChoices[0].get("event") if not state.pendingChoices.is_empty() else null,call.value.id,"opening credit-call chain")
	for n in 5:
		if state.pendingChoices.is_empty(): break
		chosen=Commands.apply_command(state,loaded.db,loaded.world,{"v":"choose","choice":1})
		t.ok(chosen.result.ok,"opening chained choice")
		state=chosen.state
	t.eq(state.pendingChoices.size(),0,"opening all prompts resolved")
	t.eq(state.clock.day,0,"opening choices keep day zero")
	t.eq(state.flags.get("opening-funeral"),0,"opening flag cleared")
	var next:=Commands.apply_command(state,loaded.db,loaded.world,{"v":"wait","days":1})
	t.ok(next.result.ok,"opening next day")
	t.ok(not next.events.any(func(e: Dictionary) -> bool: return e.type=="EventOffered" and e.payload.get("event")==funeral.value.id),"opening funeral not offered again next day")
	return true
