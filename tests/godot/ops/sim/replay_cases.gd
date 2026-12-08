extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Save=preload("res://game/ops/sim/save.gd")
const Replay=preload("res://game/ops/sim/replay.gd")
const Commands=preload("res://game/ops/time/commands.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")

static func run(t: Variant) -> bool:
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"recorded battle replay real base")
	if not loaded.errors.is_empty(): return true
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(loaded.db,loaded.world,"start/default",5)
	t.ok(created.ok,"recorded replay begin")
	if not created.ok: return true
	var state: Dictionary=created.value
	var commands: Array=[]
	for n in 8:
		if state.pendingChoices.is_empty(): break
		var command: Dictionary={"v":"choose","choice":1}
		var output:=Commands.apply_command(state,loaded.db,loaded.world,command)
		t.ok(output.result.ok,"recording opening choice")
		if not output.result.ok: return true
		commands.append(command); state=output.state
	t.eq(state.pendingChoices.size(),0,"recording opening resolved")
	var copied_settled: Dictionary=Clone.clone_value(state)
	t.ok(copied_settled.ok,"full graph fixture clone settled")
	if not copied_settled.ok: return true
	var settled: Dictionary=copied_settled.value
	var observed: Dictionary={"days":0}
	var short: Dictionary=load("res://game/ops/sim/campaign.gd").run_campaign({"db":loaded.db,"world":loaded.world,"start":"default","seed":5,"months":0,"policy":"idle","onDay":func(_s: Dictionary) -> void: observed["days"]+=1})
	t.ok(short.ok,"zero-month campaign resolves opening")
	if short.ok:
		Compare.compare(t,short.value.state,settled,"campaign same initial policy choices")
		Compare.compare(t,short.value.commands,commands,"campaign opening command records")
		t.eq(observed.days,0,"no day callback at zero months")
		Compare.compare(t,short.value.summary,[],"zero-month summary")
	var mechs: Array=state.hangar.bays.filter(func(id: Variant) -> bool: return id!=null)
	var pilots: Array=state.roster.persons.keys(); pilots.sort()
	pilots=pilots.filter(func(id: String) -> bool: return state.roster.employment.get(id,{}).get("role")=="pilot")
	t.ok(not mechs.is_empty() and not pilots.is_empty(),"recording real formation")
	if mechs.is_empty() or pilots.is_empty(): return true
	var mech: String=mechs[0]
	var seats: Array=state.mechs[mech].seats.keys(); seats.sort()
	seats=seats.filter(func(id: String) -> bool: return id.contains("pilot"))
	t.ok(not seats.is_empty(),"recording pilot seat")
	if seats.is_empty(): return true
	var command: Dictionary={"v":"sortie","sortie":{"units":[{"mech":mech,"seats":{seats[0]:pilots[0]},"controlMode":"pilot"}]}}
	var battle: Dictionary={"winner":"player","reason":"eliminate","rounds":3,"units":[],"persons":[],"loot":[],"log":{"events":0,"hash":"native-recorded-fixed"}}
	var record: Dictionary={}
	var recorder: Callable=func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
		var applied: Dictionary=load("res://game/ops/sortie/run.gd").apply_sortie_result(s,ctx,sortie,battle)
		if not Result.is_ok(applied): return applied
		var recorded_sortie:=Clone.clone_value(sortie)
		if not recorded_sortie.ok: return recorded_sortie
		var recorded_battle:=Clone.clone_value(battle)
		if not recorded_battle.ok: return recorded_battle
		var recorded_rng:=Clone.clone_value(s.rng)
		if not recorded_rng.ok: return recorded_rng
		record.merge({"sortie":recorded_sortie.value,"outcome":{"ok":true},"result":recorded_battle.value,"rng":recorded_rng.value,"effectCounter":s.effectCounter},true)
		return {"ok":true,"result":battle}
	var performed:=Commands.apply_command(state,loaded.db,loaded.world,command,{"battle":recorder})
	t.ok(performed.result.ok,"recorded battle actually applied")
	if not performed.result.ok: return true
	state=performed.state
	var cloned_command:=Clone.clone_value(command)
	t.ok(cloned_command.ok,"recorded input command graph clone")
	if not cloned_command.ok: return true
	var recorded_command: Dictionary=cloned_command.value; recorded_command["battle"]=record; commands.append(recorded_command)
	t.ok(state.log.any(func(e: Dictionary) -> bool: return e.type=="BattleResolved"),"recorded battle event exists")
	var calls: Dictionary={"count":0}
	var forbidden: Callable=func(_s: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
		calls["count"]+=1
		return Result.failure("battle must not rerun")
	var copied_before: Dictionary=Clone.clone_value(commands)
	t.ok(copied_before.ok,"full graph fixture clone before")
	if not copied_before.ok: return true
	var before: Array=copied_before.value
	var replayed:=Replay.replay_campaign(loaded.db,loaded.world,"default",5,commands,forbidden)
	t.ok(replayed.ok,"recorded battle replay")
	if replayed.ok: Compare.compare(t,replayed.value,state,"recorded replay full state RNG events")
	t.eq(calls.count,0,"replay consumes result and never invokes battle")
	Compare.compare(t,commands,before,"replay does not mutate recorded inputs")
	var blob:=Save.create_campaign_blob("default",5,commands,state)
	t.ok(blob.ok,"recorded campaign blob")
	if not blob.ok: return true
	var serialized:=Save.serialize_campaign(blob.value)
	t.ok(serialized.ok,"recorded campaign JSON")
	if not serialized.ok: return true
	var parsed:=Save.parse_campaign(serialized.value)
	t.ok(parsed.ok,"recorded campaign parse")
	if parsed.ok: Compare.compare(t,parsed.value,blob.value,"complete blob JSON round trip")
	var restored:=Save.load_campaign(loaded.db,loaded.world,serialized.value,forbidden)
	t.ok(restored.ok,"recorded campaign load")
	if restored.ok: Compare.compare(t,restored.value,state,"load exact recorded full state")
	t.eq(calls.count,0,"load never invokes battle")
	var wrong: Dictionary=blob.value.duplicate(true); wrong["snapshotHash"]="0000000000000000"
	t.eq(Save.load_campaign(loaded.db,loaded.world,wrong),{"ok":false,"error":"snapshot-hash-mismatch"},"altered save hash rejected")
	var cloned_mismatch:=Clone.clone_value(commands)
	t.ok(cloned_mismatch.ok,"mismatched command graph clone")
	if not cloned_mismatch.ok: return true
	var mismatch: Array=cloned_mismatch.value; mismatch[-1].battle.sortie["id"]="wrong-sortie"
	t.eq(Replay.replay_campaign(loaded.db,loaded.world,"default",5,mismatch),{"ok":false,"error":"battle-record-sortie-mismatch"},"mismatched recorded sortie rejected")
	var cloned_unused:=Clone.clone_value(commands)
	t.ok(cloned_unused.ok,"unused command graph clone")
	if not cloned_unused.ok: return true
	var unused: Array=cloned_unused.value; unused[-1]["v"]="help"
	t.eq(Replay.replay_campaign(loaded.db,loaded.world,"default",5,unused),{"ok":false,"error":"unused-battle-record"},"unused battle record rejected")
	wrong=blob.value.duplicate(true); wrong.commands[-1].battle["effectCounter"]=-1
	var invalid:=Save.serialize_campaign(wrong)
	t.ok(invalid.ok,"invalid counter remains JSON")
	if invalid.ok: t.eq(Save.parse_campaign(invalid.value),{"ok":false,"error":"invalid-campaign-battle-record"},"invalid recorded counter rejected")
	var clean: Dictionary=load("res://game/ops/sim/invariants.gd").check_invariants(state,loaded.world)
	t.ok(clean.ok,"loan checker baseline query")
	if clean.ok: t.eq(clean.value,[],"loan checker baseline clean")
	var copied_poisoned: Dictionary=Clone.clone_value(state)
	t.ok(copied_poisoned.ok,"full graph fixture clone poisoned")
	if not copied_poisoned.ok: return true
	var poisoned: Dictionary=copied_poisoned.value
	poisoned.contracts["checker-loan"]={"id":"checker-loan","template":"base:contract/clear","issuer":"base:faction-ops/migrant-crew","target":{"place":"base:place/dhaka"},"status":"done","terms":{"total":0,"advance":0,"perHead":0},"paidAdvance":true,"heads":{},"offeredDay":0,"deadlineDay":1,"stageIdx":0,"annoyance":0,"settled":true,"loans":["returned-loan"]}
	poisoned.inventory.mechs.append("returned-loan")
	var checked: Dictionary=load("res://game/ops/sim/invariants.gd").check_invariants(poisoned,loaded.world)
	t.ok(checked.ok,"returned loan corruption checker query")
	if checked.ok: t.ok("unreturned loan: checker-loan/returned-loan" in checked.value,"checker catches returned loan reinserted in inventory")
	return true

static func run_ownership(t: Variant) -> bool:
	var fixture: GDScript=load("res://tests/godot/ops/sim/policy_fixture.gd")
	var made: Dictionary=fixture.cache_fixture(t)
	t.ok(made.ok,"owner small real factories")
	if not made.ok: return true
	var f: Dictionary=made.value
	if not fixture.raw_cache_commands(t,f): return true
	if not _strict_checker(t,f): return true
	var actors: GDScript=load("res://game/ops/world/actors.gd")
	var start: GDScript=load("res://game/ops/content/start.gd")
	var campaign: GDScript=load("res://game/ops/sim/campaign.gd")
	var isolated: Dictionary=start.begin_campaign(f.db,f.world,"start/default",19)
	t.ok(isolated.ok,"owner another campaign same world")
	if not isolated.ok: return true
	var seeded: Dictionary=fixture.seed_cache(isolated.value,f.world)
	if not seeded.ok: t.ok(false,"owner isolated seed"); return true
	var retained_world: Dictionary=fixture.cache_world(f)
	if not retained_world.ok: t.ok(false,"owner retain world factory"); return true
	var policy: Callable=func(s: Dictionary,ctx: Dictionary) -> Dictionary:
		var cached: Dictionary=fixture.seed_cache(s,ctx.world)
		return Result.success({"v":"wait","days":1}) if cached.ok else cached
	var options: Dictionary={"db":f.db,"world":f.world,"start":"default","seed":7,"months":2,"policy":policy,"continueAfterEnd":true,"stateCacheOwnership":"runner","onDay":fixture.cache_callback(t,f.world,3)}
	var owned: Dictionary=campaign.run_campaign(options)
	t.ok(owned.ok,"owned formal runner two months")
	if not owned.ok: return true
	fixture.cache_bound(t,f.world,2,"owned runner keeps only isolated and final roots")
	t.ok(fixture.cache_contains(f.world,"depth",isolated.value) and fixture.cache_contains(f.world,"route",isolated.value),"owned runner keeps other same-world campaign")
	t.ok(fixture.cache_contains(f.world,"depth",owned.value.state) and fixture.cache_contains(f.world,"route",owned.value.state),"owned runner final returned state still cached")
	var retained_options: Dictionary=options.duplicate(); retained_options["world"]=retained_world.value; retained_options["stateCacheOwnership"]="retain"; retained_options["onDay"]=fixture.cache_callback(t,retained_world.value)
	var retained: Dictionary=campaign.run_campaign(retained_options)
	t.ok(retained.ok,"retain formal runner same inputs")
	if not retained.ok: return true
	Compare.compare(t,owned.value,retained.value,"owner retain complete state events commands summary graph")
	var owned_hash: Dictionary=Save.campaign_hash(owned.value.state); var retained_hash: Dictionary=Save.campaign_hash(retained.value.state)
	t.ok(owned_hash.ok and retained_hash.ok,"owner both full state hashes")
	if owned_hash.ok and retained_hash.ok: t.eq(owned_hash.value,retained_hash.value,"owner retain exact hash")
	t.ok(retained_world.value.get_meta("actor_depth_cache",[]).size()>2,"retain mode actually retains previous roots")
	actors.forget_state_cache(owned.value.state,f.world)
	for builtin: String in ["idle","greedy","random","merc"]:
		var builtin_options: Dictionary=options.duplicate(); builtin_options["policy"]=builtin; builtin_options["months"]=1; builtin_options["stateCacheOwnership"]="auto"; builtin_options.erase("onDay")
		var output: Dictionary=campaign.run_campaign(builtin_options)
		t.ok(output.ok,"auto exact built-in owner "+builtin)
		if not output.ok: return true
		fixture.cache_bound(t,f.world,2,"auto built-in final-only caches "+builtin)
		t.ok(fixture.cache_contains(f.world,"depth",output.value.state),"built-in final root retained "+builtin)
		actors.forget_state_cache(output.value.state,f.world)
	var captures: Array=[]; var policy_captures: Array=[]
	var custom_options: Dictionary=options.duplicate(); custom_options["months"]=1; custom_options.erase("stateCacheOwnership"); custom_options["onDay"]=fixture.cache_callback(t,f.world,-1,captures)
	custom_options["policy"]=func(s: Dictionary,ctx: Dictionary) -> Dictionary:
		policy_captures.append(s)
		var cached: Dictionary=fixture.seed_cache(s,ctx.world)
		return Result.success({"v":"wait","days":1}) if cached.ok else cached
	var custom: Dictionary=campaign.run_campaign(custom_options)
	t.ok(custom.ok and not captures.is_empty() and not policy_captures.is_empty(),"unknown callbacks actually retain roots")
	if not custom.ok: return true
	for root: Dictionary in captures+policy_captures:
		t.ok(fixture.cache_contains(f.world,"depth",root) and fixture.cache_contains(f.world,"route",root),"auto preserves custom retained callback root")
		actors.forget_state_cache(root,f.world)
	actors.forget_state_cache(custom.value.state,f.world)
	# 此測試現在結束 retain campaign 的所有生命期（包括未傳 callback 的 initial root）。
	for entry: Dictionary in f.world.get_meta("actor_depth_cache",[]).duplicate():
		if not is_same(entry.state,isolated.value): actors.forget_state_cache(entry.state,f.world)
	for failure: String in ["policy","day"]:
		var failing: Dictionary=options.duplicate()
		if failure=="policy":
			failing["policy"]=func(s: Dictionary,ctx: Dictionary) -> Dictionary:
				var cached: Dictionary=fixture.seed_cache(s,ctx.world)
				return Result.failure("owned-policy-failure") if cached.ok else cached
		else: failing["onDay"]=fixture.cache_callback(t,f.world,-1,null,"owned-day-failure")
		t.eq(campaign.run_campaign(failing),{"ok":false,"error":"owned-"+failure+"-failure"},"owned runner cleans failure "+failure)
		fixture.cache_bound(t,f.world,1,"runner failure only isolated root retained")
		t.ok(fixture.cache_contains(f.world,"depth",isolated.value),"runner failure keeps external campaign")
	if not _replay_ownership(t,f,fixture): return true
	if not _start_failure_ownership(t,f,fixture): return true
	if not load("res://tests/godot/ops/sim/golden_owner.gd").run(t,f,fixture): return true
	t.eq(campaign.run_campaign({"months":0,"policy":"idle","stateCacheOwnership":"bad"}),{"ok":false,"error":"invalid-state-cache-ownership"},"owner option validated before DB use")
	return true

static func _replay_ownership(t: Variant,f: Dictionary,fixture: GDScript) -> bool:
	var worlds: Array=[]; var states: Array=[]; var commands: Array=[{"v":"wait","days":1},{"v":"wait","days":1},{"v":"wait","days":1}]
	for mode: String in ["runner","retain"]:
		var world: Dictionary=fixture.cache_world(f)
		if not world.ok: t.ok(false,"replay owner world"); return false
		worlds.append(world.value)
		var output: Dictionary=Replay.replay_campaign(f.db,world.value,"default",7,commands,null,{"stateCacheOwnership":mode})
		t.ok(output.ok,"real replay cache mode "+mode)
		if not output.ok: return false
		states.append(output.value)
	Compare.compare(t,states[0],states[1],"replay owned vs retain complete graphs")
	fixture.cache_bound(t,worlds[0],1,"replay owner final-only bound")
	t.ok(fixture.cache_contains(worlds[0],"depth",states[0]),"replay returns cached final state")
	t.ok(worlds[1].get_meta("actor_depth_cache",[]).size()>1,"replay retain keeps previous states")
	var blob: Dictionary=Save.create_campaign_blob("default",7,commands,states[0])
	if not blob.ok: t.ok(false,"owner load blob hash"); return false
	var restored: Dictionary=Save.load_campaign(f.db,worlds[0],blob.value,null,{"stateCacheOwnership":"runner"})
	t.ok(restored.ok,"owned load success")
	if not restored.ok: return false
	Compare.compare(t,restored.value,states[0],"owned load full state hash checked")
	fixture.cache_bound(t,worlds[0],2,"load keeps both externally returned states")
	blob.value["snapshotHash"]="0000000000000000"
	t.eq(Save.load_campaign(f.db,worlds[0],blob.value,null,{"stateCacheOwnership":"runner"}),{"ok":false,"error":"snapshot-hash-mismatch"},"owned load rejects wrong hash")
	fixture.cache_bound(t,worlds[0],2,"failed load hidden final state removed")
	return true

static func _start_failure_ownership(t: Variant,f: Dictionary,fixture: GDScript) -> bool:
	var start: GDScript=load("res://game/ops/content/start.gd")
	for failure: String in ["event","mp"]:
		var cloned: Dictionary=Clone.clone_value(f.tables)
		if not cloned.ok: t.ok(false,"start failure table clone"); return false
		var tables: Dictionary=cloned.value
		if failure=="event": tables.start["base:start/default"]["events"]=["event/cache-missing"]
		else: tables.actor["base:actor/caravan"]["mp"]=0
		var world: Dictionary=load("res://game/ops/content/worlddb.gd").create_world_db(f.packs,tables)
		if not world.ok: t.ok(false,"start failure world"); return false
		var public_state: Dictionary={}
		if failure=="event":
			var created: Dictionary=start.new_campaign(f.db,world.value,"start/default",7)
			t.ok(created.ok,"public initial state before queued event failure")
			if not created.ok: return false
			public_state=created.value
			var seeded: Dictionary=fixture.seed_cache(public_state,world.value)
			if not seeded.ok: return false
		for attempt in 4:
			var output: Dictionary=start.begin_campaign(f.db,world.value,"start/default",7) if failure=="event" else start.new_campaign(f.db,world.value,"start/default",7)
			t.eq(output,{"ok":false,"error":"missing event: event/cache-missing" if failure=="event" else "mp must be positive and finite"},"Start private failure preserves error "+failure+str(attempt))
			fixture.cache_bound(t,world.value,1 if failure=="event" else 0,"Start private failure root discarded")
			if failure=="event": t.ok(fixture.cache_contains(world.value,"depth",public_state) and fixture.cache_contains(world.value,"route",public_state),"Start failure preserves public A identity")
	return true

static func _strict_checker(t: Variant,f: Dictionary) -> bool:
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(f.db,f.world,"start/default",7)
	if not created.ok: t.ok(false,"strict finite checker legal fixture"); return false
	for bad: Variant in ["0",true,null,preload("res://game/core/undefined.gd").value(),INF,NAN]:
		for field: String in ["mastery","relation","rnd","count","readiness","progress","integer","sinceDay","str","mp"]:
			var cloned: Dictionary=Clone.clone_value(created.value)
			if not cloned.ok: t.ok(false,"strict checker graph clone"); return false
			var s: Dictionary=cloned.value; var label: String=""
			match field:
				"mastery": s.roster.mastery["probe"]={"node":bad}; label="mastery out of range: probe/node"
				"relation": s.factions["a"]={}; s.factions["b"]={}; s["relations"]={"a|b":{"a":"a","b":"b","value":bad}}; label="relation out of range: a|b"
				"rnd": s.factions["probe"]={"rnd":{"points":bad}}; label="rnd points: probe"
				"count","readiness":
					var unit: Dictionary={"count":1,"readiness":1}; unit[field]=bad
					s.factions["probe"]={"forces":{"units":[unit]}}; label="faction force: probe"
				"progress","integer":
					s["operations"]={"probe":{"id":"probe","progress":bad if field=="progress" else 0,"target":{"loc":s.ship.pos},"force":{"units":[] if field=="progress" else [{"count":bad,"readiness":1}]},"mercSlots":[]}}
					label="operation progress: probe" if field=="progress" else "force out of range: probe"
				"sinceDay":
					s.patches["probe"]={"id":"probe","rift":"","origin":"event","depthOverride":"shallow","map":s.ship.pos.map,"cells":[{"x":1,"y":1}],"sinceDay":bad}; s.maps[s.ship.pos.map].blight["1,1"]={"patch":"probe","rift":""}; label="invalid patch: probe"
				"str","mp":
					var id: String=s.actors.keys()[0]; s.actors[id][field]=bad; label="invalid actor: "+id
			var checked: Dictionary=load("res://game/ops/sim/invariants.gd").check_invariants(s,f.world)
			t.ok(checked.ok and label in checked.value,"source Number.isFinite/Integer rejects "+field+" "+str(typeof(bad)))
			load("res://game/ops/world/actors.gd").forget_state_cache(s,f.world)
	load("res://game/ops/world/actors.gd").forget_state_cache(created.value,f.world)
	return true
