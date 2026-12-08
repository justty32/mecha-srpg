extends RefCounted
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Result=preload("res://game/core/result.gd")

static func validate_sortie(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
	if ctx.world.get_def("map",sortie.loc.map)==null or Optional.nullish(sortie,"place") and not s.places.has(sortie.place): return Result.failure("unknown-place")
	if sortie.units.is_empty(): return Result.failure("empty-sortie")
	var scripts: Array=load("res://game/ops/world/lords.gd").lord_scripts(ctx)
	var pending: Dictionary=s.get("pendingBattle",{})
	if Optional.nullish(sortie,"lordEncounter") or Optional.nullish(pending,"lordEncounter") and pending.get("id")==sortie.id:
		var script: Variant=null
		for candidate: Dictionary in scripts:
			if candidate.lord==Optional.nullish(sortie,"lordEncounter",{}).get("lord"): script=candidate; break
		var lord: Variant=s.get("namedLords",{}).get(script.lord) if script!=null else null
		if script==null or lord==null: return Result.failure("invalid-lord-sortie")
		var in_bay: bool=load("res://game/ops/world/lords.gd").in_lord_bay(s,script)
		if Optional.nullish(sortie,"lordEncounter",{}).get("beat")!="gate" or lord.gate!="accepted" or lord.gateSortie!=sortie.id or pending.get("id")!=sortie.id or Optional.nullish(pending,"lordEncounter",{}).get("lord")!=script.lord or lord.get("battleFinished",false) or lord.gateDay!=s.clock.day or s.clock.month!=script.gate.month or s.clock.dom!=script.gate.dom or not in_bay or Optional.nullish(sortie,"place")!=script.gate.place or Optional.nullish(sortie,"contract") or Optional.nullish(sortie,"rift") or sortie.trigger!="defend" or sortie.supplies.shipOverhead or sortie.loc.map!=pending.loc.map or sortie.loc.cell.x!=pending.loc.cell.x or sortie.loc.cell.y!=pending.loc.cell.y: return Result.failure("invalid-lord-sortie")
	if sortie.trigger=="operation":
		var contract: Variant=s.contracts.get(Optional.nullish(sortie,"contract",""))
		var operation: Variant=null
		if contract!=null: operation=load("res://game/ops/war/merc.gd").join_operation(s,contract)
		if contract==null or operation==null or contract.status!="active" or operation.phase!="engage" or sortie.get("operation")!=operation.id: return Result.failure("inactive-operation")
		var force: Dictionary=load("res://game/ops/war/merc.gd").join_force(s,contract,operation)
		if s.ship.get("path") or not load("res://game/ops/war/loc.gd").same_region(s.ship.pos,force.pos) or not load("res://game/ops/war/loc.gd").same_region(sortie.loc,force.pos): return Result.failure("operation-not-present")
		if pending.get("id")!=sortie.id or pending.get("contract")!=contract.id: return Result.failure("operation-not-pending")
	var overhead: bool=s.ship.pos.map==sortie.loc.map and s.ship.pos.cell.x==sortie.loc.cell.x and s.ship.pos.cell.y==sortie.loc.cell.y
	if not overhead and Optional.nullish(sortie,"place"):
		var at: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
		if not Result.is_ok(at): return at
		overhead=at.value==sortie.place
	if sortie.supplies.shipOverhead and (not overhead or s.ship.get("path") and sortie.trigger!="ambush"): return Result.failure("ship-not-overhead")
	for pair: Array in [[sortie.supplies.airstrikeTickets,s.inventory.tickets.airstrike],[sortie.supplies.restraintRounds,s.inventory.tickets.restraint]]:
		if not (pair[0] is int or pair[0] is float) or not is_finite(float(pair[0])) or floorf(float(pair[0]))!=pair[0] or pair[0]<0 or pair[0]>pair[1]: return Result.failure("insufficient-supplies")
	if Optional.nullish(sortie,"contract"):
		var contract: Variant=s.contracts.get(sortie.contract)
		if contract==null or not contract.status in ["active","stage"]: return Result.failure("inactive-contract")
		for script: Dictionary in scripts:
			if not script.contracts.is_empty() and script.contracts[0].get("template")==contract.template and s.get("namedLords",{}).get(script.lord,{}).get("status")!="northward": return Result.failure("lord-observation-expired")
		if contract.get("operation") and sortie.trigger!="operation": return Result.failure("operation-required")
		if sortie.trigger!="operation" and (contract.target.place!=Optional.nullish(sortie,"place") or Optional.nullish(sortie,"rift") and contract.target.get("rift")!=sortie.rift): return Result.failure("wrong-target")
	var people: Dictionary={}
	var mechs: Dictionary={}
	for unit: Dictionary in sortie.units:
		if unit.has("crew") and unit.crew!="ai": return Result.failure("invalid-crew")
		var mech: Variant=s.mechs.get(unit.mech)
		if mech==null or not unit.mech in s.hangar.bays and not unit.mech in s.restraint.slots: return Result.failure("mech-not-in-hangar")
		if mechs.has(unit.mech): return Result.failure("duplicate-mech")
		mechs[unit.mech]=true
		if mech.id in s.hangar.dormant: return Result.failure("dormant")
		if s.jobs.any(func(j: Dictionary) -> bool: return j.target==mech.id and (j.paid or j.doneHours>0) and j.doneHours<j.needHours): return Result.failure("job-in-progress")
		var frame: Variant=ctx.db.get_def("frame",mech.frame)
		if frame==null: return Result.failure("unknown-frame")
		var body: Dictionary=ctx.db.require_def("bodyplan",frame.bodyPlan)
		if not Result.is_ok(body): return body
		var seats: Array=[]
		for part: Dictionary in body.value.parts: seats.append_array(part.get("seats",[]))
		var beast: Variant=s.restraint.beasts.get(mech.id)
		if beast!=null and beast.kind=="live":
			if unit.seats.values().any(func(id: Variant) -> bool: return id!=null and id!="") or unit.controlMode!="instinct": return Result.failure("captured-requires-instinct")
			if beast.wear>=100 or s.flags.get("molting:"+mech.id): return Result.failure("beast-unavailable")
			var installed:=false
			for part: Dictionary in mech.parts.values():
				for id: Variant in part.components.values():
					if not id: continue
					var def: Variant=id
					for item: Dictionary in s.inventory.components:
						if item.id==id: def=item.def; break
					var component: Variant=ctx.db.get_def("component",def)
					if component!=null and "restraint" in component.tags: installed=true
			if not installed: return Result.failure("missing-restraint")
		var bonds: Dictionary=s.get("crew",{}).get("bonds",{})
		var bond: Variant=bonds.get(mech.id)
		if frame.cls=="ancient" and (bond==null or unit.seats.get(bond.seat)!=bond.person): return Result.failure("seat-locked")
		var seat_ids: Array=unit.seats.keys(); seat_ids.sort()
		for seat_id: String in seat_ids:
			var pid: Variant=unit.seats[seat_id]
			if pid==null: continue
			if not pid: return Result.failure("unknown-person")
			var person: Variant=s.roster.persons.get(pid)
			if person==null or s.roster.dead.any(func(d: Dictionary) -> bool: return d.person==pid) or person.pools.get("hp",{}).get("cur")==0: return Result.failure("person-dead")
			if s.flags.get("withering:"+pid) or person.effects.any(func(e: Dictionary) -> bool: return e.effect.split("/")[-1]=="withering"): return Result.failure("withering")
			if people.has(pid): return Result.failure("duplicate-person")
			people[pid]=true
			var seat: Variant=null
			for candidate: Dictionary in seats:
				if candidate.id==seat_id: seat=candidate; break
			var definition: Dictionary=ctx.db.require_def("person",person.def)
			if not Result.is_ok(definition): return definition
			if seat==null or not ("soul" if definition.value.kind=="soul" else "pilot") in seat.accepts and not "passenger" in seat.accepts: return Result.failure("seat-incompatible")
			for id: String in bonds:
				if bonds[id].person==pid and (id!=mech.id or bonds[id].seat!=seat_id): return Result.failure("seat-locked")
	return {"ok":true}
