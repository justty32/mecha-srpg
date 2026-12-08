extends RefCounted
const Result=preload("res://game/core/result.gd")
const World=preload("res://game/ops/sim/invariants_world.gd")

static func check_invariants(s: Dictionary,world: Variant=null) -> Dictionary:
	var errors: Array=load("res://game/ops/state/ledger.gd").check_ledger(s)
	var checked:=World.check(s,world,errors)
	if not Result.is_ok(checked): return checked
	var sources: Dictionary={}
	for e: Dictionary in s.log: sources["event-%s"%int(e.seq)]=e.type
	for entry: Dictionary in s.ledger.entries:
		if entry.reason in ["faction-supply","join-pay","loan-loss"] and (not entry.get("ref") or not sources.get(entry.ref,"") in ["OperationResolved","AllySupplied"]): errors.append("war ledger source: %s"%int(entry.seq))
	for id: String in s.inventory.mechs:
		if s.mechs.get(id,{}).get("owner")=="faction" and not s.contracts.values().any(func(c: Dictionary) -> bool: return not c.get("settled",false) and id in c.get("loans",[])): errors.append("orphan faction loan: "+id)
	for contract: Dictionary in s.contracts.values():
		if contract.get("settled",false):
			for id: String in contract.get("loans",[]):
				if id in s.inventory.mechs or id in s.hangar.bays: errors.append("unreturned loan: %s/%s"%[contract.id,id])
	var ids: Array=s.mechs.keys(); ids.sort()
	for id: String in ids:
		var seats: Array=s.mechs[id].seats.keys(); seats.sort()
		for seat: String in seats:
			var person: Variant=s.mechs[id].seats[seat]
			if person!=null and not s.roster.persons.has(person): errors.append("missing seat person: %s/%s/%s"%[id,seat,person])
	ids=s.roster.persons.keys(); ids.sort()
	for id: String in ids:
		var seat: Variant=s.roster.persons[id].get("seat")
		if seat!=null and not s.mechs.has(seat.mech): errors.append("missing person seat mech: %s/%s"%[id,seat.mech])
	ids=s.roster.employment.keys(); ids.sort()
	for id: String in ids:
		var mech: Variant=s.roster.employment[id].get("seat")
		if mech and not s.mechs.has(mech): errors.append("missing employment seat mech: %s/%s"%[id,mech])
	for item: Dictionary in s.inventory.components:
		if item.get("boundTo") and not s.mechs.has(item.boundTo): errors.append("missing boundTo: %s/%s"%[item.id,item.boundTo])
	for beast: Dictionary in s.restraint.beasts.values():
		if not s.mechs.has(beast.mech): errors.append("missing beast mech: "+beast.mech)
	ids=s.roster.mastery.keys(); ids.sort()
	for person: String in ids:
		var nodes: Array=s.roster.mastery[person].keys(); nodes.sort()
		for node: String in nodes:
			var value: Variant=s.roster.mastery[person][node]
			if not World._finite_number(value) or value<0 or value>1: errors.append("mastery out of range: %s/%s"%[person,node])
	for key: String in s.get("relations",{}):
		var relation: Dictionary=s.relations[key]
		if relation.a>=relation.b or key!=relation.a+"|"+relation.b: errors.append("invalid relation key: "+key)
		if not s.factions.has(relation.a) or not s.factions.has(relation.b): errors.append("missing relation faction: "+key)
		if not World._finite_number(relation.value) or relation.value< -100 or relation.value>100: errors.append("relation out of range: "+key)
	for id: String in s.factions:
		var faction: Dictionary=s.factions[id]
		if faction.get("rnd") and (not World._finite_number(faction.rnd.points) or faction.rnd.points<0): errors.append("rnd points: "+id)
		for unit: Dictionary in faction.get("forces",{}).get("units",[]):
			if not World._finite_number(unit.count) or unit.count<0 or not World._finite_number(unit.readiness) or unit.readiness<0: errors.append("faction force: "+id)
	for op: Dictionary in s.get("operations",{}).values():
		if not World._finite_number(op.progress) or op.progress<0 or op.progress>1: errors.append("operation progress: "+op.id)
		if world!=null and world.get_def("map",op.target.loc.map)==null: errors.append("missing operation target: "+op.id)
		for unit: Dictionary in op.force.units:
			if not World._finite_number(unit.count) or unit.count<0 or floorf(unit.count)!=unit.count or unit.readiness<0 or unit.readiness>1: errors.append("force out of range: "+op.id)
		for slot: Dictionary in op.mercSlots:
			if not s.contracts.has(slot.contract): errors.append("missing operation contract: "+slot.contract)
	for shell: Dictionary in s.get("shells",{}).values():
		if not (shell.holder is String and shell.holder=="player") and not (s.factions.has(shell.holder) if shell.holder is String else s.places.has(shell.holder.ruin)): errors.append("missing shell holder: "+shell.id)
	if world!=null:
		for model: Dictionary in s.get("models",{}).values():
			if world.get_def("model",model.def)==null: errors.append("missing model def: "+model.def)
	return Result.success(errors)
