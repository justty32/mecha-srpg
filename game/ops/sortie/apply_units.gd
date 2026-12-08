extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Result=preload("res://game/core/result.gd")
const State=preload("res://game/ops/sortie/apply_state.gd")

static func _id(s: Dictionary,kind: String) -> Dictionary: return load("res://game/ops/state/ids.gd").next_id(s,kind)

static func apply(s: Dictionary,ctx: Dictionary,sortie: Dictionary,result: Dictionary,ordered: Array,guests: Dictionary,personal: Dictionary,collected: Dictionary,deferred: Dictionary) -> Dictionary:
	var units: Array=result.units.duplicate(); units.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.id<b.id)
	for entry: Dictionary in units:
		if guests.has(entry.id): continue
		var id: Variant=State.own_id(ordered,entry.id)
		var before: Variant=s.mechs.get(id) if id!=null else null
		if before!=null:
			var persisted:=State.mech_after(s,ctx,before,entry.state)
			if not Result.is_ok(persisted): return persisted
			var mech: Dictionary=persisted.value; s.mechs[before.id]=mech
			if sortie.trigger=="operation" and before.id in s.contracts.get(Optional.nullish(sortie,"contract",""),{}).get("loans",[]): mech["loaned"]=sortie.contract
			var frame: Dictionary=ctx.db.require_def("frame",before.frame)
			if not Result.is_ok(frame): return frame
			if entry.status=="dead" and frame.value.cls=="ancient":
				if not before.id in s.hangar.dormant: s.hangar.dormant.append(before.id)
				s.flags["grudge:"+before.id]=1; mech["controlMode"]="none"
			elif entry.status in ["dead","derelict-lost"]:
				State.detach_mech(s,before.id)
				if entry.status=="derelict-lost":
					var payload: Dictionary={"mech":before.id,"loc":sortie.loc}
					if Optional.nullish(sortie,"place"): payload["node"]=sortie.place
					var emitted: Dictionary=ctx.emit.call("LostMech",payload)
					if not Result.is_ok(emitted): return emitted
				else:
					var items: Array=[]
					var parts: Array=mech.parts.keys(); parts.sort()
					for part: String in parts:
						var slots: Array=mech.parts[part].components.keys(); slots.sort()
						for slot: String in slots:
							var def: Variant=mech.parts[part].components[slot]
							if not def: continue
							var generated:=_id(s,"component")
							if not Result.is_ok(generated): return generated
							items.append({"id":generated.value,"def":def,"origin":"loot","layerHp":State.layer_hp(mech.parts[part])})
					if not collected.has(entry.id):
						State.component_loot(s,sortie,items.filter(func(item: Dictionary) -> bool: return not result.loot.any(func(loot: Dictionary) -> bool: return loot.fromUnit==entry.id and item.def in loot.components)))
				s.mechs.erase(before.id)
			elif entry.status=="derelict-recovered":
				var seats: Dictionary={}; var keys: Array=mech.seats.keys(); keys.sort()
				for seat: String in keys: seats[seat]=null
				mech["seats"]=seats; mech["controlMode"]="none"
				for pid: String in personal:
					if s.roster.persons.get(pid,{}).get("seat",{}).get("mech")==before.id: s.roster.persons[pid].erase("seat")
		elif entry.status=="captured" and entry.state.owner=="player":
			var captured:=_captured(s,ctx,sortie,entry)
			if not Result.is_ok(captured): return captured
		elif entry.status=="dead" and id==null:
			var corpse:=_corpse(s,ctx,sortie,result,entry,collected,deferred)
			if not Result.is_ok(corpse): return corpse
	return Result.success(null)

static func _captured(s: Dictionary,ctx: Dictionary,sortie: Dictionary,entry: Dictionary) -> Dictionary:
	var cloned_mech: Dictionary=Clone.clone_value(entry.state)
	if not cloned_mech.ok: return cloned_mech
	var mech: Dictionary=cloned_mech.value
	var species: Variant=load("res://game/ops/content/opseffect.gd").beast_species(ctx,mech.frame)
	var generated:=_id(s,"mech")
	if not Result.is_ok(generated): return generated
	mech["id"]=generated.value; mech["frame"]=species.capture.frame if species!=null else mech.frame
	mech["seats"]={}; mech["controlMode"]="instinct"; mech["owner"]="player"
	var pools: Array=mech.pools.keys(); pools.sort()
	for pool: String in pools: mech.pools[pool]=State.clean_pool(mech.pools[pool])
	s.mechs[mech.id]=mech; s.flags["captured:"+mech.id]=1
	var monster: Variant=null
	if entry.get("monster"):
		var found: Dictionary=ctx.db.require_def("monster",entry.monster)
		if not Result.is_ok(found): return found
		monster=found.value
	else: monster=ctx.db.get_def("monster",entry.state.frame)
	if not entry.get("monster") and monster==null:
		var frame: Dictionary=ctx.db.require_def("frame",mech.frame)
		if not Result.is_ok(frame): return frame
		var candidates: Array=ctx.db.all("monster").filter(func(m: Dictionary) -> bool: return species!=null and m.species==species.id and m.grade==frame.value.grade)
		if candidates.size()==1: monster=candidates[0]
	var admitted: Dictionary=load("res://game/ops/crew/restraint.gd").admit_beast(s,ctx,mech)
	if not Result.is_ok(admitted): return admitted
	if not admitted.value: State.stash(s,sortie,{"components":[],"materials":{},"mechs":[mech.id]})
	elif monster!=null and monster.get("epithet") and monster.grade in ["A","S"]:
		var named: Dictionary=load("res://game/ops/content/opseffect.gd").apply_ops_effect(s,ctx,{"nameMech":{"mech":mech.id,"name":monster.epithet,"by":"wild","kind":"epithet"}})
		if not Result.is_ok(named): return named
	return Result.success(null)

static func _corpse(s: Dictionary,ctx: Dictionary,sortie: Dictionary,result: Dictionary,entry: Dictionary,collected: Dictionary,deferred: Dictionary) -> Dictionary:
	var species: Variant=load("res://game/ops/content/opseffect.gd").beast_species(ctx,entry.state.frame)
	var cfg: Variant=ctx.world.get_def("beasts","beasts/"+species.family) if species!=null else null
	if species==null or cfg==null or deferred.has(entry.id) or collected.has(entry.id): return Result.success(null)
	deferred[entry.id]=true
	var loot: Dictionary={"components":[],"materials":{}}
	for item: Dictionary in result.loot:
		if item.fromUnit!=entry.id: continue
		var components: Array=item.components.duplicate(); components.sort()
		for def: String in components:
			var generated:=_id(s,"component")
			if not Result.is_ok(generated): return generated
			var component: Dictionary={"id":generated.value,"def":def,"origin":"loot"}
			for part: Dictionary in entry.state.parts.values():
				if def in part.components.values(): component["layerHp"]=State.layer_hp(part); break
			loot.components.append(component)
		for key: String in item.materials:
			var account: String=key if key.begins_with("stock:") else "stock:"+key
			var amount: Variant=item.materials[key]
			if not load("res://game/ops/state/ledger.gd").is_account(account) or not (amount is int or amount is float) or not is_finite(float(amount)) or amount<0: return Result.failure("invalid loot material: "+key)
			loot.materials[account]=loot.materials.get(account,0)+amount
	var corpse: Variant=ctx.db.rules.constants.get("battlefieldCorpseSalvage",0)
	if loot.components.is_empty() and loot.materials.is_empty() and corpse>0: loot.materials["stock:flesh"]=corpse
	var monster: Variant=ctx.db.get_def("monster",entry.state.frame)
	var grade: Variant=monster.grade if monster!=null else null
	if grade==null:
		var frame: Dictionary=ctx.db.require_def("frame",species.capture.frame)
		if not Result.is_ok(frame): return frame
		grade=frame.value.grade
	var generated:=_id(s,"carcass")
	if not Result.is_ok(generated): return generated
	var parts:=Clone.clone_value(entry.state.parts)
	if not parts.ok: return parts
	var carcass: Dictionary={"id":generated.value,"species":species.id,"grade":grade,"parts":parts.value,"decayPerDay":cfg.decay,"slot":-1}
	var place: String=State.loot_place(s,sortie)
	s.pendingChoices.append({"text":species.name+" 的屍體如何處理？","choices":[{"text":"拆","effects":[{"salvage":{"place":place,"loot":loot,"carcass":carcass,"keep":false}}]},{"text":"留整屍","requires":{"cmp":{"a":{"ref":"restraint.freeSlots"},"op":">","b":0}},"effects":[{"salvage":{"place":place,"loot":loot,"carcass":carcass,"keep":true}}]}]})
	return Result.success(null)
