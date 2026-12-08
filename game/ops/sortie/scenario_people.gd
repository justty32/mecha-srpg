extends RefCounted
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Rng=preload("res://game/core/rng.gd")
const Num=preload("res://game/core/numexpr.gd")

static func inject(s: Dictionary,ctx: Dictionary,person: Dictionary,effect_ref: Variant,source: String) -> Dictionary:
	var ref: Dictionary={"effect":effect_ref} if effect_ref is String else effect_ref
	var scope: Dictionary={"person":person.id}
	if person.get("seat",{}).has("mech"): scope["mech"]=person.seat.mech
	if ref.has("chance"):
		var chance: Dictionary=load("res://game/ops/content/cond.gd").eval_ops_num(s,ctx,ref.chance,scope)
		if not Result.is_ok(chance): return chance
		if not Rng.chance(s.rng,chance.value): return Result.success(null)
	var definition: Dictionary=ctx.db.require_def("effect",ref.effect)
	if not Result.is_ok(definition): return definition
	var def: Dictionary=definition.value
	var params: Dictionary={}
	var keys: Array=ref.get("params",{}).keys(); keys.sort()
	for key: String in keys:
		var value: Dictionary=load("res://game/ops/content/cond.gd").eval_ops_num(s,ctx,ref.params[key],scope)
		if not Result.is_ok(value): return value
		params[key]=value.value
	var original: Dictionary=ctx.db.require_def("person",person.def)
	if not Result.is_ok(original): return original
	var ev: Dictionary={"ref":Num.object_refs({"self":{"attrs":person.attrsBase,"pools":person.pools},"params":params}),"hasTag":func(tag: String) -> bool: return tag in original.value.tags}
	s["effectCounter"]+=1
	var uid: Variant=s.effectCounter
	var ids: Array=[]
	for i in def.contribs.size():
		var contribution: Dictionary=def.contribs[i].duplicate()
		var value:=Num.eval_num(contribution.value,ev)
		if not Result.is_ok(value): return value
		var id: String="sortie-%s-%s"%[preload("res://game/ops/text/format.gd").number_string(uid),i]; ids.append(id)
		contribution["id"]=id; contribution["source"]=source; contribution["value"]=value.value
		person.contribs.append(contribution)
	var remaining: Variant=null
	if not def.clock.kind in ["permanent","whileSource"]:
		var count:=Num.eval_num(def.clock.get("n",0),ev)
		if not Result.is_ok(count): return count
		remaining=count.value
	var magnitude:=Num.eval_num(def.get("magnitude",1),ev)
	if not Result.is_ok(magnitude): return magnitude
	person.effects.append({"uid":uid,"effect":def.id,"source":source,"scope":def.scope,"owner":{"person":person.id},"remaining":remaining,"magnitude":magnitude.value,"stacks":1,"params":params,"contribIds":ids})
	return Result.success(null)

static func player_units(s: Dictionary,ctx: Dictionary,sortie: Dictionary,ordered: Array,persons: Dictionary) -> Dictionary:
	var out: Array=[]
	for unit: Dictionary in ordered:
		var mech: Dictionary=s.mechs[unit.mech]
		var found: Dictionary=ctx.db.require_def("frame",mech.frame)
		if not Result.is_ok(found): return found
		var frame: Dictionary=found.value
		var body: Dictionary=ctx.db.require_def("bodyplan",frame.bodyPlan)
		if not Result.is_ok(body): return body
		var spawn: Dictionary={"mech":frame.id,"at":"zone","persons":[]}
		if mech.core!=frame.get("core",true): spawn["core"]=mech.core
		if unit.get("crew"): spawn["crew"]=unit.crew
		var species: Variant=null
		for candidate: Dictionary in ctx.db.all("species"):
			if candidate.capture.frame==frame.id: species=candidate; break
		if unit.controlMode=="instinct" and species!=null:
			var monster: Variant=null
			for candidate: Dictionary in ctx.db.all("monster"):
				if candidate.species==species.id and candidate.grade==frame.grade: monster=candidate; break
			if monster==null: return Result.failure("missing captured monster: "+frame.id)
			var pools: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_pools(species.pools,species.baseAttrsByGrade.get(monster.grade,{}),species.tags)
			if not Result.is_ok(pools): return pools
			var initial: Variant=pools.value.get("instinct",{}).get("cur",0)
			out.append({"monster":monster.id,"at":"zone","pools":{"instinct":initial+maxf(0,s.restraint.beasts.get(mech.id,{}).get("wear",0)-50)/2.0}})
			continue
		for part: Dictionary in body.value.parts:
			for seat: Dictionary in part.get("seats",[]):
				var pid: Variant=unit.seats.get(seat.id)
				if not pid: continue
				var cloned_p: Dictionary=Clone.clone_value(s.roster.persons[pid])
				if not cloned_p.ok: return cloned_p
				var p: Dictionary=cloned_p.value
				var original: Dictionary=ctx.db.require_def("person",p.def)
				if not Result.is_ok(original): return original
				var role: String="soul" if original.value.kind=="soul" else "pilot"
				p["seat"]={"mech":mech.id,"role":role if role in seat.accepts else "passenger"}
				if s.roster.employment.get(pid,{}).get("mood",0)<0:
					p["morale"]="shaken"
					var applied:=inject(s,ctx,p,"effect/morale-shaken",sortie.id)
					if not Result.is_ok(applied): return applied
				for entry: Dictionary in sortie.injected:
					if (entry.id==pid if entry.target=="person" else entry.id==mech.id):
						var applied:=inject(s,ctx,p,entry.effect,sortie.id)
						if not Result.is_ok(applied): return applied
				if original.value.growth.has("tree"):
					var tree: Dictionary=ctx.db.require_def("soultree",original.value.growth.tree)
					if not Result.is_ok(tree): return tree
					for node: Dictionary in tree.value.nodes:
						if not node.id in p.will.get("soulTree",{}).get("nodes",[]): continue
						var before: int=p.contribs.size()
						var applied:=inject(s,ctx,p,node.perk,sortie.id)
						if not Result.is_ok(applied): return applied
						var mastery: Variant=s.roster.mastery.get(pid,{}).get(node.id,0)
						for contribution: Dictionary in p.contribs.slice(before):
							var evaluated:=Num.eval_num(contribution.value,{"ref":Num.object_refs({"self":{"attrs":p.attrsBase,"pools":p.pools}})})
							if not Result.is_ok(evaluated): return evaluated
							contribution["value"]=evaluated.value*mastery
				persons[pid]=p; spawn.persons.append({"id":pid,"seat":p.seat.role})
		out.append(spawn)
	return Result.success(out)

static func enemy_units(s: Dictionary,ctx: Dictionary,sortie: Dictionary,encounter: Dictionary,snapshot: Dictionary,allowed: Array,family_def: Variant,persons: Dictionary) -> Dictionary:
	var candidates: Array=[]
	for id: String in Optional.nullish(snapshot,"monsters",ctx.db.ids("monster")):
		var monster: Dictionary=ctx.db.require_def("monster",id)
		if not Result.is_ok(monster): return monster
		var species: Dictionary=ctx.db.require_def("species",monster.value.species)
		if not Result.is_ok(species): return species
		if species.value.family==snapshot.family: candidates.append(monster.value)
	candidates.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.id<b.id)
	var enemy: Array=[]
	var used: Dictionary={}
	var serial:=0
	for grade: String in ["D","C","B","A","S","SS","SSS"]:
		var count: int=maxi(0,int(floorf(encounter.budgetByGrade.get(grade,0))))
		if encounter.has("units"):
			var pool: Array=[]
			for entry: Dictionary in encounter.units:
				var frame: Dictionary=ctx.db.require_def("frame",entry.frame)
				if not Result.is_ok(frame): return frame
				if frame.value.grade==grade: pool.append(entry)
			if count>0 and pool.is_empty(): return Result.failure("missing encounter frame grade: "+grade)
			for i in count:
				var drawn:=Rng.pick_weighted(s.rng,pool,func(u: Dictionary) -> float: return u.get("w",1))
				if not Result.is_ok(drawn): return drawn
				var entry: Dictionary=drawn.value
				var frame: Dictionary=ctx.db.require_def("frame",entry.frame)
				if not Result.is_ok(frame): return frame
				var body: Dictionary=ctx.db.require_def("bodyplan",frame.value.bodyPlan)
				if not Result.is_ok(body): return body
				var spawn: Dictionary={"mech":frame.value.id,"at":"zone","persons":[]}
				for key in ["core","crew","components"]:
					if not entry.has(key): continue
					if key=="components":
						var components:=Clone.clone_value(entry[key])
						if not components.ok: return components
						spawn[key]=components.value
					else: spawn[key]=entry[key]
				for part: Dictionary in body.value.parts:
					for seat: Dictionary in part.get("seats",[]):
						var defs: Array=[]
						for id: String in entry.get("pilots",[]):
							var person: Dictionary=ctx.db.require_def("person",id)
							if not Result.is_ok(person): return person
							if ("soul" if person.value.kind=="soul" else "pilot") in seat.accepts: defs.append(person.value)
						var unused: Array=defs.filter(func(p: Dictionary) -> bool: return not used.has(p.id))
						var available: Array=unused if not unused.is_empty() else defs
						if available.is_empty(): continue
						var draw:=Rng.next_int(s.rng,available.size())
						if not Result.is_ok(draw): return draw
						var def: Dictionary=available[draw.value]
						var id: String="enemy-%s-%s"%[sortie.id,serial]; serial+=1
						while s.roster.persons.has(id) or persons.has(id): id="enemy-%s-%s"%[sortie.id,serial]; serial+=1
						var person: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_person(ctx.db,id,def.id)
						if not Result.is_ok(person): return person
						var role: String="soul" if def.kind=="soul" else "pilot"
						person.value["seat"]={"mech":"enemy-%s"%enemy.size(),"role":role}
						persons[id]=person.value; used[def.id]=true; spawn.persons.append({"id":id,"seat":role})
				enemy.append(spawn)
			continue
		if not grade in allowed: continue
		var pool: Array=candidates.filter(func(m: Dictionary) -> bool: return m.grade==grade)
		if count>0 and pool.is_empty(): return Result.failure("missing monster grade: "+grade)
		for i in count:
			var draw:=Rng.next_int(s.rng,pool.size())
			if not Result.is_ok(draw): return draw
			enemy.append({"monster":pool[draw.value].id,"at":"zone"})
	if not encounter.has("units") and (snapshot.depth=="core" or encounter.get("anchorHere")) and snapshot.get("phase")!="opening" and family_def!=null and family_def.get("anchor"): enemy.append({"monster":family_def.anchor,"at":"zone"})
	return Result.success(enemy) if not enemy.is_empty() else Result.failure("empty encounter budget")
