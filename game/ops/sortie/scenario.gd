extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Result=preload("res://game/core/result.gd")
const Rng=preload("res://game/core/rng.gd")
const People=preload("res://game/ops/sortie/scenario_people.gd")
const Objectives=preload("res://game/ops/sortie/scenario_objectives.gd")
const Map=preload("res://game/ops/sortie/scenario_map.gd")
const GRADES: Array=["D","C","B","A","S","SS","SSS"]

static func generate_scenario(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
	if sortie.trigger=="operation": return load("res://game/ops/sortie/operation_scenario.gd").generate_operation_scenario(s,ctx,sortie,generate_standard_scenario)
	var scenario:=generate_standard_scenario(s,ctx,sortie)
	if not Result.is_ok(scenario): return scenario
	if not Optional.nullish(sortie,"actors",[]).is_empty():
		var intercepted: Dictionary=load("res://game/ops/sortie/scenario_intercept.gd").intercept_scenario(s,ctx,sortie,scenario.value)
		if not Result.is_ok(intercepted): return intercepted
	return scenario

static func generate_standard_scenario(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
	var contract: Variant=s.contracts.get(Optional.nullish(sortie,"contract",""))
	var template: Variant=null
	if contract!=null:
		var found: Dictionary=ctx.world.require_def("contract",contract.template)
		if not Result.is_ok(found): return found
		template=found.value
	var explicit: Array=template.get("encounter",[]) if template!=null else []
	var hash: int=2166136261
	if contract!=null:
		for ch: String in contract.id:
			# 原字串以Unicode code point迭代，但charCodeAt(0)只取首UTF-16碼元。
			var code: int=ch.unicode_at(0)
			if code>0xffff: code=0xd800+((code-0x10000)>>10)
			hash=((hash^code)*16777619)&0xffffffff
	var selected: Variant=null
	if not explicit.is_empty():
		var found: Dictionary=ctx.world.require_def("encounter",explicit[hash%explicit.size()])
		if not Result.is_ok(found): return found
		selected=found.value
	var rift: Variant=null if selected!=null else s.rifts.get(Optional.nullish(sortie,"rift",Optional.nullish(contract.target,"rift","") if contract!=null else ""))
	var blight: Variant=null
	if selected==null:
		var found: Dictionary=load("res://game/ops/world/blight.gd").blight_at(s,ctx,sortie.loc)
		if not Result.is_ok(found): return found
		blight=found.value
	var fallback: Variant=s.rifts.get(blight.rift) if rift==null and selected==null and blight!=null else null
	var source: Variant=rift if rift!=null else fallback
	var rift_def: Variant=null
	if source!=null:
		rift_def=ctx.world.get_def("rift",source.family)
		if rift_def==null:
			for definition: Dictionary in ctx.world.all("rift"):
				if definition.family==source.family: rift_def=definition; break
	else:
		var definitions: Array=ctx.world.all("rift")
		if not definitions.is_empty(): rift_def=definitions[0]
	var grid: Dictionary=load("res://game/ops/world/grid.gd").grid_of(ctx.world,sortie.loc.map)
	if not Result.is_ok(grid): return grid
	var snapshot: Dictionary
	if selected!=null: snapshot={"family":selected.family,"width":"D","depth":selected.depth,"anchorAge":0}
	elif contract!=null and Optional.nullish(contract.target,"snapshot")!=null: snapshot=contract.target.snapshot
	else:
		var encounters: Array=ctx.world.all("encounter")
		if rift_def==null and encounters.is_empty(): return Result.failure("missing encounter family")
		snapshot={"family":rift_def.family if rift_def!=null else encounters[0].family,"width":source.width if source!=null else "D","depth":blight.depth if source!=null and blight!=null else "shallow","anchorAge":source.anchorAge if source!=null else 0}
		if rift_def!=null and rift_def.has("monsters"): snapshot["monsters"]=rift_def.monsters
	var templates: Array=ctx.world.all("encounter").filter(func(e: Dictionary) -> bool: return e.family==snapshot.family)
	var encounter: Variant=selected
	if encounter==null:
		for depth: String in [snapshot.depth,"deep"]:
			for candidate: Dictionary in templates:
				if candidate.depth==depth: encounter=candidate; break
			if encounter!=null: break
		if encounter==null and not templates.is_empty(): encounter=templates[0]
	if encounter==null: return Result.failure("missing encounter: %s/%s"%[snapshot.family,snapshot.depth])
	var scope: Dictionary={}
	if Optional.nullish(sortie,"place")!=null: scope["place"]=sortie.place; scope["node"]=sortie.place
	if rift!=null: scope["rift"]=rift.id
	var width_result: Dictionary=load("res://game/ops/content/cond.gd").eval_ops_num(s,ctx,encounter.size.w,scope)
	if not Result.is_ok(width_result): return width_result
	var height_result: Dictionary=load("res://game/ops/content/cond.gd").eval_ops_num(s,ctx,encounter.size.h,scope)
	if not Result.is_ok(height_result): return height_result
	var width: int=maxi(4,int(floorf(width_result.value)))
	var height: int=maxi(1,int(floorf(height_result.value)))
	var mix: Array=[]
	for entry: Dictionary in encounter.terrainMix:
		if entry.terrain!="$node": mix.append(entry); continue
		var cells: Array=[sortie.loc.cell]+load("res://game/ops/world/grid.gd").neighbors(grid.value,sortie.loc.cell)
		for i in cells.size():
			var terrain: Dictionary=load("res://game/ops/world/grid.gd").terrain_at(grid.value,cells[i])
			if not Result.is_ok(terrain): return terrain
			var pool: Array=terrain.value.battlePool
			for id: String in pool: mix.append({"terrain":id,"w":entry.w*(1.0 if i==0 else 0.5)/pool.size()})
	var terrains: Array=[]
	var resolved: Dictionary={}
	for entry: Dictionary in mix:
		var terrain: Dictionary=ctx.db.require_def("terrain",entry.terrain)
		if not Result.is_ok(terrain): return terrain
		resolved[entry.terrain]=terrain.value.id
		if not terrain.value.id in terrains: terrains.append(terrain.value.id)
	terrains.sort()
	var map: Dictionary
	if encounter.get("map"):
		var found: Dictionary=ctx.db.require_def("map",encounter.map)
		if not Result.is_ok(found): return found
		var cloned_map:=Clone.clone_value(found.value)
		if not cloned_map.ok: return cloned_map
		map=cloned_map.value
	else:
		var cells: String=""
		for i in width*height:
			var draw:=Rng.pick_weighted(s.rng,mix,func(entry: Dictionary) -> float: return entry.w)
			if not Result.is_ok(draw): return draw
			cells+=String.chr(0xe000+terrains.find(resolved[draw.value.terrain]))
		var legend: Dictionary={}
		for id: String in terrains: legend[String.chr(0xe000+terrains.find(id))]=id
		map={"id":"ops:map/"+sortie.id,"width":width,"height":height,"cells":cells,"legend":legend,"deployZones":{},"exits":[]}
	map["id"]="ops:map/"+sortie.id
	if map.width<4: return Result.failure("ops map needs separate exit, player and enemy columns")
	map.deployZones["player"]=[]; map.deployZones["enemy"]=[]; map["exits"]=[]
	for y in int(map.height):
		map.deployZones.player.append({"x":1,"y":y}); map.deployZones.player.append({"x":2,"y":y})
		map.deployZones.enemy.append({"x":map.width-1,"y":y}); map.exits.append({"x":0,"y":y})
	var player_exits:=Clone.clone_value(map.exits)
	if not player_exits.ok: return player_exits
	map["exitsBySlot"]={"player":player_exits.value,"enemy":load("res://game/sim/exits.gd").edge_cells(map.width,map.height,"right")}
	var family: Variant=null
	for candidate: Dictionary in ctx.world.all("rift"):
		if candidate.family==snapshot.family: family=candidate; break
	var allowed: Array=family.gradeByWidth.get(snapshot.width,GRADES.slice(0,GRADES.find(snapshot.width)+1)) if family!=null else GRADES.slice(0,GRADES.find(snapshot.width)+1)
	var scripts: Array=load("res://game/ops/world/lords.gd").lord_scripts(ctx)
	if not (contract!=null and Optional.nullish(contract.target,"snapshot")!=null) and selected==null:
		for script: Dictionary in scripts: allowed=load("res://game/ops/world/lords.gd").route_grades(s,script,sortie.loc,allowed,source.id if source!=null else "")
	var persons: Dictionary={}
	var enemies:=People.enemy_units(s,ctx,sortie,encounter,snapshot,allowed,family,persons)
	if not Result.is_ok(enemies): return enemies
	var enemy: Array=enemies.value
	var ordered: Array=sortie.units.duplicate(); ordered.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.mech<b.mech)
	var players:=People.player_units(s,ctx,sortie,ordered,persons)
	if not Result.is_ok(players): return players
	var player: Array=players.value
	var objectives:=Objectives.build(s,ctx,sortie,map,player,enemy,persons,snapshot,family,template,contract)
	if not Result.is_ok(objectives): return objectives
	var lord_script: Variant=null
	for script: Dictionary in scripts:
		if Optional.nullish(sortie,"lordEncounter",{}).get("lord")==script.lord or template!=null and not script.contracts.is_empty() and template.id==script.contracts[0].get("template") and s.get("namedLords",{}).get(script.lord,{}).get("status")=="northward": lord_script=script; break
	if lord_script!=null:
		var at: Dictionary={"x":map.width-1,"y":0}
		map.deployZones["enemy"]=map.deployZones.enemy.filter(func(c: Dictionary) -> bool: return c.x!=at.x or c.y!=at.y)
		if map.deployZones.enemy.is_empty(): return Result.failure("presence requires spare edge cell")
		enemy.append({"monster":lord_script.lord,"at":at,"presence":{"aura":lord_script.aura,"engageable":Optional.nullish(sortie,"lordEncounter",{}).get("beat")=="gate","captureLocked":s.get("namedLords",{}).get(lord_script.lord,{}).get("captured",false)}})
		if Optional.nullish(sortie,"lordEncounter",{}).get("beat")=="gate": objectives.value["objectives"]=[{"kind":"survive","params":{"rounds":ctx.db.rules.constants.opsBattleMaxRounds},"for":"player","onComplete":"win"},{"kind":"eliminate","params":{},"for":"enemy","onComplete":"win"}]
	var faction: Dictionary=ctx.db.require_def("faction","faction/migrant-crew")
	if not Result.is_ok(faction): return faction
	var enemy_faction: Variant=null
	if encounter.get("faction"):
		var found: Dictionary=ctx.db.require_def("faction",encounter.faction)
		if not Result.is_ok(found): return found
		enemy_faction=found.value
	else:
		for candidate: Dictionary in ctx.db.all("faction"):
			if "kaiju" in candidate.tags: enemy_faction=candidate; break
	if enemy_faction==null: return Result.failure("missing monster faction")
	var rounds: Variant=ctx.db.rules.constants.get("opsBattleMaxRounds")
	if not load("res://game/ops/time/tick.gd").safe_integer(rounds) or rounds<=0: return Result.failure("missing positive opsBattleMaxRounds")
	var ops: Dictionary={"map":map,"unitIds":ordered.map(func(u: Dictionary) -> Variant: return u.mech)}
	if not objectives.value.forceIds.is_empty(): ops["forceIds"]=objectives.value.forceIds
	var scenario: Dictionary={"id":"ops:scenario/"+sortie.id,"map":map.id,"slots":{"player":{"faction":faction.value.id,"units":player},"enemy":{"faction":enemy_faction.id,"units":enemy}},"objectives":objectives.value.objectives,"rounds":rounds,"rules":{"conventionalFactor":ctx.db.rules.constants.get("conventionalFactor",0.1)},"seed":Rng.next_u32(s.rng),"mapDef":map,"personStates":persons,"ops":ops}
	var battlefield:=Map.add_battlefield(ctx,map,scenario.objectives)
	if not Result.is_ok(battlefield): return battlefield
	if Optional.nullish(sortie,"lordEncounter") and lord_script!=null: scenario["name"]="吉大港守牆"; scenario["brief"]=lord_script.gate.text
	elif template!=null and template.get("text"): scenario["name"]=template.name; scenario["brief"]=template.text
	return Result.success(scenario)
