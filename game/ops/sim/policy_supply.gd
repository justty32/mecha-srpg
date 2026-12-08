extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Units=preload("res://game/ops/sim/policy_units.gd")
const Result=preload("res://game/core/result.gd")

static func supply_market(s: Dictionary,_ctx: Dictionary,place: String) -> bool:
	return not s.places.get(place,{}).get("flags",[]).any(func(f: String) -> bool: return f in ["recovering","blight-lost","blockaded"])

static func route_exposure(s: Dictionary,ctx: Dictionary,path: Dictionary) -> Dictionary:
	var total:=0
	for leg: Dictionary in path.legs:
		for cell: Dictionary in leg.cells:
			var blight: Dictionary=load("res://game/ops/world/blight.gd").blight_at(s,ctx,{"map":leg.map,"cell":cell,"region":""})
			if not Result.is_ok(blight): return blight
			if blight.value!=null: total+=1
	return Result.success(total)

static func _item(s: Dictionary,ctx: Dictionary,market: Dictionary,account: String) -> Dictionary:
	var listings: Dictionary=load("res://game/ops/world/market.gd").market_listings(s,ctx,market)
	if not Result.is_ok(listings): return listings
	for row: Dictionary in listings.value:
		if row.item.def==account: return Result.success(row.item)
	return Result.success(null)

static func _path(s: Dictionary,ctx: Dictionary,from: Variant,to: Variant) -> Dictionary:
	return load("res://game/ops/world/move.gd").shortest_path(s,ctx,from,to)

static func _docked(s: Dictionary,ctx: Dictionary,place: String) -> Dictionary:
	return load("res://game/ops/world/move.gd").is_docked(s,ctx,place)

static func fuel_supply(s: Dictionary,ctx: Dictionary,safety: bool=false,required: float=0) -> Dictionary:
	if s.ship.hull.cur<=0 or s.get("pendingBattle") or s.ship.get("path",{}).get("lane"): return Result.success(null)
	var cfg: Dictionary=load("res://game/ops/world/places.gd").world_rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var travel: Dictionary=cfg.value.travel
	var fuel: float=load("res://game/ops/world/move.gd").available_fuel(s)
	var reserve: float=travel.retreatFuel*2+travel.fuelPerDay
	var candidates: Array=[]
	for market: Dictionary in ctx.world.all("market"):
		if not supply_market(s,ctx,market.place): continue
		var place: Variant=load("res://game/ops/world/places.gd").place_def(s,ctx,market.place)
		if safety and (place==null or not place.kind in ["city","port","lunar-base"]): continue
		var found:=_item(s,ctx,market,"stock:fuel")
		if not Result.is_ok(found): return found
		var item: Variant=found.value
		if item==null or s.get("markets",{}).get(market.id,{}).get("stock",{}).get("stock:fuel",item.stockMax)<=0: continue
		var path:=_path(s,ctx,s.ship.pos,market.place)
		if not Result.is_ok(path): return path
		if path.value==null: continue
		var at: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
		if not Result.is_ok(at): return at
		if path.value.fuel>fuel and at.value!=market.place: continue
		var exposure:=route_exposure(s,ctx,path.value)
		if not Result.is_ok(exposure): return exposure
		candidates.append({"market":market,"item":item,"path":path.value,"exposure":exposure.value})
	Collation.stable_sort(candidates, _collation_9)
	if candidates.is_empty(): return Result.success(null)
	var nearest: Dictionary=candidates[0]
	var active: Variant=null
	for contract: Dictionary in s.contracts.values():
		if contract.status in ["active","stage"]: active=contract; break
	var mission: Variant=null
	var homeward: Variant=null
	if active!=null:
		var path:=_path(s,ctx,s.ship.pos,active.target.place)
		if not Result.is_ok(path): return path
		mission=path.value
		path=_path(s,ctx,active.target.place,nearest.market.place)
		if not Result.is_ok(path): return path
		homeward=path.value
	var mission_reserve: float=2*(mission.fuel+homeward.fuel)+travel.retreatFuel*2*(mission.days+homeward.days)+reserve if mission!=null and homeward!=null else reserve
	var return_reserve: float=nearest.path.fuel*2+travel.retreatFuel*2*nearest.path.days+reserve
	var docked:=_docked(s,ctx,nearest.market.place)
	if not Result.is_ok(docked): return docked
	if (not safety or docked.value) and fuel>return_reserve and fuel>=maxf(mission_reserve,required): return Result.success(null)
	if not docked.value:
		var at: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
		if not Result.is_ok(at): return at
		if at.value==nearest.market.place: return Result.success({"v":"dock"})
		if s.ship.get("path",{}).get("to",{}).get("place")==nearest.market.place: return Result.success({"v":"wait","days":1})
		var sail: Dictionary={"v":"sail","to":nearest.market.place}
		return Result.success(sail if Units.command_legal(s,ctx,sail) else null)
	var priced: Dictionary=load("res://game/ops/world/market.gd").market_price(s,ctx,nearest.market,nearest.item)
	if not Result.is_ok(priced): return priced
	var price: float=priced.value
	var count: int=int(floorf(minf(minf(s.ship.fuel.max-fuel,nearest.item.stockMax),s.ledger.balances.cash/price if price>0 else s.ship.fuel.max)))
	while count>0:
		var buy: Array=[]; buy.resize(count); buy.fill("stock:fuel")
		var trade: Dictionary={"v":"trade","market":nearest.market.id,"buy":buy}
		if Units.command_legal(s,ctx,trade): return Result.success(trade)
		count=int(floorf(count/2.0))
	return Result.success(null)

static func repair_materials(s: Dictionary,ctx: Dictionary) -> Dictionary:
	if s.get("pendingBattle") or s.ship.get("path",{}).get("lane"): return Result.success(null)
	var required: Dictionary={}
	for job: Dictionary in s.jobs:
		if not s.mechs.has(job.target) or job.paid or not job.kind in ["repair","rebuild"]: continue
		for account: String in job.materials:
			if account.begins_with("stock:"): required[account]=required.get(account,0)+job.materials[account]
	var accounts: Array=required.keys(); Collation.stable_sort(accounts, _collation_10)
	for account: String in accounts:
		var missing: int=int(ceilf(required[account]-s.ledger.balances.get(account,0)))
		if missing<=0: continue
		var local: Variant=null
		for market: Dictionary in ctx.world.all("market"):
			var docked:=_docked(s,ctx,market.place)
			if not Result.is_ok(docked): return docked
			if not docked.value or not supply_market(s,ctx,market.place): continue
			var item:=_item(s,ctx,market,account)
			if not Result.is_ok(item): return item
			if item.value!=null and item.value.stockMax>0: local=market; break
		var calendar: Dictionary=ctx.world.require_def("calendar",s.calendar)
		if not Result.is_ok(calendar): return calendar
		var restock: float=INF
		if local!=null and s.get("markets",{}).get(local.id,{}).get("stock",{}).get(account,1)<=0:
			for dom: Variant in calendar.value.neap: restock=minf(restock,fmod(dom-s.clock.dom+calendar.value.daysPerMonth-1,calendar.value.daysPerMonth)+1)
		var candidates: Array=[]
		for market: Dictionary in ctx.world.all("market"):
			if not supply_market(s,ctx,market.place): continue
			var item:=_item(s,ctx,market,account)
			if not Result.is_ok(item): return item
			if item.value==null: continue
			var stock: Variant=s.get("markets",{}).get(market.id,{}).get("stock",{}).get(account,item.value.stockMax)
			var price: Dictionary=load("res://game/ops/world/market.gd").market_price(s,ctx,market,item.value)
			if not Result.is_ok(price): return price
			var count: int=int(floorf(minf(minf(missing,stock),s.ledger.balances.cash/price.value if price.value>0 else missing)))
			if count<=0: continue
			var path:=_path(s,ctx,s.ship.pos,market.place)
			if not Result.is_ok(path): return path
			if path.value==null: continue
			var exposure:=route_exposure(s,ctx,path.value)
			if not Result.is_ok(exposure): return exposure
			candidates.append({"market":market,"count":count,"path":path.value,"exposure":exposure.value})
		Collation.stable_sort(candidates, _collation_11)
		for candidate: Dictionary in candidates:
			var market: Dictionary=candidate.market
			var path: Dictionary=candidate.path
			if restock<=path.days: return Result.success({"v":"wait","days":1})
			var cfg: Dictionary=load("res://game/ops/world/places.gd").world_rules(ctx)
			if not Result.is_ok(cfg): return cfg
			var routes: Array=[]
			for home: Dictionary in ctx.world.all("market"):
				var item:=_item(s,ctx,home,"stock:fuel")
				if not Result.is_ok(item): return item
				if item.value==null or not supply_market(s,ctx,home.place): continue
				var route:=_path(s,ctx,market.place,home.place)
				if not Result.is_ok(route): return route
				if route.value!=null: routes.append(route.value)
			routes.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.fuel<b.fuel)
			if routes.is_empty(): continue
			var home: Dictionary=routes[0]
			var travel: Dictionary=cfg.value.travel
			var reserve: float=2*(path.fuel+home.fuel)+2*travel.retreatFuel*(path.days+home.days+1)+travel.fuelPerDay
			if reserve>s.ship.fuel.max: continue
			if load("res://game/ops/world/move.gd").available_fuel(s)<reserve:
				var supplied:=fuel_supply(s,ctx,false,reserve)
				if not Result.is_ok(supplied): return supplied
				if supplied.value!=null: return supplied
				continue
			var docked:=_docked(s,ctx,market.place)
			if not Result.is_ok(docked): return docked
			var at: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
			if not Result.is_ok(at): return at
			var buy: Array=[]; buy.resize(candidate.count); buy.fill(account)
			var cmd: Dictionary={"v":"trade","market":market.id,"buy":buy} if docked.value else {"v":"dock"} if at.value==market.place else {"v":"wait","days":1} if s.ship.get("path",{}).get("to",{}).get("place")==market.place else {"v":"sail","to":market.place}
			if Units.command_legal(s,ctx,cmd): return Result.success(cmd)
	return Result.success(null)


static func _collation_9(a: Dictionary,b: Dictionary) -> bool:
	if a.path.fuel < b.path.fuel: return true
	if a.path.fuel > b.path.fuel: return false
	if a.exposure < b.exposure: return true
	if a.exposure > b.exposure: return false
	return Collation.default_compare(a.market.id, b.market.id) < 0


static func _collation_11(a: Dictionary,b: Dictionary) -> bool:
	if a.path.days < b.path.days: return true
	if a.path.days > b.path.days: return false
	if a.exposure < b.exposure: return true
	if a.exposure > b.exposure: return false
	return Collation.default_compare(a.market.id, b.market.id) < 0


static func _collation_10(a: String, b: String) -> bool:
	return Collation.default_compare(a, b) < 0
