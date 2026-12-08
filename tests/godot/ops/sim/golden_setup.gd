extends RefCounted
const Result=preload("res://game/core/result.gd")

static func setup_state(db: Variant,world: Variant,input: Dictionary) -> Dictionary:
	var created: Dictionary=load("res://game/ops/content/start.gd").new_campaign(db,world,"start/"+input.start,input.seed)
	if not Result.is_ok(created): return created
	var state: Dictionary=created.value
	var setup: Dictionary=input.get("setup",{})
	for id: String in setup.get("rifts",{}): state.rifts[id].merge(setup.rifts[id],true)
	for id: String in setup.get("factions",{}): state.factions[id]["rep"]=setup.factions[id].rep
	if setup.get("ship"): state.ship["pos"]=setup.ship.pos.duplicate(true)
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,db,world)
	if setup.get("betrayal",false):
		var actor: Dictionary=world.require_def("faction-ops","faction-ops/residual-league")
		if not Result.is_ok(actor): return actor
		var target: Dictionary=world.require_def("faction-ops","faction-ops/tide-faith")
		if not Result.is_ok(target): return target
		var model: Dictionary=world.require_def("model","model/bulwark-i")
		if not Result.is_ok(model): return model
		var force: Dictionary={"units":[{"model":model.value.id,"count":12,"readiness":1}],"supply":100,"morale":0,"pos":state.ship.pos.duplicate(true),"speed":1}
		for row: Array in [["fixture-betrayal-original",actor.value.id,target.value.id],["fixture-betrayal-replacement",target.value.id,actor.value.id]]:
			state.factions[row[2]]["forces"]=force.duplicate(true)
			var op_def: Dictionary=world.require_def("operation","operation/seize")
			if not Result.is_ok(op_def): return op_def
			var op: Dictionary={"id":row[0],"def":op_def.value.id,"actor":row[1],"coActors":[],"target":{"loc":state.ship.pos.duplicate(true),"faction":row[2]},"phase":"muster","startDay":state.clock.day,"phaseEnd":state.clock.day+3,"force":force.duplicate(true),"initialStr":12,"enemyStr":12,"power":{model.value.id:1},"progress":0,"engagesLeft":7,"mercSlots":[],"exposed":true,"log":[]}
			state.operations[row[0]]=op
			var offered: Dictionary=load("res://game/ops/war/merc.gd").on_muster(state,ctx,op)
			if not Result.is_ok(offered): return offered
	if setup.get("loan"):
		var loan: Dictionary=setup.loan
		var model: Dictionary=world.require_def("model",loan.model)
		if not Result.is_ok(model): return model
		var issuer: Dictionary=world.require_def("faction-ops",loan.issuer)
		if not Result.is_ok(issuer): return issuer
		if model.value.exportPolicy!="restricted" or issuer.value.faction!=model.value.maker: return Result.failure("invalid restricted loan fixture")
		var built: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_mech(db,loan.id,model.value.frame)
		if not Result.is_ok(built): return built
		var mech: Dictionary=built.value; mech["owner"]="faction"; mech["loaned"]=loan.contract
		var bay: int=state.hangar.bays.find(null)
		if bay<0: return Result.failure("借機需要空機庫格")
		state.mechs[loan.id]=mech; state.hangar.bays[bay]=loan.id; state.inventory.mechs.append(loan.id)
		var template: Dictionary=world.require_def("contract","contract/op-join-arsenal")
		if not Result.is_ok(template): return template
		var hp: float=0
		for part: Dictionary in mech.parts.values():
			for layer: Dictionary in part.layers: hp+=layer.hp
		var at: Dictionary=load("res://game/ops/war/loc.gd").place_at(state,ctx,state.ship.pos)
		if not Result.is_ok(at): return at
		var terms: Dictionary=template.value.join.duplicate(true); terms["loan"]={"models":[loan.model],"max":1}
		var record: Dictionary={"id":loan.contract,"template":template.value.id,"issuer":loan.issuer,"loans":[loan.id],"target":{"place":at.value},"status":"active","terms":{"total":0,"advance":0,"perHead":0},"paidAdvance":true,"heads":{},"offeredDay":state.clock.day,"deadlineDay":state.clock.day+45,"stageIdx":0,"annoyance":0,"merc":{"terms":terms,"initialEnemy":0,"playerHeads":0,"enemyPower":0,"battles":0,"attachedLoss":0,"loans":{loan.id:{"model":loan.model,"hp":hp}}}}
		state.contracts[loan.contract]=record
		var emitted: Dictionary=ctx.emit.call("MechLoaned",{"contract":loan.contract,"mech":loan.id,"model":loan.model})
		if not Result.is_ok(emitted): return emitted
		var market: Dictionary=world.require_def("market","market/war-armory")
		if not Result.is_ok(market): return market
		var listings: Dictionary=load("res://game/ops/world/market.gd").market_listings(state,ctx,market.value)
		if not Result.is_ok(listings): return listings
		if listings.value.any(func(l: Dictionary) -> bool: return l.item.get("model")==loan.model): return Result.failure("restricted loan unexpectedly available")
	return Result.success(state)

static func isolated_world(db: Variant,world: Variant,seed: Variant) -> Dictionary:
	var tables: Dictionary={}
	for kind: String in load("res://game/ops/content/load.gd").WORLD_KINDS:
		var entries: Dictionary={}
		for def: Dictionary in world.all(kind): entries[def.id]=def
		tables[kind]=entries
	var start: Dictionary=world.require_def("start","start/default")
	if not Result.is_ok(start): return start
	var def: Dictionary=start.value.duplicate(true); def["rifts"]=[]; tables.start[def.id]=def
	var isolated: Dictionary=load("res://game/ops/content/worlddb.gd").create_world_db(world.packs,tables)
	if not isolated.ok: return isolated
	return load("res://game/ops/content/start.gd").new_campaign(db,isolated.value,"start/default",seed)
