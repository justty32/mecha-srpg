extends RefCounted
const Result=preload("res://game/core/result.gd")
const Clone=preload("res://game/core/clone_state.gd")

class EmptyInnateDB:
	extends RefCounted
	var source: Variant
	var frame_id: String
	var rules: Dictionary:
		get: return source.rules
	var registries: Dictionary:
		get: return source.registries
	func require_def(kind: String,id: String) -> Dictionary:
		var result: Dictionary=source.require_def(kind,id)
		if result.ok and kind=="frame" and result.value.id==frame_id:
			var frame: Dictionary=result.value.duplicate(); frame["innateAbilities"]=[]
			return Result.success(frame)
		return result
	func get_def(kind: String,id: String) -> Variant: return source.get_def(kind,id)
	func all(kind: String) -> Array: return source.all(kind)

class WorldOverlay:
	extends RefCounted
	var source: Variant
	var patch: Variant
	var require_only: bool=false
	var packs: Array:
		get: return source.packs
	func get_def(kind: String,id: String) -> Variant:
		var value: Variant=null if require_only else patch.get_def(kind,id)
		return source.get_def(kind,id) if value==null else value
	func require_def(kind: String,id: String) -> Dictionary:
		var value: Variant=patch.get_def(kind,id)
		return source.require_def(kind,id) if value==null else Result.success(value)
	func all(kind: String) -> Array:
		if require_only: return source.all(kind)
		return source.all(kind).filter(func(d: Dictionary) -> bool: return patch.get_def(kind,d.id)==null)+patch.all(kind)

class DefinitionOverlay:
	extends RefCounted
	var source: Variant
	var kind: String
	var definition: Dictionary
	var rules: Dictionary:
		get: return source.rules
	var registries: Dictionary:
		get: return source.registries
	func get_def(table: String,id: String) -> Variant: return source.get_def(table,id)
	func require_def(table: String,id: String) -> Dictionary:
		return Result.success(definition) if table==kind and id==definition.id else source.require_def(table,id)
	func all(table: String) -> Array: return source.all(table)
	func ids(table: String) -> Array: return source.ids(table)

static func world_overlay(ctx: Dictionary,tables: Dictionary,require_only: bool=false) -> Dictionary:
	var patch: Dictionary=load("res://game/ops/content/worlddb.gd").create_world_db(ctx.world.packs,tables)
	if not patch.ok: return patch
	var overlay:=WorldOverlay.new(); overlay.source=ctx.world; overlay.patch=patch.value; overlay.require_only=require_only
	ctx["world"]=overlay
	return Result.success(null)

static func definition_overlay(source: Variant,kind: String,definition: Dictionary) -> RefCounted:
	var overlay:=DefinitionOverlay.new(); overlay.source=source; overlay.kind=kind; overlay.definition=definition
	return overlay

static func load_modified_pack(t: Variant,files: Dictionary) -> Dictionary:
	var pack: Dictionary=load("res://game/platform/content_files.gd").read_pack_dir("res://content/base")
	t.eq(pack.errors,[],"intent original pack files read")
	if not pack.errors.is_empty(): return Result.failure("intent pack read failed")
	pack.files.merge(files,true)
	var schema: Dictionary=load("res://game/platform/content_files.gd").read_schema_defs()
	t.eq(schema.errors,[],"intent original content schema read")
	if not schema.errors.is_empty(): return Result.failure("intent schema read failed")
	var loaded: Dictionary=load("res://game/content/loader.gd").load_packs([pack],schema.defs)
	t.eq(loaded.errors,[],"intent modified original pack validates")
	return Result.success(loaded.db) if loaded.errors.is_empty() else Result.failure("intent modified pack invalid")

static func without_innate(source: Variant,frame: String) -> RefCounted:
	var db:=EmptyInnateDB.new(); db.source=source; db.frame_id=frame
	return db

static func create(loaded: Dictionary) -> Dictionary:
	var created: Dictionary=load("res://game/ops/content/start.gd").new_campaign(loaded.db,loaded.world,"start/default",7)
	if not created.ok: return created
	var s: Dictionary=created.value
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(s,loaded.db,loaded.world)
	var place: Dictionary=load("res://game/ops/world/places.gd").require_place(s,ctx,"place/delta")
	if not place.ok: return place
	var loc: Dictionary=load("res://game/ops/war/loc.gd").place_loc(s,ctx,place.value.id)
	if not loc.ok: return loc
	var family: Dictionary=loaded.world.require_def("rift","rift/insect")
	if not family.ok: return family
	var anchor: Dictionary=loaded.db.require_def("monster","monster/nestmother-landlord")
	if not anchor.ok: return anchor
	var rift: Dictionary={"id":"rift-test","site":place.value.id,"at":loc.value,"family":family.value.id,"width":"C","phase":"anchored","openedDay":0,"anchorAge":0,"anchor":anchor.value.id,"patches":[],"fedCount":0,"nextCheck":14}
	s.rifts[rift.id]=rift
	var ensured: Dictionary=load("res://game/ops/world/patches.gd").ensure_core(s,ctx,rift)
	if not ensured.ok: return ensured
	var offered: Dictionary=load("res://game/ops/contracts/index.gd").offer_contract(s,ctx,"contract/clear","faction-ops/migrant-crew",{"place":place.value.id,"rift":rift.id})
	if not offered.ok: return offered
	if offered.value==null: return Result.failure("policy source fixture missing contract")
	var contract: Dictionary=offered.value
	var accepted: Dictionary=load("res://game/ops/contracts/index.gd").cmd_accept(s,ctx,{"v":"accept","contract":contract.id})
	if not accepted.ok: return accepted
	var ids: Array=s.mechs.keys(); ids.sort(); var mech: String=ids[0]
	ids=s.roster.persons.keys(); ids.sort()
	var person: String=""
	for id: String in ids:
		if s.roster.employment[id].role=="pilot": person=id; break
	var seat: String=""
	for id: String in s.mechs[mech].seats:
		if id.contains("pilot"): seat=id; break
	if person=="" or seat=="": return Result.failure("policy source fixture missing pilot seat")
	var sortie_loc: Dictionary=load("res://game/ops/war/loc.gd").place_loc(s,ctx,place.value.id)
	if not sortie_loc.ok: return sortie_loc
	var sortie: Dictionary={"id":"sortie-test","day":s.clock.day,"place":place.value.id,"loc":sortie_loc.value,"contract":contract.id,"rift":rift.id,"trigger":"contract","units":[{"mech":mech,"seats":{seat:person},"controlMode":"pilot"}],"supplies":{"airstrikeTickets":0,"restraintRounds":0,"shipOverhead":false},"injected":[]}
	return Result.success({"s":s,"ctx":ctx,"sortie":sortie,"mech":mech,"person":person,"contract":contract})

static func merc_create(loaded: Dictionary,tier: String="full") -> Dictionary:
	var created: Dictionary=load("res://game/ops/content/start.gd").new_campaign(loaded.db,loaded.world,"start/default",3)
	if not created.ok: return created
	var s: Dictionary=created.value
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(s,loaded.db,loaded.world)
	var actor: Dictionary=loaded.world.require_def("faction-ops","faction-ops/residual-league")
	if not actor.ok: return actor
	var target: Dictionary=loaded.world.require_def("faction-ops","faction-ops/tide-faith")
	if not target.ok: return target
	var model: Dictionary=loaded.world.require_def("model","model/bulwark-i")
	if not model.ok: return model
	var op_def: Dictionary=loaded.world.require_def("operation","operation/seize")
	if not op_def.ok: return op_def
	var position: Dictionary=s.ship.pos.duplicate(true)
	var force: Dictionary={"units":[{"model":model.value.id,"count":12,"readiness":1}],"supply":100,"morale":0,"pos":position,"speed":1}
	s.factions[target.value.id]["forces"]=force.duplicate(true)
	s.factions[actor.value.id]["rep"]=40; s.factions[target.value.id]["rep"]=40
	var op: Dictionary={"id":"merc-op","def":op_def.value.id,"actor":actor.value.id,"coActors":[],"target":{"loc":position,"faction":target.value.id},"phase":"muster","startDay":0,"phaseEnd":3,"force":force,"initialStr":12,"enemyStr":12,"power":{model.value.id:1},"progress":0,"engagesLeft":7,"mercSlots":[],"exposed":true,"log":[]}
	s.operations[op.id]=op
	var offered: Dictionary=load("res://game/ops/war/merc.gd").on_muster(s,ctx,op)
	if not offered.ok: return offered
	if op.mercSlots.size()!=2: return Result.failure("merc fixture requires two offers")
	var contract: Dictionary=s.contracts[op.mercSlots[0].contract]
	var other: Dictionary=s.contracts[op.mercSlots[1].contract]
	var template: Dictionary=loaded.world.require_def("contract","contract/op-join-"+tier)
	if not template.ok: return template
	contract["template"]=template.value.id
	var terms: Dictionary=preload("res://game/core/clone_state.gd").clone_value(template.value.join)
	if not terms.ok: return terms
	contract.merc["terms"]=terms.value; contract.merc.terms["loan"]=preload("res://game/core/undefined.gd").value()
	return Result.success({"s":s,"ctx":ctx,"op":op,"c":contract,"other":other,"actor":actor.value.id,"target":target.value.id,"model":model.value.id})

static func merc_sortie(f: Dictionary) -> Dictionary:
	if f.c.status=="offered":
		var accepted: Dictionary=load("res://game/ops/contracts/lifecycle.gd").cmd_accept(f.s,f.ctx,{"v":"accept","contract":f.c.id})
		if not accepted.ok: return accepted
	f.op["phase"]="engage"
	var engaged: Dictionary=load("res://game/ops/war/merc.gd").player_engages(f.s,f.ctx,f.op)
	if not engaged.ok: return engaged
	var sortie: Dictionary=f.s.pendingBattle
	var mech: Variant=null
	for id: Variant in f.s.hangar.bays:
		if id!=null and id!="": mech=id; break
	var person: String=""
	for id: String in f.s.roster.persons:
		if f.s.roster.employment.get(id,{}).get("role")=="pilot": person=id; break
	if mech==null or person=="": return Result.failure("merc fixture requires pilot and mech")
	var seat: String=""
	for id: String in f.s.mechs[mech].seats:
		if id.contains("pilot"): seat=id; break
	if seat=="": return Result.failure("merc fixture requires pilot seat")
	sortie["units"]=[{"mech":mech,"seats":{seat:person},"controlMode":"pilot"}]
	return Result.success(sortie)

## 正式 factory 與 begin_campaign；縮小地圖與人口，保留完整日結服務。
static func cache_fixture(t: Variant) -> Dictionary:
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"cache owner reads base once")
	if not loaded.errors.is_empty(): return Result.failure("cache fixture base errors")
	var core_defs: Dictionary={"faction":{}}
	for definition: Dictionary in loaded.db.all("faction"): core_defs.faction[definition.id]=definition
	var db: Dictionary=load("res://game/content/content_db.gd").create_content_db(loaded.db.packs,loaded.db.registries,loaded.db.rules,core_defs)
	if not db.ok: return db
	var source: Dictionary={"ship":loaded.world.all("ship")[0],"calendar":loaded.world.all("calendar")[0],"start":loaded.world.get_def("start","start/default"),"action":loaded.world.get_def("action","action/ops-world"),"actors":loaded.world.all("actor"),"services":loaded.world.all("service"),"jobs":loaded.world.all("job")}
	var copied: Dictionary=preload("res://game/core/clone_state.gd").clone_value(source)
	if not copied.ok: return copied
	var data: Dictionary=copied.value; var tables: Dictionary={}
	data.calendar["daysPerMonth"]=4; data.calendar["spring"]=[1]; data.calendar["neap"]=[3]
	data.start.merge({"persons":[],"mechs":[],"rifts":[],"events":[],"flags":[],"cash":100000,"debt":0,"place":"base:place/cache-a","calendar":data.calendar.id,"ship":data.ship.id},true)
	data.action.rules.actors["minPopulation"]=0; data.action.rules.actors["maxTopUp"]=0
	for kind: String in ["ship","calendar","start","action"]: tables[kind]={data[kind].id:data[kind]}
	tables["actor"]={}; tables["service"]={}; tables["job"]={}
	for definition: Dictionary in data.actors:
		definition.spawn.merge({"perCity":0,"perFaction":[0,0],"perRift":0,"perRoute":1 if definition.kind=="caravan" else 0},true)
		tables.actor[definition.id]=definition
	for definition: Dictionary in data.services: tables.service[definition.id]=definition
	for definition: Dictionary in data.jobs: tables.job[definition.id]=definition
	var terrain: Dictionary={"id":"base:wterrain/cache","groundCost":10,"airCost":10,"sight":0,"blightable":true}
	var map: Dictionary={"id":"base:map/cache","width":4,"height":3,"cellKm":40,"legend":{".":terrain.id},"base":{"rows":[".4",".4",".4"]},"fog":"charted","riftRate":0}
	tables["wterrain"]={terrain.id:terrain}; tables["map"]={map.id:map}; tables["place"]={}
	for entry: Array in [["a",0],["b",3]]:
		var place: Dictionary={"id":"base:place/cache-"+entry[0],"name":entry[0],"kind":"ruin","map":map.id,"at":{"x":entry[1],"y":0},"services":["base:service/market"],"tags":[]}
		tables.place[place.id]=place
	var world: Dictionary=load("res://game/ops/content/worlddb.gd").create_world_db(loaded.world.packs,tables)
	if not world.ok: return world
	return Result.success({"db":db.value,"world":world.value,"packs":loaded.world.packs,"tables":tables})

static func cache_world(f: Dictionary) -> Dictionary:
	return load("res://game/ops/content/worlddb.gd").create_world_db(f.packs,f.tables)

static func seed_cache(state: Dictionary,world: RefCounted) -> Dictionary:
	var actor: Dictionary={"def":"base:actor/caravan","kind":"caravan","pos":{"map":"base:map/cache","region":"","cell":{"x":0,"y":0}},"layer":"ground","mp":45}
	var cost: Dictionary=load("res://game/ops/world/actors.gd").actor_cost(state,{"world":world},actor)
	if not cost.ok: return cost
	return load("res://game/ops/world/actors.gd").actor_path(state,{"world":world},actor,{"map":"base:map/cache","region":"","cell":{"x":3,"y":0}})

static func cache_contains(world: RefCounted,kind: String,state: Dictionary) -> bool:
	for entry: Dictionary in world.get_meta("actor_"+kind+"_cache",[]):
		if is_same(entry.state,state): return true
	return false

static func cache_bound(t: Variant,world: RefCounted,bound: int,label: String) -> void:
	for kind: String in ["depth","route"]: t.ok(world.get_meta("actor_"+kind+"_cache",[]).size()<=bound,label+" "+kind)

static func cache_callback(t: Variant,world: RefCounted,bound: int=-1,retained: Variant=null,failure: String="") -> Callable:
	return func(s: Dictionary) -> Dictionary:
		var seeded: Dictionary=seed_cache(s,world)
		if not seeded.ok: return seeded
		if retained is Array: retained.append(s)
		if bound>=0: cache_bound(t,world,bound,"owner bounded within daily callback")
		return Result.success(null) if failure=="" else Result.failure(failure)

static func raw_cache_commands(t: Variant,f: Dictionary) -> bool:
	var actors: GDScript=load("res://game/ops/world/actors.gd")
	var commands: GDScript=load("res://game/ops/time/commands.gd")
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(f.db,f.world,"start/default",7)
	t.ok(created.ok,"cache raw complete campaign")
	if not created.ok: return false
	var state: Dictionary=created.value
	t.eq(state.actors.size(),2,"cache tiny fixture has real caravans")
	for step in 4:
		var seeded: Dictionary=seed_cache(state,f.world)
		if not seeded.ok: t.ok(false,"cache raw input seeds"); return false
		var output: Dictionary=commands.apply_command(state,f.db,f.world,{"v":"wait","days":1},{"releaseTransientCache":true,"onDay":cache_callback(t,f.world,2)})
		if not output.result.ok: print("OWNER_COMMAND_FAILURE result=",output.result," command=wait1 clock=",state.clock," pendingChoices=",state.pendingChoices.size()," pendingEncounter=",state.get("pendingEncounter")," pendingBattle=",state.get("pendingBattle"))
		t.ok(output.result.ok,"owned raw success "+str(step))
		if not output.result.ok: return false
		t.ok(cache_contains(f.world,"depth",state),"raw success preserves caller input")
		t.ok(cache_contains(f.world,"route",output.state),"raw success preserves returned state")
		actors.forget_state_cache(state,f.world); state=output.state
		cache_bound(t,f.world,1,"explicit raw owner bounds after replacement")
	var before: Dictionary=preload("res://game/core/clone_state.gd").clone_value(state)
	if not before.ok: t.ok(false,"raw ownership before graph clone"); return false
	for owned: bool in [false,true]:
		var discarded: Array=[]
		var output: Dictionary=commands.apply_command(state,f.db,f.world,{"v":"wait","days":1},{"releaseTransientCache":owned,"onDay":cache_callback(t,f.world,-1,discarded,"owned-day-failure")})
		t.eq(output.result,{"ok":false,"error":"owned-day-failure"},"raw failure shape retained")
		t.eq(output.events,[],"raw failure has no leaked events")
		t.eq(preload("res://tests/godot/ops/text/oracle_compare.gd").first_difference(output.state,before.value),null,"raw failure exact rollback graph")
		t.eq(discarded.size(),1,"raw failure actually reached daily callback")
		if discarded.size()!=1: return false
		t.eq(cache_contains(f.world,"depth",discarded[0]),not owned,"raw discarded clone lifetime opt in")
		t.ok(cache_contains(f.world,"depth",state),"raw rejection retains caller input cache")
		actors.forget_state_cache(discarded[0],f.world)
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,f.db,f.world)
	var units: GDScript=load("res://game/ops/sim/policy_units.gd")
	var probe_before: Dictionary=Clone.clone_value(state)
	if not probe_before.ok: t.ok(false,"built-in probe input snapshot"); return false
	for iteration in 6:
		t.ok(units.command_legal(state,ctx,{"v":"wait","days":1}),"owned built-in probe succeeds "+str(iteration))
		t.eq(units.command_legal(state,ctx,{"v":"pay","account":"debt","amount":1}),false,"owned built-in probe rejects "+str(iteration))
		cache_bound(t,f.world,1,"owned probe temporary roots bounded")
		t.eq(load("res://tests/godot/ops/content/compare.gd").first_difference(state,probe_before.value),"","built-in probe preserves input full graph "+str(iteration))
	t.ok(cache_contains(f.world,"depth",state) and cache_contains(f.world,"route",state),"probe keeps original external root")
	actors.forget_state_cache(state,f.world)
	return true
