extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result=preload("res://game/core/result.gd")
const Rng=preload("res://game/core/rng.gd")

static func core_faction(ctx: Dictionary,a: Dictionary,fallback: String) -> String:
	var ops: Variant=ctx.world.get_def("faction-ops",a.faction)
	var faction: Variant=ctx.db.get_def("faction",ops.faction if ops!=null else a.faction)
	if faction!=null: return faction.id
	for candidate: Dictionary in ctx.db.all("faction"):
		if ("kaiju" if a.kind=="swarm" else "human") in candidate.tags: return candidate.id
	return fallback

static func _spawn(s: Dictionary,ctx: Dictionary,sortie: Dictionary,scenario: Dictionary,a: Dictionary,slot: String,out: Array,frame_id: String) -> Dictionary:
	var frame: Dictionary=ctx.db.require_def("frame",frame_id)
	if not Result.is_ok(frame): return frame
	var body: Dictionary=ctx.db.require_def("bodyplan",frame.value.bodyPlan)
	if not Result.is_ok(body): return body
	var spawn: Dictionary={"mech":frame.value.id,"at":"zone","persons":[]}
	for part: Dictionary in body.value.parts:
		for seat: Dictionary in part.get("seats",[]):
			var defs: Array=ctx.db.all("person").filter(func(p: Dictionary) -> bool: return p.id!=ctx.db.rules.get("cockpit",{}).get("growth",{}).get("awakenSoulTemplate") and ("soul" if p.kind=="soul" else "pilot") in seat.accepts)
			if defs.is_empty(): continue
			var draw:=Rng.next_int(s.rng,defs.size())
			if not Result.is_ok(draw): return draw
			var def: Dictionary=defs[draw.value]
			var id: String="%s/%s/%s/%s/%s"%[sortie.id,slot,a.id,out.size(),seat.id]
			var person: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_person(ctx.db,id,def.id)
			if not Result.is_ok(person): return person
			scenario.personStates[id]=person.value
			spawn.persons.append({"id":id,"seat":"soul" if def.kind=="soul" else "pilot"})
	out.append(spawn)
	return Result.success(null)

static func units(s: Dictionary,ctx: Dictionary,sortie: Dictionary,scenario: Dictionary,a: Dictionary,slot: String,limit: int,gp: Dictionary,rules: Dictionary,max_budget: float=INF) -> Dictionary:
	var out: Array=[]
	limit=maxi(0,mini(limit,rules.caravanEscort if a.kind=="caravan" else limit))
	if limit==0: return Result.success(out)
	var budget: float=minf(a.str,max_budget)
	if a.kind=="swarm":
		var family: Variant=a.get("swarm",{}).get("family")
		if family==null:
			var rift: Variant=ctx.world.get_def("rift",s.rifts.get(a.get("swarm",{}).get("rift",""),{}).get("family",""))
			if rift!=null: family=rift.family
		var candidates: Array=[]
		for monster: Dictionary in ctx.db.all("monster"):
			var species: Dictionary=ctx.db.require_def("species",monster.species)
			if not Result.is_ok(species): return species
			if (not family or species.value.family==family) and (a.get("swarm",{}).get("grades",[]).is_empty() or monster.grade in a.swarm.grades): candidates.append(monster)
		Collation.stable_sort(candidates, _collation_15.bind(gp))
		while not candidates.is_empty() and out.size()<limit:
			var pool: Array=candidates.filter(func(m: Dictionary) -> bool: return gp[m.grade]<=budget)
			if pool.is_empty(): break
			var draw:=Rng.next_int(s.rng,pool.size())
			if not Result.is_ok(draw): return draw
			var monster: Dictionary=pool[draw.value]; out.append({"monster":monster.id,"at":"zone"}); budget-=gp[monster.grade]
		if out.is_empty() and not candidates.is_empty() and gp[candidates[-1].grade]<=max_budget: out.append({"monster":candidates[-1].id,"at":"zone"})
		return Result.success(out)
	var force: Variant=null
	if a.get("operation"): force=s.get("operations",{}).get(a.operation,{}).get("force")
	elif a.kind=="force": force=s.factions.get(a.faction,{}).get("forces")
	if force!=null:
		var sorted: Array=force.units.duplicate(); Collation.stable_sort(sorted, _collation_16)
		for unit: Dictionary in sorted:
			if unit.readiness<=0: continue
			var model: Dictionary=ctx.world.require_def("model",unit.model)
			if not Result.is_ok(model): return model
			for i in int(unit.count):
				if out.size()>=limit or gp[model.value.tier]>budget: return Result.success(out)
				var spawned:=_spawn(s,ctx,sortie,scenario,a,slot,out,model.value.frame)
				if not Result.is_ok(spawned): return spawned
				budget-=gp[model.value.tier]
	else:
		var models: Array=ctx.world.all("model").filter(func(m: Dictionary) -> bool: return not a.get("roster") or m.id==a.roster)
		var faction: Variant=load("res://game/ops/war/relations.gd").faction_id(s,ctx,a.faction)
		var allowed: Array=load("res://game/ops/war/rnd.gd").faction_model_pool(s,ctx,faction) if faction else []
		var own: Array=models.filter(func(m: Dictionary) -> bool: return m.id in allowed)
		var pool: Array=own if not own.is_empty() else models
		Collation.stable_sort(pool, _collation_17.bind(gp))
		while not pool.is_empty() and out.size()<limit:
			var affordable: Array=pool.filter(func(m: Dictionary) -> bool: return gp[m.tier]<=budget)
			if affordable.is_empty(): break
			var draw:=Rng.next_int(s.rng,affordable.size())
			if not Result.is_ok(draw): return draw
			var model: Dictionary=affordable[draw.value]
			var spawned:=_spawn(s,ctx,sortie,scenario,a,slot,out,model.frame)
			if not Result.is_ok(spawned): return spawned
			budget-=gp[model.tier]
		if out.is_empty() and not pool.is_empty() and a.kind!="caravan" and gp[pool[0].tier]<=max_budget:
			var spawned:=_spawn(s,ctx,sortie,scenario,a,slot,out,pool[0].frame)
			if not Result.is_ok(spawned): return spawned
	return Result.success(out)


static func _collation_15(x: Dictionary,y: Dictionary, gp: Dictionary) -> bool:
	if gp[x.grade] > gp[y.grade]: return true
	if gp[x.grade] < gp[y.grade]: return false
	return Collation.default_compare(x.id, y.id) < 0


static func _collation_16(x: Dictionary,y: Dictionary) -> bool:
	return Collation.default_compare(x.model, y.model) < 0


static func _collation_17(x: Dictionary,y: Dictionary, gp: Dictionary) -> bool:
	if gp[x.tier] < gp[y.tier]: return true
	if gp[x.tier] > gp[y.tier]: return false
	return Collation.default_compare(x.id, y.id) < 0
