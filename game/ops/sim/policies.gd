extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Rng=preload("res://game/core/rng.gd")
const Units=preload("res://game/ops/sim/policy_units.gd")
const Supply=preload("res://game/ops/sim/policy_supply.gd")

static func _sortie(s: Dictionary,units: Array) -> Dictionary:
	var sortie: Dictionary=s.get("pendingBattle",{}).duplicate(); sortie["units"]=units
	return {"v":"sortie","sortie":sortie}

static func idle(s: Dictionary,ctx: Dictionary) -> Dictionary:
	var contact:=Units.encounter_choice(s,ctx)
	if not Result.is_ok(contact) or contact.value!=null: return contact
	var choice:=Units.choice(s,ctx)
	if not Result.is_ok(choice) or choice.value!=null: return choice
	if s.get("pendingBattle",{}).get("trigger")=="ambush" or not s.get("pendingBattle",{}).get("actors",[]).is_empty():
		var units:=Units.all_units(s,ctx)
		if not Result.is_ok(units): return units
		var cfg: Dictionary=load("res://game/ops/world/places.gd").world_rules(ctx)
		if not Result.is_ok(cfg): return cfg
		return Result.success(_sortie(s,units.value) if Units.battle_available(ctx) and load("res://game/ops/world/move.gd").available_fuel(s)<cfg.value.travel.retreatFuel and not units.value.is_empty() else {"v":"drift"})
	return Result.success({"v":"wait","days":1})

static func greedy(s: Dictionary,ctx: Dictionary) -> Dictionary:
	var contact:=Units.encounter_choice(s,ctx,"greedy")
	if not Result.is_ok(contact) or contact.value!=null: return contact
	var choice:=Units.choice(s,ctx)
	if not Result.is_ok(choice) or choice.value!=null: return choice
	if not s.get("pendingBattle",{}).get("actors",[]).is_empty():
		var units:=Units.all_units(s,ctx)
		if not Result.is_ok(units): return units
		return Result.success(_sortie(s,units.value) if Units.battle_available(ctx) and not units.value.is_empty() else {"v":"drift"})
	var contracts: Array=s.contracts.keys(); contracts.sort()
	var active: Variant=null
	for id: String in contracts:
		var c: Dictionary=s.contracts[id]
		if not c.get("operation") and c.status in ["active","stage"]: active=c; break
	var steady:=Units.all_units(s,ctx,true)
	if not Result.is_ok(steady): return steady
	var ready: bool=active!=null and not steady.value.is_empty()
	var unpaid: bool=s.jobs.any(func(j: Dictionary) -> bool: return s.mechs.has(j.target) and not j.paid and j.kind in ["repair","rebuild"])
	var fuel:=Supply.fuel_supply(s,ctx,steady.value.is_empty() and not unpaid)
	if not Result.is_ok(fuel) or fuel.value!=null: return fuel
	if not ready:
		var materials:=Supply.repair_materials(s,ctx)
		if not Result.is_ok(materials) or materials.value!=null: return materials
	for id: String in contracts:
		var c: Dictionary=s.contracts[id]
		if not c.get("operation") and c.status in ["active","stage"] and c.get("consecutiveDraws",0)>=2: return Result.success({"v":"drop","contract":c.id})
	if not ready:
		var repair:=Units.repair_job(s,ctx)
		if not Result.is_ok(repair) or repair.value!=null: return repair
	if s.ship.get("path") and not s.get("pendingBattle"): return Result.success({"v":"wait","days":1})
	var units:=Units.all_units(s,ctx,true)
	if not Result.is_ok(units): return units
	var fallback: Dictionary={"v":"drift"} if s.get("pendingBattle",{}).get("trigger")=="ambush" else {"v":"wait","days":1}
	if units.value.is_empty(): return Result.success(fallback)
	if units.value.size()==1:
		var mech: Dictionary=s.mechs[units.value[0].mech]
		var frame: Dictionary=ctx.db.require_def("frame",mech.frame)
		if not Result.is_ok(frame): return frame
		var body: Dictionary=ctx.db.require_def("bodyplan",frame.value.bodyPlan)
		if not Result.is_ok(body): return body
		for part: Dictionary in body.value.parts:
			if not mech.parts.has(part.id) or mech.parts[part.id].broken: return Result.success(fallback)
			for i in part.layers.size():
				if not part.layers[i].structural: continue
				var layers: Array=mech.parts[part.id].layers
				var hp: Variant=layers[i].hp if i<layers.size() else 0
				var maximum: Variant=layers[i].get("maxHp",part.layers[i].hp) if i<layers.size() else part.layers[i].hp
				if hp<=maximum*0.5: return Result.success(fallback)
	var place: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
	if not Result.is_ok(place): return place
	if s.get("pendingBattle") or active!=null and active.target.place==place.value:
		var cmd: Dictionary=_sortie(s,units.value)
		if active!=null and not s.get("pendingBattle"):
			var loc:=Clone.clone_value(s.ship.pos)
			if not loc.ok: return loc
			cmd.sortie.merge({"contract":active.id,"place":active.target.place,"loc":loc.value,"trigger":"contract"},true)
			if active.target.get("rift"): cmd.sortie["rift"]=active.target.rift
		return Result.success(cmd)
	if active!=null: return Result.success({"v":"sail","to":active.target.place})
	var offers: Array=[]
	for id: String in contracts:
		var c: Dictionary=s.contracts[id]
		if c.get("operation") or c.status!="offered": continue
		var path: Dictionary=load("res://game/ops/world/move.gd").shortest_path(s,ctx,s.ship.pos,c.target.place)
		if not Result.is_ok(path): return path
		if path.value!=null and s.clock.day+path.value.days+2<=c.deadlineDay and Supply.supply_market(s,ctx,c.target.place): offers.append({"c":c,"path":path.value})
	offers.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.path.days<b.path.days if a.path.days!=b.path.days else a.c.id<b.c.id)
	for offer: Dictionary in offers:
		var cmd: Dictionary={"v":"accept","contract":offer.c.id}
		if Units.command_legal(s,ctx,cmd): return Result.success(cmd)
	return Result.success({"v":"wait","days":1})

static func random(s: Dictionary,ctx: Dictionary) -> Dictionary:
	var contact:=Units.encounter_choice(s,ctx,"random")
	if not Result.is_ok(contact) or contact.value!=null: return contact
	if not s.get("pendingBattle",{}).get("actors",[]).is_empty() or s.get("pendingBattle",{}).get("trigger")=="ambush":
		var units:=Units.all_units(s,ctx)
		if not Result.is_ok(units): return units
		return Result.success(_sortie(s,units.value) if Units.battle_available(ctx) and not units.value.is_empty() else {"v":"drift"})
	var choice:=Units.choice(s,ctx)
	if not Result.is_ok(choice) or choice.value!=null: return choice
	var prices: Array=[]
	for market: Dictionary in ctx.world.all("market"):
		var item: Dictionary=Supply._item(s,ctx,market,"stock:fuel")
		if not Result.is_ok(item): return item
		if item.value==null: continue
		var price: Dictionary=load("res://game/ops/world/market.gd").market_price(s,ctx,market,item.value)
		if not Result.is_ok(price): return price
		if is_finite(float(price.value)): prices.append(price.value)
	var cash: float=prices.min()*s.ship.fuel.max if not prices.is_empty() else s.ledger.balances.cash
	var afford: bool=s.ledger.balances.cash>=cash
	var fuel:=Supply.fuel_supply(s,ctx,not afford)
	if not Result.is_ok(fuel) or fuel.value!=null: return fuel
	if s.get("pendingBattle",{}).get("contract"):
		var drop: Dictionary={"v":"drop","contract":s.pendingBattle.contract}
		if Units.command_legal(s,ctx,drop): return Result.success(drop)
	if s.ship.get("path"): return Result.success({"v":"wait","days":1})
	var candidates: Array=[{"v":"wait","days":1},{"v":"map"},{"v":"dock"},{"v":"drift"},{"v":"board"}]
	var ids: Array=s.contracts.keys(); ids.sort()
	for id: String in ids:
		if s.contracts[id].status=="offered": candidates.append({"v":"accept","contract":id})
		if s.contracts[id].status=="active": candidates.append({"v":"drop","contract":id})
	if s.ledger.balances.cash>cash and s.ledger.balances.debt>0: candidates.append({"v":"pay","account":"debt","amount":minf(s.ledger.balances.cash-cash,s.ledger.balances.debt)})
	var cfg: Dictionary=load("res://game/ops/world/places.gd").world_rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var journeys: Array=[]
	ids=s.places.keys(); ids.sort()
	for id: String in ids:
		var path: Dictionary=load("res://game/ops/world/move.gd").shortest_path(s,ctx,s.ship.pos,id)
		if not Result.is_ok(path): return path
		if path.value!=null and path.value.days>0 and load("res://game/ops/world/move.gd").available_fuel(s)>=2*(path.value.fuel+cfg.value.travel.fuelPerDay)+cfg.value.travel.retreatFuel: journeys.append({"id":id,"path":path.value})
	Collation.stable_sort(journeys, _collation_12)
	if afford and not journeys.is_empty():
		var voyages: Array=[]
		for journey: Dictionary in journeys:
			var sail: Dictionary={"v":"sail","to":journey.id}
			if Units.command_legal(s,ctx,sail): voyages.append(sail)
		if not voyages.is_empty():
			var draw:=Rng.next_int(s.rng.duplicate(),voyages.size())
			if not Result.is_ok(draw): return draw
			return Result.success(voyages[draw.value])
	var legal: Array=[]
	for cmd: Dictionary in candidates:
		if Units.command_legal(s,ctx,cmd): legal.append(cmd)
	var draw:=Rng.next_int(s.rng.duplicate(),legal.size())
	if not Result.is_ok(draw): return draw
	return Result.success(legal[draw.value])

static func merc(s: Dictionary,ctx: Dictionary) -> Dictionary:
	var contact:=Units.encounter_choice(s,ctx,"greedy")
	if not Result.is_ok(contact) or contact.value!=null: return contact
	var choice:=Units.choice(s,ctx)
	if not Result.is_ok(choice) or choice.value!=null: return choice
	if s.get("pendingBattle"):
		var units:=Units.all_units(s,ctx)
		if not Result.is_ok(units): return units
		if Units.battle_available(ctx) and not units.value.is_empty(): return Result.success(_sortie(s,units.value))
		if s.pendingBattle.trigger=="ambush" or not s.pendingBattle.get("actors",[]).is_empty(): return Result.success({"v":"drift"})
		if s.pendingBattle.trigger=="operation" and s.pendingBattle.get("contract"): return Result.success({"v":"drop","contract":s.pendingBattle.contract})
	var fuel:=Supply.fuel_supply(s,ctx)
	if not Result.is_ok(fuel) or fuel.value!=null: return fuel
	var active: Variant=null
	for c: Dictionary in s.contracts.values():
		if c.get("operation") and c.status=="active": active=c; break
	if active!=null:
		if s.ship.get("path"): return Result.success({"v":"wait","days":1})
		var op: Dictionary=load("res://game/ops/war/merc.gd").join_operation(s,active)
		var loc: Dictionary
		if op.phase in ["muster","march"]: loc=op.target.loc
		else:
			var force: Dictionary=load("res://game/ops/war/merc.gd").join_force(s,active,op)
			loc=force.pos
		var at: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,loc)
		if not Result.is_ok(at): return at
		if s.ship.pos.map!=loc.map or s.ship.pos.cell.x!=loc.cell.x or s.ship.pos.cell.y!=loc.cell.y:
			var sail: Dictionary={"v":"sail","to":at.value if at.value!=null else loc.cell}
			if Units.command_legal(s,ctx,sail): return Result.success(sail)
		var repair:=Units.repair_job(s,ctx)
		return repair if not Result.is_ok(repair) or repair.value!=null else Result.success({"v":"wait","days":1})
	var offers: Array=[]
	for c: Dictionary in s.contracts.values():
		if not c.get("operation") or c.status!="offered": continue
		var rejected: Dictionary=load("res://game/ops/war/merc.gd").join_rejection(s,ctx,c)
		if not Result.is_ok(rejected): return rejected
		if rejected.value: continue
		var path: Dictionary=load("res://game/ops/world/move.gd").shortest_path(s,ctx,s.ship.pos,c.target.place)
		if not Result.is_ok(path): return path
		if path.value!=null: offers.append({"c":c,"path":path.value})
	Collation.stable_sort(offers, _collation_13)
	return Result.success({"v":"accept","contract":offers[0].c.id}) if not offers.is_empty() else greedy(s,ctx)

static func policies() -> Dictionary:
	return {"idle":idle,"greedy":greedy,"random":random,"merc":merc}


static func _collation_12(a: Dictionary,b: Dictionary) -> bool:
	if a.path.days < b.path.days: return true
	if a.path.days > b.path.days: return false
	return Collation.default_compare(a.id, b.id) < 0


static func _collation_13(a: Dictionary,b: Dictionary) -> bool:
	if a.path.days < b.path.days: return true
	if a.path.days > b.path.days: return false
	return Collation.default_compare(a.c.id, b.c.id) < 0
