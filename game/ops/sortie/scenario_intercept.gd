extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Actors=preload("res://game/ops/sortie/scenario_actors.gd")
const Map=preload("res://game/ops/sortie/scenario_map.gd")

static func _actor_units(s: Dictionary,ctx: Dictionary,sortie: Dictionary,scenario: Dictionary,a: Dictionary,slot: String,limit: int,gp: Dictionary,rules: Dictionary,counters: Dictionary,budget: float=INF) -> Dictionary:
	var generated:=Actors.units(s,ctx,sortie,scenario,a,slot,mini(limit,counters.remaining),gp,rules,budget)
	if not Result.is_ok(generated): return generated
	var spawns: Array=generated.value
	var offset: int=counters.get(slot,0)
	if not scenario.ops.has("forceIds"): scenario.ops["forceIds"]={}
	for i in spawns.size(): scenario.ops.forceIds["%s-%s"%[slot,offset+i]]="%s/actor/%s/%s"%[sortie.id,a.id,i]
	counters[slot]=offset+spawns.size(); counters["remaining"]-=spawns.size()
	return generated

static func intercept_scenario(s: Dictionary,ctx: Dictionary,sortie: Dictionary,scenario: Dictionary) -> Dictionary:
	var primary: Variant=s.actors.get(sortie.actors[0])
	if primary==null: return Result.failure("missing intercept actor")
	var gp: Dictionary=ctx.world.all("forces")[0].gp
	var cfg: Dictionary=load("res://game/ops/world/places.gd").world_rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var rules: Dictionary=cfg.value.actors
	var budget: float=0
	for unit: Dictionary in scenario.slots.enemy.units:
		var def: Dictionary=ctx.db.require_def("monster" if unit.get("monster") else "frame",unit.monster if unit.get("monster") else unit.mech)
		if not Result.is_ok(def): return def
		budget+=gp[def.value.grade]
	var counters: Dictionary={"remaining":rules.maxBattleUnits-scenario.slots.player.units.size()}
	if counters.remaining<1: return Result.failure("intercept-player-capacity")
	var spawns:=_actor_units(s,ctx,sortie,scenario,primary,"enemy",counters.remaining,gp,rules,counters,budget)
	if not Result.is_ok(spawns): return spawns
	scenario.slots["enemy"]={"faction":Actors.core_faction(ctx,primary,scenario.slots.enemy.faction),"units":spawns.value}
	var joined: Dictionary={}
	var player_faction: Variant=load("res://game/ops/war/relations.gd").faction_id(s,ctx,"faction/migrant-crew")
	var ids: Array=[]
	for id: String in sortie.actors.slice(1):
		if not id in ids: ids.append(id)
	ids.sort()
	for id: String in ids:
		var a: Variant=s.actors.get(id)
		if a==null: continue
		var contact: Dictionary=load("res://game/ops/world/encounter.gd").in_ship_contact(s,ctx,a)
		if not Result.is_ok(contact): return contact
		if not contact.value: continue
		var relation: Variant=load("res://game/ops/war/relations.gd").relation(s,a.faction,player_faction) if player_faction else null
		var hostile: bool=load("res://game/ops/world/encounter.gd").actor_hostile(s,ctx,a)
		var friendly: bool=not hostile and (a.stance=="friendly" or a.faction==player_faction or relation!=null and relation.state in ["friendly","allied"])
		if not friendly and not hostile: continue
		var slot: String="ally" if friendly else "third"
		if joined.has(slot) or counters.remaining<=0: continue
		var generated:=_actor_units(s,ctx,sortie,scenario,a,slot,rules.maxJoinUnits,gp,rules,counters)
		if not Result.is_ok(generated): return generated
		if generated.value.is_empty(): continue
		joined[slot]=true
		scenario.slots[slot]={"faction":Actors.core_faction(ctx,a,scenario.slots.enemy.faction),"units":generated.value}
		if friendly: scenario.slots[slot]["allies"]=["player"]
		elif a.faction==primary.faction: scenario.slots[slot]["allies"]=["enemy"]; scenario.slots.enemy["allies"]=["third"]
	if scenario.slots.has("ally"): scenario.slots.player["allies"]=["ally"]
	var people: Dictionary={}
	for slot: Dictionary in scenario.slots.values():
		for unit: Dictionary in slot.units:
			for person: Dictionary in unit.get("persons",[]): people[person.id]=true
	for id: String in scenario.get("personStates",{}).keys():
		if not people.has(id): scenario.personStates.erase(id)
	var map: Dictionary=scenario.ops.map
	var old_width: int=map.width
	var old_height: int=map.height
	var cells: Array=Map.glyphs(map)
	var next_x:=1
	var zones: Array=[]
	for slot: String in ["player","ally","third","enemy"]:
		var count: int=scenario.slots.get(slot,{}).get("units",[]).size()
		if count==0: map.deployZones.erase(slot); continue
		var cols: int=int(ceilf(sqrt(count)))
		var rows: int=int(ceilf(count/float(cols)))
		zones.append({"slot":slot,"x":next_x,"cols":cols,"rows":rows}); next_x+=cols+1
	map["width"]=maxi(6,maxi(map.width,next_x))
	for zone: Dictionary in zones: map["height"]=maxi(map.height,zone.rows+2)
	var expanded: String=""
	for i in int(map.width*map.height): expanded+=cells[(int(floorf(i/float(map.width)))%old_height)*old_width+i%int(map.width)%old_width]
	map["cells"]=expanded
	for zone: Dictionary in zones:
		var deploy: Array=[]
		for i in int(zone.cols*zone.rows): deploy.append({"x":zone.x+i%int(zone.cols),"y":1+int(floorf(i/float(zone.cols)))})
		map.deployZones[zone.slot]=deploy
	map["exits"]=[]
	for y in int(map.height): map.exits.append({"x":0,"y":y})
	var player_exits:=Clone.clone_value(map.exits)
	if not player_exits.ok: return player_exits
	map["exitsBySlot"]={"player":player_exits.value,"enemy":load("res://game/sim/exits.gd").edge_cells(map.width,map.height,"right")}
	if scenario.slots.has("ally"):
		var ally_exits:=Clone.clone_value(map.exits)
		if not ally_exits.ok: return ally_exits
		map.exitsBySlot["ally"]=ally_exits.value
	var globals: Dictionary=map.get("globals",{}).duplicate(); globals["tide"]=1 if s.clock.phase=="spring" else -1 if s.clock.phase=="neap" else 0; map["globals"]=globals
	scenario["objectives"]=[{"kind":"eliminate","params":{"slots":["enemy"]+(["third"] if scenario.slots.has("third") else [])},"for":"player","onComplete":"win"},{"kind":"eliminate","params":{"slots":["player"]+(["ally"] if scenario.slots.has("ally") else [])},"for":"enemy","onComplete":"win"}]
	return Result.success(null)
