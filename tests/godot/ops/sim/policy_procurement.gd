extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Policies=preload("res://game/ops/sim/policies.gd")
const Commands=preload("res://game/ops/time/commands.gd")

static func _context(s: Dictionary,loaded: Dictionary) -> Dictionary:
	return load("res://game/ops/content/start.gd").create_ops_ctx(s,loaded.db,loaded.world)

static func run(t: Variant,loaded: Dictionary) -> bool:
	var created:=Fixture.create(loaded)
	t.ok(created.ok,"procurement source fixture")
	if not created.ok: return true
	var f: Dictionary=created.value
	f.s["contracts"]={}; f.s.erase("pendingBattle")
	var port: Dictionary=load("res://game/ops/war/loc.gd").place_loc(f.s,f.ctx,"place/chittagong")
	if not port.ok: t.ok(false,"procurement real port"); return true
	f.s.ship["pos"]=port.value; f.s.ship["drifting"]=false
	f.s.mechs[f.mech].parts.legs.layers[0]["hp"]-=10
	var output:=Commands.apply_command(f.s,loaded.db,loaded.world,{"v":"queue","job":{"kind":"repair","target":f.mech,"part":"legs","layer":0}})
	t.ok(output.result.ok,"procurement real repair queued")
	if not output.result.ok: return true
	var queued: Dictionary=output.state; queued.ledger.balances["stock:scrap"]=0
	var copied_before: Dictionary=Clone.clone_value(queued)
	t.ok(copied_before.ok,"full graph fixture clone before")
	if not copied_before.ok: return true
	var before: Dictionary=copied_before.value
	var command: Dictionary=Policies.greedy(queued,_context(queued,loaded))
	Compare.compare(t,queued,before,"procurement policy does not alter cash or RNG")
	t.ok(command.ok and command.value.v=="trade" and command.value.get("buy",[]).all(func(id: String) -> bool: return id=="stock:scrap"),"missing repair material buys scrap")
	if not command.ok: return true
	output=Commands.apply_command(queued,loaded.db,loaded.world,command.value)
	t.ok(output.result.ok,"scrap purchase accepted")
	t.ok(output.state.ledger.balances.cash<queued.ledger.balances.cash and output.state.ledger.balances["stock:scrap"]>0,"scrap procurement spends cash and adds stock")
	var copied_empty: Dictionary=Clone.clone_value(queued)
	t.ok(copied_empty.ok,"full graph fixture clone empty")
	if not copied_empty.ok: return true
	var empty: Dictionary=copied_empty.value
	empty["markets"]={"base:market/chittagong":{"refreshedDay":empty.clock.day,"stock":{"stock:fuel":120,"stock:scrap":0}}}
	var procurement: Dictionary=Policies.greedy(empty,_context(empty,loaded))
	t.ok(procurement.ok and procurement.value.v=="sail","long stockout sails to another market")
	if procurement.ok: t.ok(Commands.apply_command(empty,loaded.db,loaded.world,procurement.value).result.ok,"stockout voyage accepted")
	var copied_restocking: Dictionary=Clone.clone_value(empty)
	t.ok(copied_restocking.ok,"full graph fixture clone restocking")
	if not copied_restocking.ok: return true
	var restocking: Dictionary=copied_restocking.value
	var calendar: Dictionary=loaded.world.require_def("calendar",empty.calendar)
	if not calendar.ok: t.ok(false,"procurement calendar"); return true
	restocking.clock["dom"]=calendar.value.neap[0]-1
	t.eq(Policies.greedy(restocking,_context(restocking,loaded)),{"ok":true,"value":{"v":"wait","days":1}},"next day restock beats voyage")
	var copied_far: Dictionary=Clone.clone_value(queued)
	t.ok(copied_far.ok,"full graph fixture clone far")
	if not copied_far.ok: return true
	var far: Dictionary=copied_far.value
	port=load("res://game/ops/war/loc.gd").place_loc(far,f.ctx,"place/dhaka")
	if not port.ok: return false
	far.ship["pos"]=port.value; far.ship.fuel["cur"]=12; far.ledger.balances["stock:fuel"]=12
	far["markets"]={}
	for market: Dictionary in loaded.world.all("market"):
		var stock: Dictionary={}
		for list: Dictionary in market.lists:
			for item: Dictionary in list.items: stock[item.def]=0 if item.def=="stock:scrap" and not market.id.ends_with("/old-array") else item.stockMax
		far.markets[market.id]={"refreshedDay":far.clock.day,"stock":stock}
	var supply: Dictionary=Policies.greedy(far,_context(far,loaded))
	t.ok(supply.ok and supply.value.v=="trade" and supply.value.get("buy",[]).all(func(id: String) -> bool: return id=="stock:fuel"),"distant scrap procurement first buys roundtrip fuel")
	return true
