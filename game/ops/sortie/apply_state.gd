extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Result=preload("res://game/core/result.gd")
const Num=preload("res://game/core/numexpr.gd")

static func clean_pool(pool: Dictionary) -> Dictionary:
	var out: Dictionary=pool.duplicate()
	out["max"]=pool.max if is_finite(float(pool.max)) else 9007199254740991
	return out

static func persist_pools(before: Dictionary,after: Dictionary,decls: Array,attrs: Dictionary) -> Dictionary:
	var cloned_out: Dictionary=Clone.clone_value(before)
	if not cloned_out.ok: return cloned_out
	var out: Dictionary=cloned_out.value
	var ev: Dictionary={"ref":Num.object_refs({"self":{"attrs":attrs,"pools":after}}),"hasTag":func(_tag: String) -> bool: return false}
	var ids: Array=before.keys(); ids.sort()
	for id: String in ids:
		if not after.get(id): continue
		out[id]=clean_pool(after[id])
		var decay: Variant=null
		for declaration: Dictionary in decls:
			if declaration.id==id: decay=declaration.get("decayCurve"); break
		if decay!=null:
			var baseline:=Num.eval_num(decay.baseline,ev)
			if not Result.is_ok(baseline): return baseline
			out[id]["cur"]=maxf(0,baseline.value)
	return Result.success(out)

static func mech_after(s: Dictionary,ctx: Dictionary,before: Dictionary,after: Dictionary) -> Dictionary:
	var cloned_mech: Dictionary=Clone.clone_value(after)
	if not cloned_mech.ok: return cloned_mech
	var mech: Dictionary=cloned_mech.value
	var frame: Dictionary=ctx.db.require_def("frame",before.frame)
	if not Result.is_ok(frame): return frame
	mech["id"]=before.id; mech["frame"]=before.frame; mech["owner"]=before.owner
	if before.has("aiBattles"): mech["aiBattles"]=before.aiBattles
	var decls: Array=frame.value.pools.duplicate()
	var parts: Array=before.parts.keys(); parts.sort()
	for part: String in parts:
		var slots: Array=before.parts[part].components.keys(); slots.sort()
		for slot: String in slots:
			var id: Variant=before.parts[part].components[slot]
			if not id: continue
			var def: String=component_def(s,id)
			var component: Dictionary=ctx.db.require_def("component",def)
			if not Result.is_ok(component): return component
			decls.append_array(component.value.pools)
	var pools:=persist_pools(before.pools,after.pools,decls,frame.value.baseAttrs)
	if not Result.is_ok(pools): return pools
	var contribs:=Clone.clone_value(before.contribs)
	if not contribs.ok: return contribs
	mech["pools"]=pools.value; mech["contribs"]=contribs.value; mech["cooldowns"]={}; mech["sustained"]=[]
	return Result.success(mech)

static func person_after(ctx: Dictionary,before: Dictionary,after: Dictionary,xp_gained: Variant) -> Dictionary:
	var cloned_p: Dictionary=Clone.clone_value(after)
	if not cloned_p.ok: return cloned_p
	var p: Dictionary=cloned_p.value
	var def: Dictionary=ctx.db.require_def("person",before.def)
	if not Result.is_ok(def): return def
	p["id"]=before.id; p["def"]=before.def
	for key in ["abilities","driveHours","maxDrivenGrade"]:
		if before.has(key): p[key]=before[key].duplicate() if before[key] is Array else before[key]
	var pools:=persist_pools(before.pools,after.pools,def.value.pools,before.attrsBase)
	if not Result.is_ok(pools): return pools
	p["pools"]=pools.value; p["xp"]=maxf(after.xp,before.xp+xp_gained); p.will["burden"]=p.pools.get("burden",{}).get("cur",0)
	return Result.success(p)

static func component_def(s: Dictionary,id: String) -> String:
	for component: Dictionary in s.inventory.components:
		if component.id==id: return component.def
	return id

static func detach_mech(s: Dictionary,id: String) -> void:
	s.hangar["bays"]=s.hangar.bays.map(func(m: Variant) -> Variant: return null if m==id else m)
	s.hangar["dormant"]=s.hangar.dormant.filter(func(m: String) -> bool: return m!=id)
	s.inventory["mechs"]=s.inventory.mechs.filter(func(m: String) -> bool: return m!=id)
	s.restraint["slots"]=s.restraint.slots.map(func(m: Variant) -> Variant: return null if m==id else m); s.restraint.beasts.erase(id)
	var ids: Array=s.roster.persons.keys(); ids.sort()
	for pid: String in ids:
		if s.roster.persons[pid].get("seat",{}).get("mech")==id:
			s.roster.persons[pid].erase("seat")
			if s.roster.employment.has(pid): s.roster.employment[pid].erase("seat")

static func loot_place(s: Dictionary,sortie: Dictionary) -> String:
	return Optional.nullish(sortie,"place",s.rifts.get(Optional.nullish(sortie,"rift",""),{}).get("site",""))

static func stash(s: Dictionary,sortie: Dictionary,bundle: Dictionary) -> void:
	var place: Variant=s.places.get(loot_place(s,sortie))
	if place!=null:
		var stored: Dictionary=bundle.duplicate(); stored["day"]=s.clock.day; place.wreckage.append(stored)

static func cargo_used(s: Dictionary) -> float:
	var total: float=s.inventory.components.size()+s.inventory.relics.size()
	var keys: Array=s.ledger.balances.keys(); keys.sort()
	for key: String in keys:
		if key.begins_with("stock:") and key!="stock:fuel": total+=s.ledger.balances[key]
	return total

static func component_loot(s: Dictionary,sortie: Dictionary,items: Array) -> void:
	var overflow: Array=[]
	for item: Dictionary in items:
		if cargo_used(s)<s.ship.capacity.cargo: s.inventory.components.append(item)
		else: overflow.append(item)
	if not overflow.is_empty(): stash(s,sortie,{"components":overflow,"materials":{}})

static func layer_hp(part: Dictionary) -> float:
	var hp: float=INF
	for layer: Dictionary in part.layers: hp=minf(hp,layer.hp)
	return hp

static func own_id(ordered: Array,id: String) -> Variant:
	for unit: Dictionary in ordered:
		if unit.mech==id: return unit.mech
	if RegEx.create_from_string("^player-\\d+$").search(id)!=null:
		var index: int=int(id.substr(7))
		if index<ordered.size(): return ordered[index].mech
	return null
