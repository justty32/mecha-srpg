extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Policies=preload("res://game/ops/sim/policies.gd")
const Commands=preload("res://game/ops/time/commands.gd")

static func _fixture(t: Variant,loaded: Dictionary) -> Dictionary:
	var result:=Fixture.create(loaded)
	t.ok(result.ok,"policy exact source fixture")
	return result.value if result.ok else {}

static func _port(f: Dictionary,id: String) -> bool:
	var result: Dictionary=load("res://game/ops/war/loc.gd").place_loc(f.s,f.ctx,id)
	if not result.ok: return false
	f.s.ship["pos"]=result.value; f.s.ship["drifting"]=false
	return true

static func _command(t: Variant,f: Dictionary,policy: String="greedy") -> Dictionary:
	var copied_before: Dictionary=Clone.clone_value(f.s)
	t.ok(copied_before.ok,"full graph fixture clone before")
	if not copied_before.ok: return {}
	var before: Dictionary=copied_before.value
	var policy_script: GDScript=Policies
	var result: Dictionary=policy_script.call(policy,f.s,f.ctx)
	t.ok(result.ok,"policy result "+policy)
	Compare.compare(t,f.s,before,"policy full state RNG purity "+policy)
	return result.value if result.ok else {}

static func run(t: Variant) -> bool:
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"policy cases true content")
	if not loaded.errors.is_empty(): return true
	for method: String in ["_travel","_draws","_mood","_structural","_damage","_repair","_procurement"]:
		if load("res://tests/godot/ops/sim/policy_cases.gd").call(method,t,loaded)!=true: return false
	return load("res://tests/godot/ops/sim/policy_encounters.gd").run(t,loaded)

static func _travel(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	f.s["contracts"]={}; f.s["pendingChoices"]=[]; f.s.erase("pendingBattle")
	f.s.ship.pos["cell"]={"x":131,"y":91}; f.s.ship["drifting"]=true
	t.ok(_command(t,f).get("v")!="sortie","greedy does not invent wilderness battle")
	if not _port(f,"place/dhaka"): return false
	f.s.ship.fuel["cur"]=2; f.s.ledger.balances["stock:fuel"]=2
	var command:=_command(t,f)
	t.eq(command.get("v"),"trade","greedy low fuel trades at market")
	if command.is_empty(): return true
	var out:=Commands.apply_command(f.s,loaded.db,loaded.world,command)
	t.ok(out.result.ok,"greedy market fuel purchase command")
	t.ok(out.state.ship.fuel.cur>2 and out.state.ledger.balances.cash<f.s.ledger.balances.cash,"fuel purchase uses cash")
	f.s.ship.fuel["cur"]=f.s.ship.fuel.max; f.s.ledger.balances["stock:fuel"]=f.s.ship.fuel.max
	command=_command(t,f,"random")
	t.eq(command.get("v"),"sail","random supplied ship sails")
	if command.is_empty(): return true
	var voyage:=Commands.apply_command(f.s,loaded.db,loaded.world,command)
	t.ok(voyage.result.ok and voyage.state.ship.has("path"),"random voyage accepted")
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(voyage.state,loaded.db,loaded.world)
	t.eq(Policies.random(voyage.state,ctx),{"ok":true,"value":{"v":"wait","days":1}},"random voyage waits")
	return true

static func _draws(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	if not _port(f,f.contract.target.place): return false
	var battle: Dictionary={"winner":null,"reason":"timeout","rounds":3,"units":[],"persons":[],"loot":[],"log":{"events":1,"hash":"manual-battle"}}
	var apply: Script=load("res://game/ops/sortie/apply.gd")
	t.ok(apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"first timeout applies")
	t.eq(f.contract.consecutiveDraws,1,"first draw count")
	t.eq(_command(t,f).get("v"),"sortie","one timeout still deploys")
	t.ok(apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"same timeout reapply")
	t.eq(f.contract.consecutiveDraws,1,"same timeout not counted twice")
	var second: Dictionary=f.sortie.duplicate(); second["id"]="second-draw"
	t.ok(apply.apply_battle_result(f.s,f.ctx,second,battle).ok,"second timeout applies")
	t.eq(f.contract.consecutiveDraws,2,"second draw count")
	var command:=_command(t,f)
	t.eq(command,{"v":"drop","contract":f.contract.id},"two draws drop contract")
	var dropped:=Commands.apply_command(f.s,loaded.db,loaded.world,command)
	t.ok(dropped.result.ok,"drop accepted")
	t.eq(dropped.state.contracts[f.contract.id].status,"cancelled","drawn contract cancelled")
	return true

static func _mood(t: Variant,loaded: Dictionary) -> bool:
	for mood in [-2,-1,0]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		if not _port(f,f.contract.target.place): return false
		for employment: Dictionary in f.s.roster.employment.values(): employment["mood"]=mood
		var command:=_command(t,f)
		t.eq(command.get("v"),"sail" if mood<0 else "sortie","greedy morale threshold "+str(mood))
		if command.get("v")=="sail": t.ok(loaded.world.all("market").any(func(m: Dictionary) -> bool: return m.place==command.to),"shaken crew returns to market")
	return true

static func _structural(t: Variant,loaded: Dictionary) -> bool:
	for ratio in [0.5,0.51]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		if not _port(f,f.contract.target.place): return false
		f.s.hangar["bays"]=[f.mech]
		var frame: Dictionary=loaded.db.require_def("frame",f.s.mechs[f.mech].frame)
		if not frame.ok: t.ok(false,"source policy frame"); return true
		var body: Dictionary=loaded.db.require_def("bodyplan",frame.value.bodyPlan)
		if not body.ok: t.ok(false,"source policy bodyplan"); return true
		var chosen: Dictionary={}; var layer: int=-1
		for part: Dictionary in body.value.parts:
			for i in part.layers.size():
				if part.layers[i].get("structural",false): chosen=part; layer=i; break
			if layer>=0: break
		if layer<0: t.ok(false,"source structural layer exists"); return true
		f.s.mechs[f.mech].parts[chosen.id].layers[layer]["hp"]=chosen.layers[layer].hp*ratio
		f.s.jobs.append({"id":"await-repair","kind":"repair","target":f.mech,"part":chosen.id,"layer":layer,"needHours":2,"doneHours":0,"materials":{},"paid":false,"priority":0})
		t.eq(_command(t,f).get("v"),"wait" if ratio<=0.5 else "sortie","structural half health threshold "+str(ratio))
	return true

static func _damage(t: Variant,loaded: Dictionary) -> bool:
	for damage in ["torso","legs","right-arm","weapon","ammo","empty","working"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		if not _port(f,f.contract.target.place): return false
		var unit: Dictionary=f.s.mechs[f.mech]
		if damage in ["right-arm","weapon","ammo","empty"]: f.ctx["db"]=Fixture.without_innate(loaded.db,unit.frame)
		if damage=="ammo": unit.pools["ammo-30"]["cur"]=0
		elif damage=="empty": unit.parts["right-arm"].components["right-weapon"]=null
		elif damage=="weapon": unit.parts["right-arm"].layers[-1]["hp"]=0; unit.parts["right-arm"].layers[-1]["broken"]=true
		elif damage!="working": unit.parts[damage]["broken"]=true
		if damage=="working": f.s.jobs.append({"id":"working","kind":"repair","target":f.mech,"part":"torso","layer":0,"needHours":2,"doneHours":1,"materials":{},"paid":true,"priority":0})
		var command:=_command(t,f)
		t.eq(command.get("v"),"sortie","other mech still deploys "+damage)
		if command.get("v")=="sortie": t.ok(not command.sortie.units.is_empty() and command.sortie.units.all(func(u: Dictionary) -> bool: return u.mech!=f.mech),"damaged mech excluded "+damage)
		f.s.hangar["bays"]=[f.mech]
		var returning:=_command(t,f)
		t.eq(returning.get("v"),"sail","only damaged mech returns to supply "+damage)
		if returning.get("v")=="sail": t.ok(loaded.world.all("market").any(func(m: Dictionary) -> bool: return m.place==returning.to),"damage supply destination "+damage)
		t.ok(Commands.apply_command(f.s,f.ctx.db,loaded.world,returning).result.ok,"damage supply command accepted "+damage)
	return true

static func _repair(t: Variant,loaded: Dictionary) -> bool:
	for hp in [25,0]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		f.s.hangar["bays"]=[f.mech]; f.s["contracts"]={}
		f.s.mechs[f.mech].parts.legs.layers[0]["hp"]=hp; f.s.mechs[f.mech].parts.legs["broken"]=hp==0
		var command:=_command(t,f)
		t.eq(command,{"v":"queue","job":{"kind":"rebuild" if hp==0 else "repair","target":f.mech,"part":"legs","layer":0}},"policy exact repair/rebuild job "+str(hp))
		var queued:=Commands.apply_command(f.s,loaded.db,loaded.world,command)
		t.ok(queued.result.ok,"policy queue accepted")
		t.eq(queued.state.jobs.size(),1,"policy queues one job")
		if queued.state.jobs.is_empty(): continue
		t.ok(queued.state.jobs[0].needHours>0 and queued.state.jobs[0].materials.values().any(func(n: Variant) -> bool: return n>0),"policy queue uses real cost and hours")
		f["s"]=queued.state; f["ctx"]=load("res://game/ops/content/start.gd").create_ops_ctx(f.s,loaded.db,loaded.world)
		t.ok(_command(t,f).get("v")!="queue","policy repair not queued twice")
	return true

static func _procurement(t: Variant,loaded: Dictionary) -> bool:
	return load("res://tests/godot/ops/sim/policy_procurement.gd").run(t,loaded)
