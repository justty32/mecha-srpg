extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Rng=preload("res://game/core/rng.gd")
const Map=preload("res://game/ops/sortie/scenario_map.gd")

static func _select(force: Dictionary,budget: float,power: Dictionary) -> Array:
	var out: Array=[]
	var used: float=0
	var pool: Array=force.units.filter(func(u: Dictionary) -> bool: return u.count>0 and u.readiness>0)
	Collation.stable_sort(pool, _collation_14.bind(power))
	for unit: Dictionary in pool:
		for i in int(unit.count):
			if used+power[unit.model]*unit.readiness>budget: break
			out.append(unit.model); used+=power[unit.model]*unit.readiness
	if out.is_empty() and not pool.is_empty(): out.append(pool[-1].model)
	return out

static func _spawn(s: Dictionary,ctx: Dictionary,scenario: Dictionary,model: String,id: String) -> Dictionary:
	var model_def: Dictionary=ctx.world.require_def("model",model)
	if not Result.is_ok(model_def): return model_def
	var frame: Dictionary=ctx.db.require_def("frame",model_def.value.frame)
	if not Result.is_ok(frame): return frame
	var body: Dictionary=ctx.db.require_def("bodyplan",frame.value.bodyPlan)
	if not Result.is_ok(body): return body
	var unit: Dictionary={"mech":frame.value.id,"at":"zone","persons":[]}
	for part: Dictionary in body.value.parts:
		for seat: Dictionary in part.get("seats",[]):
			var backgrounds: Array=[]
			for b: Dictionary in ctx.world.all("background"):
				if not b.get("person"): continue
				var def: Dictionary=ctx.db.require_def("person",b.person)
				if not Result.is_ok(def): return def
				if ("soul" if def.value.kind=="soul" else "pilot") in seat.accepts: backgrounds.append(b)
			var background: Variant=null
			if not backgrounds.is_empty():
				var draw:=Rng.next_int(s.rng,backgrounds.size())
				if not Result.is_ok(draw): return draw
				background=backgrounds[draw.value]
			var person_def: Variant=null
			if background!=null and background.get("person"):
				var def: Dictionary=ctx.db.require_def("person",background.person)
				if not Result.is_ok(def): return def
				person_def=def.value
			else:
				for candidate: Dictionary in ctx.db.all("person"):
					if candidate.id!=ctx.db.rules.get("cockpit",{}).get("growth",{}).get("awakenSoulTemplate") and ("soul" if candidate.kind=="soul" else "pilot") in seat.accepts: person_def=candidate; break
			if person_def==null: continue
			var pid: String=id+"/"+seat.id
			var person: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_person(ctx.db,pid,person_def.id)
			if not Result.is_ok(person): return person
			if background!=null:
				for attr: String in background.attrRanges:
					var limits: Array=background.attrRanges[attr]
					var draw:=Rng.next_int(s.rng,limits[1]-limits[0]+1)
					if not Result.is_ok(draw): return draw
					person.value.attrsBase[attr]=limits[0]+draw.value
			scenario.personStates[pid]=person.value; unit.persons.append({"id":pid,"seat":"soul" if person_def.kind=="soul" else "pilot"})
	return Result.success(unit)

static func _expand(original: Dictionary,map: Dictionary) -> Dictionary:
	var cloned_params: Dictionary=Clone.clone_value(original.params)
	if not cloned_params.ok: return cloned_params
	var params: Dictionary=cloned_params.value
	if original.kind=="hold" and not params.get("zone") is Array: params["zone"]=map.deployZones.enemy
	return Result.success({"kind":original.kind,"params":params,"for":"player","onComplete":"continue" if original.get("optional",false) else "win"})

static func _default(s: Dictionary,ctx: Dictionary,scenario: Dictionary,op: Dictionary,def: Dictionary,map: Dictionary) -> Dictionary:
	if def.kind=="relic-hunt": return Result.success({"kind":"reachExit","params":{"unit":"player-0"},"for":"player","onComplete":"win"})
	if def.kind=="escort": return Result.success({"kind":"escort","params":{"units":["player-0"]},"for":"player","onComplete":"win"})
	if def.kind in ["contain","seize","relief"] or def.kind=="siege" and op.progress>0: return Result.success({"kind":"hold","params":{"rounds":2,"zone":map.deployZones.enemy},"for":"player","onComplete":"win"})
	if def.kind=="assault":
		var rift: Variant=s.rifts.get(op.target.get("rift",""))
		var family: Variant=ctx.world.get_def("rift",rift.family) if rift!=null else null
		if rift!=null and family==null:
			for candidate: Dictionary in ctx.world.all("rift"):
				if candidate.family==rift.family: family=candidate; break
		if family!=null and family.get("anchor") and scenario.slots.enemy.units.any(func(u: Dictionary) -> bool: return u.get("monster")==family.anchor): return Result.success({"kind":"killTarget","params":{"target":family.anchor},"for":"player","onComplete":"win"})
	return Result.success({"kind":"eliminate","params":{"slots":["enemy"]},"for":"player","onComplete":"win"})

static func generate_operation_scenario(s: Dictionary,ctx: Dictionary,sortie: Dictionary,standard: Callable) -> Dictionary:
	var c: Variant=s.contracts.get(Optional.nullish(sortie,"contract",""))
	var op: Variant=load("res://game/ops/war/merc.gd").join_operation(s,c) if c!=null else null
	if c==null or op==null: return Result.failure("operation-contract-missing")
	var generated: Dictionary=standard.call(s,ctx,sortie)
	if not Result.is_ok(generated): return generated
	var scenario: Dictionary=generated.value
	var terms: Dictionary=load("res://game/ops/war/merc.gd").join_terms(ctx,c)
	if not Result.is_ok(terms): return terms
	var cfg: Dictionary=load("res://game/ops/war/merc.gd").merc_rules(ctx,c)
	if not Result.is_ok(cfg): return cfg
	var def: Dictionary=ctx.world.require_def("operation",op.def)
	if not Result.is_ok(def): return def
	var force: Dictionary=load("res://game/ops/war/merc.gd").join_force(s,c,op)
	var power: Dictionary=load("res://game/ops/war/forces.gd").model_power(ctx)
	var ratio: float=cfg.value.allyFraction[0]+Rng.next_float(s.rng)*(cfg.value.allyFraction[1]-cfg.value.allyFraction[0])
	var ids: Dictionary={}; scenario.ops["forceIds"]=ids
	var friendly: Array=_select(force,load("res://game/ops/war/forces.gd").strength(force,power)*ratio,power)
	var attached: int=0 if terms.value.command=="independent" else mini(cfg.value.attachedMax,maxi(1,int(floorf(friendly.size()/2.0))) if terms.value.command=="mixed" else friendly.size())
	var allies: Array=[] if terms.value.command=="attached" else friendly.slice(attached)
	var player: Dictionary=scenario.slots.player
	for i in mini(attached,friendly.size()):
		var id: String=load("res://game/ops/war/merc.gd").force_unit_id(sortie.id,"friend",friendly[i],i,true)
		ids["player-%s"%player.units.size()]=id
		var spawned:=_spawn(s,ctx,scenario,friendly[i],id)
		if not Result.is_ok(spawned): return spawned
		player.units.append(spawned.value)
	var faction_ops: Dictionary=ctx.world.require_def("faction-ops",c.issuer)
	if not Result.is_ok(faction_ops): return faction_ops
	var faction: Dictionary=ctx.db.require_def("faction",faction_ops.value.faction)
	if not Result.is_ok(faction): return faction
	if not allies.is_empty():
		player["allies"]=["ally"]
		var slot: Dictionary={"faction":faction.value.id,"allies":["player"],"units":[]}
		if ctx.db.get_def("aiprofile",faction.value.strategy)!=null: slot["ai"]=faction.value.strategy
		for i in allies.size():
			var id: String=load("res://game/ops/war/merc.gd").force_unit_id(sortie.id,"friend",allies[i],i+attached)
			ids["ally-%s"%i]=id
			var spawned:=_spawn(s,ctx,scenario,allies[i],id)
			if not Result.is_ok(spawned): return spawned
			slot.units.append(spawned.value)
		scenario.slots["ally"]=slot
	var enemy_faction: Variant=op.actor if c.side=="target" else op.target.get("faction")
	var enemy_force: Variant=op.force if c.side=="target" else s.get("operations",{}).get(op.reliefOf,{}).get("force") if op.get("reliefOf") else s.factions.get(enemy_faction,{}).get("forces") if enemy_faction else null
	if enemy_force!=null:
		var models: Array=_select(enemy_force,(load("res://game/ops/war/forces.gd").strength(op.force,power) if c.side=="target" else op.enemyStr)*ratio,power)
		var ops_def: Dictionary=ctx.world.require_def("faction-ops",enemy_faction if enemy_faction!=null else s.operations[op.reliefOf].actor)
		if not Result.is_ok(ops_def): return ops_def
		var enemy_core: Dictionary=ctx.db.require_def("faction",ops_def.value.faction)
		if not Result.is_ok(enemy_core): return enemy_core
		var slot: Dictionary={"faction":enemy_core.value.id,"units":[]}
		if ctx.db.get_def("aiprofile",enemy_core.value.strategy)!=null: slot["ai"]=enemy_core.value.strategy
		for i in models.size():
			var id: String=load("res://game/ops/war/merc.gd").force_unit_id(sortie.id,"enemy",models[i],i)
			ids["enemy-%s"%i]=id
			var spawned:=_spawn(s,ctx,scenario,models[i],id)
			if not Result.is_ok(spawned): return spawned
			slot.units.append(spawned.value)
		scenario.slots["enemy"]=slot
	var map: Dictionary=scenario.ops.map
	var height: int=maxi(map.height,maxi(player.units.size(),maxi(allies.size(),scenario.slots.enemy.units.size())))
	if height>map.height:
		var cells: Array=Map.glyphs(map)
		var expanded: String=""
		for i in int(height*map.width): expanded+=cells[i%cells.size()]
		map["cells"]=expanded; map["height"]=height
	map.deployZones["player"]=[]; map.deployZones["ally"]=[]; map.deployZones["enemy"]=[]; map["exits"]=[]
	var forward: bool=def.value.kind in ["escort","relic-hunt"]
	for y in height:
		map.deployZones.player.append({"x":1,"y":y}); map.deployZones.ally.append({"x":2,"y":y}); map.deployZones.enemy.append({"x":map.width-1,"y":y}); map.exits.append({"x":map.width-1 if forward else 0,"y":y})
	var player_exits:=Clone.clone_value(map.exits)
	if not player_exits.ok: return player_exits
	map["exitsBySlot"]={"player":player_exits.value,"enemy":load("res://game/sim/exits.gd").edge_cells(map.width,height,"left" if forward else "right")}
	if scenario.slots.has("ally"):
		var ally_exits:=Clone.clone_value(map.exits)
		if not ally_exits.ok: return ally_exits
		map.exitsBySlot["ally"]=ally_exits.value
	var objective: Variant=null
	for phase: Dictionary in def.value.phases:
		if phase.phase=="engage": objective=phase.get("objective"); break
	var objectives: Array=[]
	if objective!=null:
		var expanded:=_expand(objective,map)
		if not expanded.ok: return expanded
		objectives.append(expanded.value)
	else:
		var default:=_default(s,ctx,scenario,op,def.value,map)
		if not Result.is_ok(default): return default
		objectives.append(default.value)
	for order: Dictionary in terms.value.orders:
		var optional: Dictionary=order.duplicate(); optional["optional"]=true
		var expanded:=_expand(optional,map)
		if not expanded.ok: return expanded
		objectives.append(expanded.value)
	objectives.append({"kind":"eliminate","params":{"slots":["player"]+(["ally"] if not allies.is_empty() else [])},"for":"enemy","onComplete":"win"})
	scenario["objectives"]=objectives
	return Result.success(scenario)


static func _collation_14(a: Dictionary,b: Dictionary, power: Dictionary) -> bool:
	if power.get(a.model,0) > power.get(b.model,0): return true
	if power.get(a.model,0) < power.get(b.model,0): return false
	return Collation.default_compare(a.model, b.model) < 0
