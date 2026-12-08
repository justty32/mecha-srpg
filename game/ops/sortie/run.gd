extends RefCounted
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Validate=preload("res://game/ops/sortie/validate.gd")
const Outcome=preload("res://game/ops/sortie/outcome.gd")

static func _prepare_setup(s: Dictionary,_ctx: Dictionary,sortie: Dictionary,scenario: Dictionary,sim: Dictionary) -> Dictionary:
	var ids: Dictionary={}
	for unit: Dictionary in sim.setup.units:
		var before: String=unit.id
		var force_id: Variant=scenario.ops.get("forceIds",{}).get(before)
		if force_id: unit["id"]=force_id; ids[before]=force_id; continue
		if unit.owner!="player": unit["id"]=sortie.id+"/"+before; ids[before]=unit.id; continue
		var mech_id: String=scenario.ops.unitIds[int(before.substr(7))]
		var mech: Dictionary=s.mechs[mech_id]
		var selected: Dictionary={}
		for candidate: Dictionary in sortie.units:
			if candidate.mech==mech_id: selected=candidate; break
		unit["id"]=mech_id; ids[before]=mech_id
		unit["components"]={}
		var parts: Array=mech.parts.keys(); parts.sort()
		for part: String in parts:
			var slots: Array=mech.parts[part].components.keys(); slots.sort()
			for slot: String in slots:
				var component: Variant=mech.parts[part].components[slot]
				if not component: continue
				var def: Variant=component
				for item: Dictionary in s.inventory.components:
					if item.id==component: def=item.def; break
				unit.components[slot]=def
		for person: Dictionary in unit.get("persons",[]):
			var pid: Variant=selected.seats.get(person.seat)
			if not pid: return Result.failure("missing sortie seat: "+person.seat)
			person["id"]=pid
		unit["parts"]={}
		for id: String in mech.parts:
			var part:=Clone.clone_value({"layers":mech.parts[id].layers,"broken":mech.parts[id].broken})
			if not part.ok: return part
			unit.parts[id]=part.value
		unit["controlMode"]="scripted" if selected.get("crew")=="ai" and not selected.seats.values().any(func(id: Variant) -> bool: return id!=null and id!="") else selected.controlMode
		unit["core"]=mech.core
		if selected.get("crew"): unit["crew"]=selected.crew
		var effects:=Clone.clone_value(mech.effects)
		if not effects.ok: return effects
		unit["effects"]=effects.value
		var pools: Dictionary={}
		var keys: Array=mech.pools.keys(); keys.sort()
		for id: String in keys: pools[id]=mech.pools[id].cur
		pools.merge(unit.get("pools",{}),true); unit["pools"]=pools
	var slots: Array=sim.unitPolicies.keys(); slots.sort()
	for slot: String in slots:
		var policies: Dictionary={}
		var keys: Array=sim.unitPolicies[slot].keys(); keys.sort()
		for id: String in keys: policies[ids.get(id,id)]=sim.unitPolicies[slot][id]
		sim.unitPolicies[slot]=policies
	for objective: Dictionary in sim.setup.objectives:
		for field in ["target","unit"]:
			if objective.params.get(field) is String: objective.params[field]=ids.get(objective.params[field],objective.params[field])
		if objective.params.get("units") is Array:
			objective.params["units"]=objective.params.units.map(func(id: Variant) -> Variant: return ids.get(id,id) if id is String else id)
	return Result.success(null)

static func run_sortie(s: Dictionary,ctx: Dictionary,sortie: Dictionary,opts: Dictionary={}) -> Dictionary:
	var valid:=Validate.validate_sortie(s,ctx,sortie)
	if not valid.ok: return valid
	if opts.has("maxSteps") and (not (opts.maxSteps is int or opts.maxSteps is float) or not is_finite(float(opts.maxSteps)) or floorf(float(opts.maxSteps))!=opts.maxSteps or opts.maxSteps<0): return Result.failure("invalid-max-steps")
	var cloned_old_rng: Dictionary=Clone.clone_value(s.rng)
	if not cloned_old_rng.ok: return cloned_old_rng
	var old_rng: Dictionary=cloned_old_rng.value
	var old_counter: Variant=s.effectCounter
	var generated: Dictionary=load("res://game/ops/sortie/scenario.gd").generate_scenario(s,ctx,sortie)
	if not Result.is_ok(generated): return _restore(s,old_rng,old_counter,generated)
	var scenario: Dictionary=generated.value
	var setup: Dictionary=load("res://game/sim/run.gd").scenario_to_setup(ctx.db,scenario,scenario.seed)
	if not Result.is_ok(setup): return _restore(s,old_rng,old_counter,setup)
	var prepared:=_prepare_setup(s,ctx,sortie,scenario,setup.value)
	if not Result.is_ok(prepared): return _restore(s,old_rng,old_counter,prepared)
	var options: Dictionary={"db":ctx.db,"sim":setup.value,"seed":scenario.seed,"players":{"player":{"kind":"ai"},"enemy":{"kind":"ai"}}}
	if opts.has("maxSteps"): options["maxSteps"]=opts.maxSteps
	var run: Dictionary=load("res://game/sim/run.gd").run_battle(options)
	if not Result.is_ok(run): return _restore(s,old_rng,old_counter,run)
	if run.value.result==null: return _restore(s,old_rng,old_counter,Result.failure("battle-"+run.value.stopped))
	var result: Dictionary=run.value.result
	for unit: Dictionary in result.units:
		if s.mechs.has(unit.id) and sortie.units.any(func(u: Dictionary) -> bool: return u.mech==unit.id and u.controlMode=="instinct"): unit.state["frame"]=s.mechs[unit.id].frame
	var applied:=apply_sortie_result(s,ctx,sortie,result)
	if not Result.is_ok(applied): return _restore(s,old_rng,old_counter,applied)
	return {"ok":true,"result":result}

static func _restore(s: Dictionary,rng: Dictionary,counter: Variant,error: Dictionary) -> Dictionary:
	s["rng"]=rng; s["effectCounter"]=counter
	return error

static func sortie_battle_setup(input: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
	var cloned_s: Dictionary=Clone.clone_value(input)
	if not cloned_s.ok: return cloned_s
	var s: Dictionary=cloned_s.value
	var valid:=Validate.validate_sortie(s,ctx,sortie)
	if not valid.ok: return valid
	var generated: Dictionary=load("res://game/ops/sortie/scenario.gd").generate_scenario(s,ctx,sortie)
	if not Result.is_ok(generated): return generated
	var scenario: Dictionary=generated.value
	var sim: Dictionary=load("res://game/sim/run.gd").scenario_to_setup(ctx.db,scenario,scenario.seed)
	if not Result.is_ok(sim): return sim
	var prepared:=_prepare_setup(s,ctx,sortie,scenario,sim.value)
	if not Result.is_ok(prepared): return prepared
	return {"ok":true,"scenario":scenario,"sim":sim.value,"seed":scenario.seed}

static func apply_sortie_result(s: Dictionary,ctx: Dictionary,sortie: Dictionary,result: Dictionary) -> Dictionary:
	if s.log.any(func(e: Dictionary) -> bool: return e.type=="BattleResolved" and e.payload.sortie==sortie.id): return Result.success(null)
	var scripts: Array=load("res://game/ops/world/lords.gd").lord_scripts(ctx)
	var named: Array=[]
	for unit: Dictionary in result.units:
		if sortie.units.any(func(own: Dictionary) -> bool: return own.mech==unit.id): continue
		if scripts.any(func(c: Dictionary) -> bool: return unit.get("monster")==c.lord or unit.state.frame==c.lord): named.append(unit)
	var script: Variant=null
	for candidate: Dictionary in scripts:
		if candidate.lord==Optional.nullish(sortie,"lordEncounter",{}).get("lord"): script=candidate; break
	var lord: Variant=s.get("namedLords",{}).get(script.lord) if script!=null else null
	if named.any(func(u: Dictionary) -> bool: return script==null or u.get("monster")!=script.lord and u.state.frame!=script.lord): return Result.failure("invalid named lord result")
	if Optional.nullish(sortie,"lordEncounter"):
		if script==null or lord==null or lord.get("battleFinished",false) or lord.gate!="accepted" or lord.gateSortie!=sortie.id or s.get("pendingBattle",{}).get("id")!=sortie.id or lord.gateDay!=s.clock.day or sortie.lordEncounter.beat!="gate" or named.size()>1: return Result.failure("invalid lord encounter result")
		var captured: Array=named.filter(func(u: Dictionary) -> bool: return u.status=="captured")
		if not captured.is_empty():
			if lord.get("captured",false) or not result.get("events",[]).any(func(e: Dictionary) -> bool: return e.type=="PresenceEngaged" and named.any(func(u: Dictionary) -> bool: return u.id==e.payload.unit)) or not result.get("events",[]).any(func(e: Dictionary) -> bool: return e.type=="Captured"): return Result.failure("invalid unique lord capture")
			lord["captured"]=true
		lord["battleFinished"]=true; lord["gate"]="closed"; lord["status"]="gone"; lord["sinceDay"]=s.clock.day
		var outcome: String=Outcome.classify_outcome(result,sortie).outcome
		lord["wallOutcome"]=("won" if not named.is_empty() else "held") if outcome in ["win","repelled"] else outcome
		var city:=Clone.clone_value(s.places[script.gate.place])
		if not city.ok: return city
		lord["citySnapshot"]=city.value
		var emitted: Dictionary=ctx.emit.call("WanchaoWallResult",{"lord":script.lord,"outcome":lord.wallOutcome})
		if not Result.is_ok(emitted): return emitted
	elif not named.is_empty(): return Result.failure("named lord requires gate")
	var selected: Array=sortie.units.map(func(u: Dictionary) -> Variant: return u.mech)
	var priority: float=0
	for job: Dictionary in s.jobs: priority=maxf(priority,job.priority)
	var jobs: Array=s.jobs.duplicate(); jobs.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.id<b.id)
	for job: Dictionary in jobs:
		if job.target in selected and not job.paid and job.doneHours==0: priority+=1; job["priority"]=priority
	return load("res://game/ops/sortie/apply.gd").apply_battle_result(s,ctx,sortie,result)
