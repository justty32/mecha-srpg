extends RefCounted
const Result=preload("res://game/core/result.gd")
const Rng=preload("res://game/core/rng.gd")

static func command_legal(s: Dictionary,ctx: Dictionary,cmd: Dictionary) -> bool:
	# 此內建探測不傳入 callback，僅回傳 bool；working/output 從未外洩。
	var output: Dictionary=load("res://game/ops/time/commands.gd").apply_command(s,ctx.db,ctx.world,cmd,{"releaseTransientCache":true})
	var legal: bool=output.result.ok
	if not is_same(output.state,s): load("res://game/ops/world/actors.gd").forget_state_cache(output.state,ctx.world)
	return legal

static func battle_available(ctx: Dictionary) -> bool: return ctx.get("battleAvailable",true)!=false

static func choice(s: Dictionary,ctx: Dictionary) -> Dictionary:
	if s.pendingChoices.is_empty(): return Result.success(null)
	var prompt: Dictionary=s.pendingChoices[0]
	var place: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
	if not Result.is_ok(place): return place
	var scope: Dictionary={}
	if place.value!=null: scope["place"]=place.value
	for key in ["person","faction"]:
		if prompt.has(key): scope[key]=prompt[key]
	for i in prompt.choices.size():
		var c: Dictionary=prompt.choices[i]
		if not c.get("requires"): return Result.success({"v":"choose","choice":i+1})
		var valid: Dictionary=load("res://game/ops/content/cond.gd").eval_ops_cond(s,ctx,c.requires,scope)
		if not Result.is_ok(valid): return valid
		if valid.value: return Result.success({"v":"choose","choice":i+1})
	return Result.failure("prompt-without-legal-choice")

static func encounter_choice(s: Dictionary,ctx: Dictionary,policy: String="idle") -> Dictionary:
	if not s.get("pendingEncounter"): return Result.success(null)
	var options: Dictionary=load("res://game/ops/world/encounter.gd").encounter_options(s,ctx)
	if not Result.is_ok(options): return options
	var legal: Array=options.value.filter(func(c: Dictionary) -> bool: return not c.get("disabled") and (battle_available(ctx) or c.n in [1,3]))
	if legal.is_empty():
		var strength: Dictionary=load("res://game/ops/world/encounter.gd").estimate_ship_strength(s,ctx)
		if not Result.is_ok(strength): return strength
		return Result.success({"v":"choose","choice":4}) if strength.value<=0 else Result.failure("encounter-without-resolvable-choice")
	var target: Variant=s.actors.get(s.pendingEncounter.actor)
	var can_fight: bool=false
	if battle_available(ctx):
		var units:=all_units(s,ctx)
		if not Result.is_ok(units): return units
		can_fight=not units.value.is_empty()
	var peaceful: Array=legal.filter(func(c: Dictionary) -> bool: return c.n in [1,3])
	var choices: Array=peaceful if not peaceful.is_empty() else legal
	var preferred: Variant=1
	if policy=="random":
		var draw:=Rng.next_int(s.rng.duplicate(),choices.size())
		if not Result.is_ok(draw): return draw
		preferred=choices[draw.value].n
	elif policy=="greedy" and (target==null or target.kind!="swarm") and legal.any(func(c: Dictionary) -> bool: return c.n==3): preferred=3
	elif policy=="greedy" and legal.any(func(c: Dictionary) -> bool: return c.n==1): preferred=1
	elif (policy=="idle" or not can_fight or not legal.any(func(c: Dictionary) -> bool: return c.n==1)) and (target==null or target.kind!="swarm") and legal.any(func(c: Dictionary) -> bool: return c.n==3): preferred=3
	var selected: Variant=legal[0].n
	for c: Dictionary in legal:
		if c.n==preferred: selected=c.n; break
	return Result.success({"v":"choose","choice":selected})

static func combat_ready(s: Dictionary,ctx: Dictionary,id: String) -> Dictionary:
	var mech: Variant=s.mechs.get(id)
	if mech==null: return Result.success(false)
	var frame: Dictionary=ctx.db.require_def("frame",mech.frame)
	if not Result.is_ok(frame): return frame
	var body: Dictionary=ctx.db.require_def("bodyplan",frame.value.bodyPlan)
	if not Result.is_ok(body): return body
	for part: Dictionary in body.value.parts:
		if ("core" in part.functions or "locomotion" in part.functions) and (not mech.parts.has(part.id) or mech.parts[part.id].broken): return Result.success(false)
	if s.jobs.any(func(j: Dictionary) -> bool: return j.target==id and (j.paid or j.doneHours>0) and j.doneHours<j.needHours): return Result.success(false)
	var abilities: Array=frame.value.innateAbilities.duplicate()
	for part: Dictionary in body.value.parts:
		var part_state: Variant=mech.parts.get(part.id)
		if part_state==null or part_state.broken: continue
		var components: Array=[]
		var slots: Array=part_state.components.keys(); slots.sort()
		for slot: String in slots:
			var component: Variant=part_state.components[slot]
			if not component: continue
			var def: String=load("res://game/ops/sortie/apply_state.gd").component_def(s,component)
			var item: Variant=ctx.db.get_def("component",def)
			if item!=null: components.append(item)
		var layer_index: int=part_state.layers.size()-components.filter(func(c: Dictionary) -> bool: return c.has("hp")).size()
		for component: Dictionary in components:
			var layer: Variant=null
			if component.has("hp"):
				if layer_index<part_state.layers.size(): layer=part_state.layers[layer_index]
				layer_index+=1
			if component.has("hp") and (layer==null or layer.broken or layer.hp<=0): continue
			abilities.append_array(component.abilities)
	for id_ability: String in abilities:
		var ability: Dictionary=ctx.db.require_def("ability",id_ability)
		if not Result.is_ok(ability): return ability
		if ability.value.mode!="activated": continue
		var ammo: Dictionary={}
		if ability.value.get("ammoPool"): ammo[ability.value.ammoPool]=true
		for cost: Dictionary in ability.value.costs:
			if cost.pool.begins_with("ammo"): ammo[cost.pool]=true
		if ammo.keys().all(func(pool: String) -> bool: return mech.pools.get(pool,{}).get("cur",0)>0): return Result.success(true)
	return Result.success(false)

static func all_units(s: Dictionary,ctx: Dictionary,steady: bool=false) -> Dictionary:
	var available: Array=s.roster.persons.keys(); available.sort()
	available=available.filter(func(id: String) -> bool: return not s.roster.dead.any(func(d: Dictionary) -> bool: return d.person==id) and s.roster.persons[id].pools.get("hp",{}).get("cur")!=0 and (not steady or s.roster.employment.get(id,{}).get("mood",0)>=0))
	var used: Dictionary={}
	var ids: Array=[]
	for id: Variant in s.hangar.bays:
		if id and not id in ids: ids.append(id)
	ids.sort()
	var out: Array=[]
	for id: String in ids:
		if id in s.hangar.dormant: continue
		var ready:=combat_ready(s,ctx,id)
		if not Result.is_ok(ready): return ready
		if not ready.value: continue
		var mech: Dictionary=s.mechs[id]
		var frame: Dictionary=ctx.db.require_def("frame",mech.frame)
		if not Result.is_ok(frame): return frame
		var captured: bool=s.flags.get("captured:"+id)==1 or ctx.db.all("species").any(func(sp: Dictionary) -> bool: return sp.capture.frame==frame.value.id)
		var seats: Dictionary={}
		if not captured:
			var body: Dictionary=ctx.db.require_def("bodyplan",frame.value.bodyPlan)
			if not Result.is_ok(body): return body
			var body_seats: Array=[]
			for part: Dictionary in body.value.parts: body_seats.append_array(part.get("seats",[]))
			body_seats.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.id<b.id)
			for seat: Dictionary in body_seats:
				var compatible: Array=[]
				for pid: String in available:
					if used.has(pid): continue
					var person: Dictionary=ctx.db.require_def("person",s.roster.persons[pid].def)
					if not Result.is_ok(person): return person
					if ("soul" if person.value.kind=="soul" else "pilot") in seat.accepts: compatible.append(pid)
				var occupant: Variant=mech.seats.get(seat.id)
				var person: Variant=occupant if occupant and occupant in available and occupant in compatible else compatible[0] if not compatible.is_empty() else null
				seats[seat.id]=person
				if person: used[person]=true
		var kinds: Array=[]
		for pid: Variant in seats.values():
			if not pid: continue
			var person: Dictionary=ctx.db.require_def("person",s.roster.persons[pid].def)
			if not Result.is_ok(person): return person
			kinds.append(person.value.kind)
		var mode: String="instinct" if captured else "shared" if "human" in kinds and "soul" in kinds else "pilot" if "human" in kinds else "soul" if "soul" in kinds else "none"
		if mode!="none": out.append({"mech":id,"seats":seats,"controlMode":mode})
	return Result.success(out)

static func repair_job(s: Dictionary,ctx: Dictionary) -> Dictionary:
	var ids: Array=[]
	for id: Variant in s.hangar.bays:
		if id and not id in ids: ids.append(id)
	ids.sort()
	for id: String in ids:
		if not s.mechs.has(id): continue
		var mech: Dictionary=s.mechs[id]
		var frame: Dictionary=ctx.db.require_def("frame",mech.frame)
		if not Result.is_ok(frame): return frame
		var body: Dictionary=ctx.db.require_def("bodyplan",frame.value.bodyPlan)
		if not Result.is_ok(body): return body
		var parts: Array=body.value.parts.duplicate(); parts.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.id<b.id)
		for part: Dictionary in parts:
			for layer in part.layers.size():
				var def: Dictionary=part.layers[layer]
				var layers: Array=mech.parts.get(part.id,{}).get("layers",[])
				if layer>=layers.size() or layers[layer].hp>=def.hp or s.jobs.any(func(j: Dictionary) -> bool: return j.target==id and j.get("part")==part.id and j.get("layer")==layer and j.kind in ["repair","rebuild"]): continue
				var cmd: Dictionary={"v":"queue","job":{"kind":"rebuild" if def.structural and layers[layer].hp<=0 else "repair","target":id,"part":part.id,"layer":layer}}
				if command_legal(s,ctx,cmd): return Result.success(cmd)
	return Result.success(null)
