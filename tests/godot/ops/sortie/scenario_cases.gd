extends RefCounted
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Generate=preload("res://game/ops/sortie/scenario.gd")
const Sim=preload("res://game/sim/run.gd")
const PB=preload("res://game/rules/index.gd")
const Clone=preload("res://game/core/clone_state.gd")

static func _fixture(t: Variant,loaded: Dictionary) -> Dictionary:
	var result:=Fixture.create(loaded); t.ok(result.ok,"scenario original fixture")
	return result.value if result.ok else {}

static func _scenario(t: Variant,f: Dictionary) -> Dictionary:
	var result:=Generate.generate_scenario(f.s,f.ctx,f.sortie); t.ok(result.ok,"scenario generates")
	return result.value if result.ok else {}

static func _sim(t: Variant,f: Dictionary,sc: Dictionary) -> Dictionary:
	var result:=Sim.scenario_to_setup(f.ctx.db,sc,sc.seed); t.ok(result.ok,"scenario materializes")
	return result.value if result.ok else {}

static func _key(c: Dictionary) -> String: return "%s,%s"%[c.x,c.y]
static func _edges(height: int,x: int) -> Array:
	var cells: Array=[]
	for y in height: cells.append({"x":x,"y":y})
	return cells

static func run(t: Variant,loaded: Dictionary) -> bool:
	var script: GDScript=load("res://tests/godot/ops/sortie/scenario_cases.gd")
	for method: String in ["_reachable","_phases","_materialize","_deterministic","_hold_params","_beasts","_exits","_intercept","_operations"]:
		if script.call(method,t,loaded)!=true: return false
	return true

static func _reachable(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var seal: Dictionary=loaded.world.require_def("contract","contract/seal")
	if not seal.ok: return false
	f.contract["template"]=seal.value.id; f.contract.target.snapshot["depth"]="core"
	var sc:=_scenario(t,f)
	if sc.is_empty(): return true
	var sim:=_sim(t,f,sc)
	if sim.is_empty(): return true
	var holds: Array=sc.objectives.filter(func(o: Dictionary) -> bool: return o.kind=="hold")
	t.ok(not holds.is_empty(),"seal hold objective exists")
	if holds.is_empty(): return true
	var zone: Array=holds[0].params.zone
	t.ok(not zone.is_empty(),"seal hold zone nonempty")
	t.ok(zone.all(func(c: Dictionary) -> bool: return not sim.setup.units.any(func(u: Dictionary) -> bool: return u.owner=="enemy" and u.pos==c)),"seal hold zone avoids actual enemy initial cells")
	var terrain: Dictionary={}
	for c: Dictionary in sim.setup.map.cells:
		var definition: Dictionary=loaded.db.require_def("terrain",c.terrain)
		if not definition.ok: return false
		terrain[_key(c.at)]=definition.value
	var reached: Dictionary={}; var queue: Array=[]
	for unit: Dictionary in sim.setup.units:
		if unit.owner=="player": queue.append(unit.pos); reached[_key(unit.pos)]=true
	var i:=0
	while i<queue.size():
		var at: Dictionary=queue[i]; i+=1
		for dx in range(-1,2):
			for dy in range(-1,2):
				var c: Dictionary={"x":at.x+dx,"y":at.y+dy}; var key:=_key(c)
				if terrain.get(key)==null or terrain[key].moveCost.get("leg")==null or reached.has(key): continue
				reached[key]=true; queue.append(c)
	t.ok(zone.all(func(c: Dictionary) -> bool: return reached.has(_key(c))),"seal hold zone reachable by passable terrain")
	return true

static func _phases(t: Variant,loaded: Dictionary) -> bool:
	for template: String in ["contract/clear","contract/seal"]:
		for phase: String in ["opening","anchored"]:
			var f:=_fixture(t,loaded)
			if f.is_empty(): return true
			var definition: Dictionary=loaded.world.require_def("contract",template)
			if not definition.ok: return false
			f.contract["template"]=definition.value.id; f.contract.target.snapshot["depth"]="core"; f.contract.target.snapshot["phase"]=phase
			if template=="contract/seal": f.s.rifts[f.sortie.rift]["phase"]="anchored" if phase=="opening" else "opening"
			var sc:=_scenario(t,f)
			if sc.is_empty(): return true
			var sim:=_sim(t,f,sc)
			if sim.is_empty(): return true
			var family: Dictionary=loaded.world.require_def("rift","rift/insect")
			if not family.ok: return false
			t.eq(sc.slots.enemy.units.any(func(u: Dictionary) -> bool: return u.get("monster")==family.value.anchor),phase!="opening","snapshot determines anchor presence "+template+phase)
			if phase=="opening": Compare.compare(t,sc.objectives.map(func(o: Dictionary) -> Array: return [o.for,o.kind]),[["player","eliminate"],["enemy","eliminate"]],"opening uses eliminate objectives "+template)
			elif template=="contract/seal": t.ok(sc.objectives.any(func(o: Dictionary) -> bool: return o.for=="player" and o.kind=="hold"),"anchored seal holds")
			else:
				var kill: Array=sc.objectives.filter(func(o: Dictionary) -> bool: return o.for=="player" and o.kind=="killTarget")
				t.ok(not kill.is_empty(),"anchored clear kill objective")
				if kill.is_empty(): continue
				var index: int=sc.slots.enemy.units.find_custom(func(u: Dictionary) -> bool: return u.get("monster")==family.value.anchor)
				t.eq(kill[0].params.unit,"enemy-%s"%index,"kill objective maps anchor ID")
				t.ok(sim.setup.units.any(func(u: Dictionary) -> bool: return u.id==kill[0].params.unit),"anchor target materialized")
	return true

static func _materialize(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var sc:=_scenario(t,f)
	if sc.is_empty(): return true
	var sim:=_sim(t,f,sc)
	if sim.is_empty(): return true
	for owner: String in ["player","enemy"]: t.ok(sim.setup.units.any(func(u: Dictionary) -> bool: return u.owner==owner),"scenario materializes faction "+owner)
	var battle: Dictionary=PB.create_battle(loaded.db,sim.setup,sc.seed)
	t.ok(battle.get("ok")!=false,"scenario creates battle")
	if battle.get("ok")==false: return true
	t.eq(battle.map.terrain.size(),sim.setup.map.width*sim.setup.map.height,"dense terrain has complete area")
	t.ok(not sc.mapDef.get("features",[]).is_empty(),"source battlefield features retained")
	for feature: Dictionary in sc.mapDef.get("features",[]):
		var terrain: Dictionary=loaded.db.require_def("terrain",feature.terrain)
		if not terrain.ok: return false
		t.eq(battle.map.terrain[int(feature.at.y*battle.map.width+feature.at.x)],terrain.value.id,"feature terrain overlay")
		var hp: Variant=feature.get("hp",terrain.value.destructible.hp) if terrain.value.get("destructible") else null
		t.eq(battle.map.featureHp.get(_key(feature.at)),hp,"feature hp overlay")
	t.ok(sc.objectives.any(func(o: Dictionary) -> bool: return o.kind=="killTarget" and o.for=="player"),"clear target objective preserved")
	return true

static func _deterministic(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var copied:=Clone.clone_value(f.s)
	if not copied.ok: t.ok(false,"deterministic state clone"); return true
	var before: Dictionary=f.s.rng.duplicate()
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(copied.value,loaded.db,loaded.world)
	Compare.compare(t,Generate.generate_scenario(f.s,f.ctx,f.sortie),Generate.generate_scenario(copied.value,ctx,f.sortie),"same state and RNG full scenario equality")
	t.eq(f.s.rng,copied.value.rng,"same generated RNG state")
	t.ok(f.s.rng!=before,"generation consumes RNG")
	return true

static func _hold_params(t: Variant,loaded: Dictionary) -> bool:
	for params: Dictionary in [{"rounds":5},{"rounds":5,"role":"anchor"},{"rounds":5,"zone":[{"x":2,"y":1}]}]:
		for staged: bool in [false,true]:
			var f:=_fixture(t,loaded)
			if f.is_empty(): return true
			var definition: Dictionary=loaded.world.require_def("contract","contract/seal")
			if not definition.ok: return false
			var template: Dictionary=definition.value.duplicate(true); template["objectives"]=[{"kind":"hold","params":params}]
			if staged: template["stages"]=[{"objectives":template.objectives}]
			t.ok(Fixture.world_overlay(f.ctx,{"contract":{template.id:template}},true).ok,"hold overlay fixture")
			f.contract["template"]=template.id; f.contract["stageIdx"]=0
			var sc:=_scenario(t,f)
			if sc.is_empty(): return true
			var holds: Array=sc.objectives.filter(func(o: Dictionary) -> bool: return o.kind=="hold")
			if holds.is_empty(): t.ok(false,"custom hold exists"); continue
			var hold: Dictionary=holds[0]
			if params.has("zone"): Compare.compare(t,hold.params.zone,params.zone,"explicit hold zone retained")
			else: t.ok(not hold.params.zone.is_empty() and hold.params.zone.all(func(c: Dictionary) -> bool: return c not in sc.ops.map.deployZones.enemy),"missing hold zone generated away from enemy deployment")
			t.eq(hold.params.rounds,5,"hold rounds preserved"); Compare.compare(t,template.objectives[0].params,params,"hold content remains unchanged")
	return true

static func _beasts(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var built: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_mech(loaded.db,"beast-sortie","frame/bio-mite",{"restraint":"component/shell-pin-restraint"})
	if not built.ok: t.ok(false,"instinct original beast"); return true
	var admitted: Dictionary=load("res://game/ops/crew/restraint.gd").admit_beast(f.s,f.ctx,built.value)
	t.ok(admitted.ok and admitted.value,"instinct beast admitted")
	if not admitted.ok or not admitted.value: return true
	f.sortie["units"]=[{"mech":built.value.id,"seats":{},"controlMode":"instinct"}]
	var values: Array=[]
	for wear in [0,70]:
		f.s.restraint.beasts[built.value.id]["wear"]=wear
		var sc:=_scenario(t,f)
		if sc.is_empty(): return true
		var sim:=_sim(t,f,sc)
		if sim.is_empty(): return true
		var run_result:=Sim.run_battle({"db":loaded.db,"sim":sim,"seed":sc.seed,"maxSteps":0})
		if not run_result.ok: t.ok(false,"instinct initialized battle"); return true
		values.append(run_result.value.state.units["player-0"].pools.instinct.cur)
	t.eq(values[1]-values[0],10,"wear 70 starts instinct ten above wear zero")
	f=_fixture(t,loaded)
	if f.is_empty(): return true
	built=load("res://game/ops/content/instantiate.gd").instantiate_mech(loaded.db,"corpse-sortie","frame/corpse-mite")
	if not built.ok: return false
	f.s.mechs[built.value.id]=built.value; f.s.restraint.slots[0]=built.value.id
	f.s.restraint.beasts[built.value.id]={"mech":built.value.id,"kind":"corpse","wear":0,"vitality":0,"bond":{}}
	f.sortie["units"]=[{"mech":built.value.id,"seats":{"pilot":f.person},"controlMode":"pilot"}]
	t.eq(load("res://game/ops/sortie/validate.gd").validate_sortie(f.s,f.ctx,f.sortie),{"ok":true},"corpse with pilot valid")
	f.s.restraint.beasts[built.value.id]["kind"]="live"
	var frame: Dictionary=loaded.db.require_def("frame","frame/bio-mite")
	if not frame.ok: return false
	built.value["frame"]=frame.value.id
	t.eq(load("res://game/ops/sortie/validate.gd").validate_sortie(f.s,f.ctx,f.sortie),{"ok":false,"error":"captured-requires-instinct"},"live captured beast rejects occupied pilot")
	return true

static func _exits(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var sc:=_scenario(t,f)
	if sc.is_empty(): return true
	var map: Dictionary=sc.ops.map
	Compare.compare(t,map.exitsBySlot.player,map.exits,"player original exit preserved")
	Compare.compare(t,map.exitsBySlot.enemy,_edges(map.height,map.width-1),"enemy opposite edge")
	var reserved: Array=[]
	for cells: Array in map.deployZones.values()+map.exitsBySlot.values(): reserved.append_array(cells)
	for object: Dictionary in map.get("objects",[]):
		if object.id.begins_with("ops:"): t.ok(object.at not in reserved,"interactive object avoids deployment and exits")
	var sim:=_sim(t,f,sc)
	if not sim.is_empty(): Compare.compare(t,sim.setup.map.exitsBySlot,map.exitsBySlot,"materialized slot exits preserved")
	return true

static func _intercept(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	f.s.ship["pos"]=f.sortie.loc.duplicate(true)
	var faction: String=""
	for id: String in f.s.factions:
		if not f.s.factions[id].get("forces",{}).get("units",[]).is_empty(): faction=id; break
	if faction=="": t.ok(false,"intercept original faction force exists"); return true
	var base: Dictionary={"id":"exit-enemy","kind":"force","faction":faction,"pos":f.s.ship.pos.duplicate(true),"mp":60,"str":30,"stance":"hostile","goal":{"type":"idle"},"born":0,"flags":[]}
	var third: Dictionary=base.duplicate(true); third.merge({"id":"third","kind":"swarm","faction":"third-faction","swarm":{"rift":"rift-test","family":"insect","grades":["D"]},"str":10},true)
	var ally: Dictionary=base.duplicate(true); ally.merge({"id":"ally","kind":"band","stance":"friendly"},true)
	f.s["actors"]={base.id:base,"third":third,"ally":ally}
	var input: Dictionary=f.sortie.duplicate(); input.merge({"contract":preload("res://game/core/undefined.gd").value(),"rift":preload("res://game/core/undefined.gd").value(),"trigger":"intercept","actors":[base.id,"third","ally"]},true)
	var a:=Clone.clone_value(f.s); var b:=Clone.clone_value(f.s)
	if not a.ok or not b.ok: t.ok(false,"intercept source state clones"); return true
	var first:=Generate.generate_scenario(a.value,load("res://game/ops/content/start.gd").create_ops_ctx(a.value,loaded.db,loaded.world),input)
	var second:=Generate.generate_scenario(b.value,load("res://game/ops/content/start.gd").create_ops_ctx(b.value,loaded.db,loaded.world),input)
	t.ok(first.ok and second.ok,"intercept both scenarios generate")
	if not first.ok or not second.ok: return true
	Compare.compare(t,first.value,second.value,"intercept deterministic full scenario graph")
	var sc: Dictionary=first.value; var map: Dictionary=sc.ops.map; var sim:=_sim(t,f,sc)
	if sim.is_empty(): return true
	t.ok(not sc.slots.third.units.is_empty() and not sc.slots.ally.units.is_empty(),"intercept third party and allies materialize")
	Compare.compare(t,map.exitsBySlot.ally,map.exitsBySlot.player,"intercept allies follow player exit")
	Compare.compare(t,map.exitsBySlot.player,_edges(map.height,0),"intercept player left edge"); Compare.compare(t,map.exitsBySlot.enemy,_edges(map.height,map.width-1),"intercept enemy right edge")
	t.ok(not map.exitsBySlot.has("third") and not sim.setup.map.exitsBySlot.third.is_empty(),"third exit derived only by setup")
	for cells: Array in sim.setup.map.exitsBySlot.values(): t.ok(cells.all(func(c: Dictionary) -> bool: return c.x>=0 and c.x<map.width and c.y>=0 and c.y<map.height),"intercept exits in expanded map")
	return true

static func _operations(t: Variant,loaded: Dictionary) -> bool:
	for command: String in ["independent","attached","mixed"]:
		var created:=Fixture.merc_create(loaded)
		if not created.ok: t.ok(false,"operation source fixture"); return true
		var f: Dictionary=created.value; f.c.merc.terms["command"]=command
		var sortie:=Fixture.merc_sortie(f)
		if not sortie.ok: t.ok(false,"operation source sortie"); return true
		var prepared: Dictionary=load("res://game/ops/sortie/run.gd").sortie_battle_setup(f.s,f.ctx,sortie.value)
		t.ok(prepared.ok,"operation setup "+command)
		if not prepared.ok: continue
		var attached: Array=prepared.sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id.ends_with("/attached"))
		t.eq(not attached.is_empty(),command!="independent","operation attached unit policy "+command); t.ok(attached.size()<=3,"operation attached maximum three")
		t.eq(prepared.scenario.slots.has("ally"),command!="attached","operation allied slot policy "+command)
		if command!="attached": t.eq(prepared.scenario.slots.player.allies,["ally"],"player allied relation"); t.eq(prepared.scenario.slots.ally.allies,["player"],"ally reciprocal relation")
		var ids: Dictionary={}
		for unit: Dictionary in prepared.sim.setup.units: ids[unit.id]=true
		t.eq(ids.size(),prepared.sim.setup.units.size(),"operation unit IDs unique"); t.ok(ids.has(sortie.value.units[0].mech),"operation player mech ID aligned")
		t.ok(attached.all(func(u: Dictionary) -> bool: return not u.get("persons",[]).is_empty()),"attached units have persons")
		if command=="independent":
			prepared.sim.setup["maxRounds"]=1
			var battle:=Sim.run_battle({"db":loaded.db,"sim":prepared.sim,"seed":prepared.seed})
			t.ok(battle.ok and battle.value.result!=null,"operation true sim boundary yields result")
			if battle.ok and battle.value.result!=null: t.ok(battle.value.result.units.any(func(u: Dictionary) -> bool: return u.state.owner=="ally"),"BattleResult contains allies"); t.eq(battle.value.result.units.size(),prepared.sim.setup.units.size(),"BattleResult contains every initial unit")
	for kind: String in ["seize","escort","relic-hunt"]:
		var created:=Fixture.merc_create(loaded)
		if not created.ok: return false
		var f: Dictionary=created.value; f.c.merc.terms["command"]="independent"
		var definition: Dictionary=loaded.world.require_def("operation","operation/"+kind)
		if not definition.ok: return false
		f.op["def"]=definition.value.id; f.op.force["units"]=[{"model":f.model,"count":200,"readiness":1}]
		var sortie:=Fixture.merc_sortie(f)
		if not sortie.ok: return false
		var copied:=Clone.clone_value(f.s)
		if not copied.ok: return false
		var sc:=Generate.generate_scenario(f.s,f.ctx,sortie.value)
		var again:=Generate.generate_scenario(copied.value,load("res://game/ops/content/start.gd").create_ops_ctx(copied.value,loaded.db,loaded.world),sortie.value)
		t.ok(sc.ok and again.ok,"large operation scenario "+kind)
		if not sc.ok or not again.ok: continue
		Compare.compare(t,sc.value,again.value,"large operation deterministic "+kind)
		var map: Dictionary=sc.value.ops.map; var player_x: int=0 if kind=="seize" else map.width-1
		t.ok(map.height>=sc.value.slots.ally.units.size() and map.height>=50,"operation expands to all allied units "+kind)
		Compare.compare(t,map.exits,_edges(map.height,player_x),"operation mission exit direction "+kind)
		Compare.compare(t,map.exitsBySlot.player,map.exits,"operation player exits "+kind); Compare.compare(t,map.exitsBySlot.ally,map.exits,"operation ally exits "+kind)
		Compare.compare(t,map.exitsBySlot.enemy,_edges(map.height,map.width-1-player_x),"operation enemy opposite exits "+kind)
		for cells: Array in map.exitsBySlot.values(): t.ok(cells.all(func(c: Dictionary) -> bool: return c.x>=0 and c.x<map.width and c.y>=0 and c.y<map.height),"large operation all exits in map "+kind)
		if kind!="seize": t.ok(sc.value.objectives.any(func(o: Dictionary) -> bool: return o.for=="player" and o.kind in ["escort","reachExit"]),"operation directional objective "+kind)
	return _operation_enemies(t,loaded)

static func _operation_enemies(t: Variant,loaded: Dictionary) -> bool:
	var created:=Fixture.merc_create(loaded)
	if not created.ok: return false
	var f: Dictionary=created.value; f.c.merc.terms["orders"]=[{"kind":"survive","params":{"rounds":2},"optional":true}]
	var sortie:=Fixture.merc_sortie(f)
	if not sortie.ok: return false
	var sc:=Generate.generate_scenario(f.s,f.ctx,sortie.value)
	if not sc.ok: t.ok(false,"optional operation scenario"); return true
	var model: Dictionary=loaded.world.require_def("model",f.model)
	if not model.ok: return false
	t.ok(sc.value.objectives.any(func(o: Dictionary) -> bool: return o.kind=="survive" and o.onComplete=="continue"),"operation orders remain optional")
	t.ok(sc.value.slots.enemy.units.all(func(u: Dictionary) -> bool: return u.mech==model.value.frame),"operation human enemies derive ModelDef frame")
	created=Fixture.merc_create(loaded)
	if not created.ok: return false
	f=created.value; f.op.target.erase("faction"); f.c.target["snapshot"]={"family":"insect","width":"D","depth":"shallow","anchorAge":0,"phase":"opening"}
	sortie=Fixture.merc_sortie(f)
	if not sortie.ok: return false
	var a:=Clone.clone_value(f.s); var b:=Clone.clone_value(f.s)
	if not a.ok or not b.ok: return false
	var first:=Generate.generate_scenario(a.value,f.ctx,sortie.value); var second:=Generate.generate_scenario(b.value,f.ctx,sortie.value)
	t.ok(first.ok and second.ok,"operation monster snapshot generates")
	if first.ok and second.ok: Compare.compare(t,first.value,second.value,"operation monster snapshot deterministic"); t.ok(first.value.slots.enemy.units.all(func(u: Dictionary) -> bool: return u.has("monster")),"operation monster snapshot keeps monster enemies")
	return true
