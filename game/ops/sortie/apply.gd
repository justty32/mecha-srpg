extends RefCounted
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Result=preload("res://game/core/result.gd")
const State=preload("res://game/ops/sortie/apply_state.gd")
const Units=preload("res://game/ops/sortie/apply_units.gd")
const Loot=preload("res://game/ops/sortie/apply_loot.gd")
const Rift=preload("res://game/ops/sortie/apply_rift.gd")
const Outcome=preload("res://game/ops/sortie/outcome.gd")

static func apply_battle_result(s: Dictionary,ctx: Dictionary,sortie: Dictionary,result: Dictionary) -> Dictionary:
	if s.log.any(func(e: Dictionary) -> bool: return e.type=="BattleResolved" and e.payload.sortie==sortie.id): return Result.success(null)
	var classification:=Outcome.classify_outcome(result,sortie)
	var outcome: String=classification.outcome
	var won: bool=outcome in ["win","repelled"]
	var payload: Dictionary={"sortie":sortie.id,"hash":result.log.hash,"rounds":result.rounds,"winner":result.winner if result.winner!=null else "none","outcome":outcome,"killRatio":classification.killRatio}
	if sortie.trigger=="operation": payload["operation"]=sortie.operation; payload["contract"]=sortie.contract
	var resolved: Dictionary=ctx.emit.call("BattleResolved",payload)
	if not Result.is_ok(resolved): return resolved
	var ref: String=load("res://game/ops/state/events.gd").event_ref(resolved.value)
	var ordered: Array=sortie.units.duplicate(); ordered.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.mech<b.mech)
	var enemy: Array=result.units.filter(func(u: Dictionary) -> bool: return State.own_id(ordered,u.id)==null and u.state.owner=="enemy")
	var guests: Dictionary={}
	for unit: Dictionary in result.units:
		if State.own_id(ordered,unit.id)==null and unit.state.owner=="player" and unit.status!="captured": guests[unit.id]=true
	var personal: Dictionary={}
	for unit: Dictionary in ordered:
		for id: Variant in unit.seats.values():
			if id: personal[id]=true
	var deferred: Dictionary={}
	var collected: Dictionary={}
	for loot: Dictionary in result.loot:
		if loot.get("collected",false): collected[loot.fromUnit]=true
	if sortie.trigger=="operation":
		for entry: Dictionary in result.units:
			var loan: Variant=s.contracts.get(Optional.nullish(sortie,"contract",""),{}).get("merc",{}).get("loans",{}).get(entry.id)
			if loan!=null and entry.status=="dead": loan["destroyed"]=true
			if loan!=null and entry.status=="derelict-lost": loan["lost"]=true
	var units:=Units.apply(s,ctx,sortie,result,ordered,guests,personal,collected,deferred)
	if not Result.is_ok(units): return units
	var people: Array=result.persons.duplicate(); people.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.id<b.id)
	for entry: Dictionary in people:
		if not personal.has(entry.id) or not s.roster.persons.has(entry.id): continue
		var persisted:=State.person_after(ctx,s.roster.persons[entry.id],entry.state,entry.xpGained)
		if not Result.is_ok(persisted): return persisted
		var person: Dictionary=persisted.value; s.roster.persons[entry.id]=person
		if person.get("seat") and (not s.mechs.has(person.seat.mech) or not person.id in s.mechs[person.seat.mech].seats.values()): person.erase("seat")
		if entry.status=="dead" or person.pools.get("hp",{}).get("cur")==0:
			var death: Dictionary=load("res://game/ops/crew/index.gd").register_death(s,ctx,entry.id,"battle")
			if not Result.is_ok(death): return death
	var returned: Dictionary=load("res://game/ops/crew/index.gd").roster_return(s,ctx)
	if not Result.is_ok(returned): return returned
	var growth: Dictionary=load("res://game/ops/crew/cockpit_growth.gd").cockpit_growth(s,ctx,sortie,result)
	if not Result.is_ok(growth): return growth
	for unit: Dictionary in ordered:
		var beast: Variant=s.restraint.beasts.get(unit.mech)
		var cfg: Variant=load("res://game/ops/crew/restraint.gd").beast_rules(s,ctx,unit.mech) if beast!=null else null
		if beast==null or cfg==null: continue
		s.flags["battles:"+unit.mech]=s.flags.get("battles:"+unit.mech,0)+1
		if beast.kind=="live":
			var ids: Array=personal.keys(); ids.sort()
			for id: String in ids:
				if s.roster.persons.has(id): beast.bond[id]=minf(100,beast.bond.get(id,0)+cfg.bondPerBattle)
		var offered: Dictionary=load("res://game/ops/crew/names.gd").offer_nickname(s,ctx,unit.mech)
		if not Result.is_ok(offered): return offered
	var loot:=Loot.apply(s,ctx,sortie,result,ref,collected,deferred,guests)
	if not Result.is_ok(loot): return loot
	var contract: Variant=s.contracts.get(Optional.nullish(sortie,"contract",""))
	var retry: bool=outcome in ["timeout","withdrew"]
	if contract!=null and sortie.trigger!="operation":
		var deaths: Array=[]
		for event: Dictionary in result.get("events",[]):
			if event.type=="UnitDied" and enemy.any(func(u: Dictionary) -> bool: return u.id==event.payload.unit):
				var death: Dictionary=event.duplicate(); death["payload"]=event.payload.duplicate()
				death.payload["unit"]=sortie.id+"/"+event.payload.unit; deaths.append(death)
		load("res://game/ops/contracts/index.gd").tally_heads(contract,deaths)
		if not contract.get("settled",false) and contract.status in ["active","stage"]:
			contract["consecutiveDraws"]=contract.get("consecutiveDraws",0)+1 if retry else 0
			if not retry or s.clock.day>contract.deadlineDay:
				var rules:=Outcome.retreat_rules(ctx)
				if not Result.is_ok(rules): return rules
				var template: Dictionary=ctx.world.require_def("contract",contract.template)
				if not Result.is_ok(template): return template
				var factor: float=rules.value.clearBase+rules.value.clearKillShare*classification.killRatio if outcome=="repelled" and template.value.kind=="clear" else 1.0
				var status: String="failed" if retry else "done" if won else "partial" if result.reason=="partial" else "failed"
				var settled: Dictionary=load("res://game/ops/contracts/index.gd").settle_contract(s,ctx,contract.id,status,factor)
				if not Result.is_ok(settled): return settled
	var rift:=Rift.apply(s,ctx,sortie,result,ordered,guests,contract,outcome,won)
	if not Result.is_ok(rift): return rift
	for event: Dictionary in result.get("events",[]):
		if event.type!="AbilityUsed" or not event.payload.get("ability") is String: continue
		var id: String=event.payload.unit if event.payload.get("unit") is String else ""
		if State.own_id(ordered,id)==null: continue
		var ability: Variant=ctx.db.get_def("ability",event.payload.ability)
		if ability==null: continue
		if "capture" in ability.tags: s.inventory.tickets["restraint"]=maxf(0,s.inventory.tickets.restraint-1)
		if "airstrike" in ability.tags: s.inventory.tickets["airstrike"]=maxf(0,s.inventory.tickets.airstrike-1)
	if sortie.trigger=="operation":
		var applied: Dictionary=load("res://game/ops/war/merc.gd").apply_operation_battle(s,ctx,sortie,result)
		if not Result.is_ok(applied): return applied
	var actors: Dictionary=load("res://game/ops/world/encounter.gd").settle_encounter_actors(s,ctx,sortie,result)
	if not Result.is_ok(actors): return actors
	if s.get("pendingBattle",{}).get("id")==sortie.id: s.erase("pendingBattle")
	return Result.success(null)
