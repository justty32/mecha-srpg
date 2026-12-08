extends RefCounted
const Clone = preload("res://game/core/clone_state.gd")
const Start = preload("res://game/ops/content/start.gd")
const Market = preload("res://game/ops/world/market.gd")
const Resupply = preload("res://game/ops/world/resupply.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Instantiate = preload("res://game/ops/content/instantiate.gd")

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var state_copy := Clone.clone_value(base.s)
	if not state_copy.ok: t.ok(false, "economy initial clone"); return false
	var s: Dictionary = state_copy.value; var ctx := Start.create_ops_ctx(s, loaded.db, loaded.world)
	var market: Variant = loaded.world.get_def("market", "market/dhaka")
	s.factions["base:faction-ops/migrant-crew"]["rep"] = 50; s.places[market.place].flags.append("besieged")
	t.eq(Market.market_price(s, ctx, market, market.lists[0].items[0], 0.5).value, 300 * 0.5 * 0.9 * 1.5, "price condition rep siege")
	state_copy = Clone.clone_value(base.s)
	if not state_copy.ok: t.ok(false, "economy reset clone"); return false
	s = state_copy.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world)
	var count: int = s.ledger.entries.size()
	t.eq(Market.cmd_trade(s, ctx, {"v": "trade", "market": "market/dhaka", "buy": ["stock:fuel"]}), {"ok": true}, "buy fuel")
	t.eq(s.ledger.entries.size(), count + 2, "buy double ledger"); t.eq(s.ledger.balances["stock:fuel"], 41, "fuel stock increments")
	t.eq(Market.cmd_trade(s, ctx, {"v": "trade", "market": "market/dhaka", "sell": ["stock:fuel"]}), {"ok": true}, "sell fuel")
	t.eq(s.ledger.entries.size(), count + 4, "sell double ledger"); t.eq(s.ledger.balances.cash, 1200, "roundtrip cash")
	t.eq(Ledger.check_ledger(s), [], "trade ledger invariant")
	var snapshot := Clone.clone_value(s)
	if not snapshot.ok: t.ok(false, "economy before clone"); return false
	var before: Dictionary = snapshot.value
	t.eq(Market.cmd_trade(s, ctx, {"v": "trade", "market": "market/dhaka", "buy": ["stock:fuel", "missing"]}).ok, false, "batch trade rejected")
	t.eq(Compare.first_difference(s, before), "", "rejected trade full state unchanged")
	Fixture.day(s, ctx, 6); t.ok(Market.markets_daily7(s, ctx).ok, "neap markets refresh")
	snapshot = Clone.clone_value(s)
	if not snapshot.ok: t.ok(false, "economy refresh clone"); return false
	before = snapshot.value; t.ok(Market.markets_daily7(s, ctx).ok, "same day market call"); t.eq(Compare.first_difference(s, before), "", "refresh once per day")
	s.places[market.place].flags.append("blockaded")
	snapshot = Clone.clone_value(s)
	if not snapshot.ok: t.ok(false, "economy blockade clone"); return false
	before = snapshot.value
	t.eq(Market.cmd_trade(s, ctx, {"v": "trade", "market": market.id, "buy": ["stock:fuel"]}).error, "blockaded", "blockade trade denied")
	t.ok(Market.markets_daily7(s, ctx).ok, "blockade refresh call"); t.eq(Compare.first_difference(s.markets[market.id], before.markets[market.id]), "", "blockaded stock unchanged")
	state_copy = Clone.clone_value(base.s)
	if not state_copy.ok: t.ok(false, "economy reset clone"); return false
	s = state_copy.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world)
	var keys: Array = s.mechs.keys(); keys.sort()
	for i in 3: s.mechs[keys[i]].pools["ammo-30"]["cur"] = [2, 5, 8][i]
	var cash: float = s.ledger.balances.cash
	t.ok(Resupply.resupply_daily7(s, ctx).ok, "docked resupply")
	t.eq(Compare.first_difference(keys.slice(0, 3).map(func(id: String) -> Variant: return s.mechs[id].pools["ammo-30"].cur), [12, 12, 12]), "", "all ammo full")
	t.eq(cash - s.ledger.balances.cash, 42, "resupply total cost")
	t.eq(Compare.first_difference(s.log.filter(func(e: Dictionary) -> bool: return e.type == "Resupplied").map(func(e: Dictionary) -> Variant: return e.payload.rounds), [10, 7, 4]), "", "resupply order")
	t.eq(Ledger.check_ledger(s), [], "resupply ledger invariant")
	state_copy = Clone.clone_value(base.s)
	if not state_copy.ok: t.ok(false, "economy reset clone"); return false
	s = state_copy.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world)
	for id in keys: s.mechs[id].pools["ammo-30"]["cur"] = 0
	var e: Dictionary = ctx.emit.call("Fixture", {"cash": 5}); var ref := Events.event_ref(e.value)
	t.ok(Ledger.post(s, ctx, {"account": "cash", "delta": 5 - s.ledger.balances.cash, "reason": "fixture", "ref": ref}).ok, "set affordable cash")
	t.ok(Resupply.resupply_daily7(s, ctx).ok, "partial resupply")
	t.eq(Compare.first_difference(keys.slice(0, 3).map(func(id: String) -> Variant: return s.mechs[id].pools["ammo-30"].cur), [2, 0, 0]), "", "partial affordable rounds")
	t.eq(s.ledger.balances.cash, 1, "cash nonnegative")
	s.ship["path"] = {"to": {"place": "place/chittagong"}, "cells": [], "legs": [], "via": []}
	snapshot = Clone.clone_value(s)
	if not snapshot.ok: t.ok(false, "economy transit clone"); return false
	before = snapshot.value
	t.ok(Resupply.resupply_daily7(s, ctx).ok, "in transit resupply query"); t.eq(Compare.first_difference(s, before), "", "in transit resupply unchanged")
	for latest in [false, true]:
		state_copy = Clone.clone_value(base.s)
		if not state_copy.ok: t.ok(false, "economy resale clone"); return false
		s = state_copy.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world)
		var model: Dictionary = loaded.world.get_def("model", "model/union-fr7"); var newer: Dictionary = loaded.world.get_def("model", "model/union-fr8"); var id := "resale-test"
		if latest: s.models[newer.id] = {"def": newer.id, "releasedDay": 1, "by": model.maker}
		var armory: Dictionary = loaded.world.get_def("market", "market/war-armory")
		var pos: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, armory.place)
		t.ok(pos.ok, "resale market loc")
		if not pos.ok: return false
		s.ship["pos"] = pos.value
		var mech := Instantiate.instantiate_mech(ctx.db, id, model.frame)
		t.ok(mech.ok, "resale frame instantiates")
		if not mech.ok: return false
		s.mechs[id] = mech.value; s.inventory.mechs.append(id); s.hangar.bays.append(id)
		var maker: String = load("res://game/ops/war/relations.gd").faction_id(s, ctx, model.maker); var rep: float = s.factions[maker].rep
		snapshot = Clone.clone_value(s)
		if not snapshot.ok: t.ok(false, "economy resale before clone"); return false
		before = snapshot.value
		t.eq(Market.cmd_trade(s, ctx, {"v": "trade", "market": armory.id, "sell": [id], "buy": ["missing"]}).ok, false, "restricted resale batch rejected")
		t.eq(Compare.first_difference(s, before), "", "restricted rejected transaction full state rollback")
		t.eq(Market.cmd_trade(s, ctx, {"v": "trade", "market": armory.id, "sell": [id]}).ok, true, "restricted resale completes")
		t.eq(s.factions[maker].rep, rep - 15, "restricted resale maker reputation minus15")
		t.eq(s.mechs.has(id), false, "resale removes physical mech")
		var leaks: Array = s.log.filter(func(e: Dictionary) -> bool: return e.type == "TechLeaked")
		t.eq(leaks.size(), 1, "one successful resale one leak")
		if leaks.size() == 1: t.eq(leaks[0].payload.model, newer.id if latest else model.id, "latest released model leaks")
		t.eq(Ledger.check_ledger(s), [], "resale ledger invariant")
	state_copy = Clone.clone_value(base.s)
	if not state_copy.ok: t.ok(false, "economy reset clone"); return false
	s = state_copy.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world); market = loaded.world.get_def("market", "market/dhaka")
	t.ok(Market.markets_daily7(s, ctx).ok, "market stock initializes")
	s.markets[market.id].stock["stock:fuel"] = 0; s.places[market.place].flags.append_array(["war-supplied", "besieged"])
	t.ok(Market.markets_daily7(s, ctx).ok, "escort restocks")
	t.eq(s.markets[market.id].stock["stock:fuel"], 120, "escort full stock"); t.eq(s.places[market.place].flags.has("besieged"), false, "escort removes price modifier")
	s.places[market.place].flags.append("scarcity"); t.ok(Market.markets_daily7(s, ctx).ok, "scarcity begins")
	t.eq(s.markets[market.id].stock["stock:fuel"], 108, "scarcity reduces stock")
	Fixture.day(s, ctx, 28); t.ok(Market.markets_daily7(s, ctx).ok, "scarcity month expiry"); t.eq(s.places[market.place].flags.has("scarcity"), false, "scarcity expires")
	state_copy = Clone.clone_value(base.s)
	if not state_copy.ok: t.ok(false, "economy reset clone"); return false
	s = state_copy.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world)
	var model: Dictionary = loaded.world.get_def("model", "model/union-at12"); var armory: Dictionary = loaded.world.get_def("market", "market/war-armory")
	t.ok(Market.markets_daily7(s, ctx).ok, "restricted visibility initializes")
	t.eq(s.markets[armory.id].stock.has(model.frame), false, "unreleased restricted model absent")
	t.ok(load("res://game/ops/war/rnd.gd").leak_model(s, ctx, model.id).ok, "leak releases model")
	s.markets.erase(armory.id); t.ok(Market.markets_daily7(s, ctx).ok, "released model refresh")
	t.eq(s.markets[armory.id].stock[model.frame], 2, "released model stock")
	t.ok(Market.market_listings(s, ctx, armory).value.any(func(l: Dictionary) -> bool: return l.item.get("model") == model.id), "released model listed")
	t.eq(model.exportPolicy, "restricted", "immutable content export policy"); t.eq(model.generic, false, "immutable content generic")
	state_copy = Clone.clone_value(base.s)
	if not state_copy.ok: t.ok(false, "embargo reset clone"); return false
	s = state_copy.value; ctx = Start.create_ops_ctx(s, loaded.db, loaded.world)
	market = loaded.world.get_def("market", "market/singapore")
	var singapore: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, market.place)
	if not singapore.ok: t.ok(false, "embargo Singapore location"); return false
	s.ship["pos"] = singapore.value; s["debtState"] = {"arrears": 3, "due": 100, "paid": 0, "seized": []}
	t.eq(Market.cmd_trade(s, ctx, {"v": "trade", "market": market.id, "buy": ["stock:fuel"]}), {"ok": false, "error": "selene-embargo"}, "selene arrears3 purchase embargo")
	t.eq(load("res://game/ops/crew/debt.gd").cmd_pay_debt(s, ctx, {"v": "pay", "account": "debt", "amount": s.debtState.due}), {"ok": true}, "embargo real debt payment")
	t.eq(s.debtState.arrears, 2, "embargo payment lowers arrears")
	t.ok(Market.cmd_trade(s, ctx, {"v": "trade", "market": market.id, "buy": ["stock:fuel"]}).get("error") != "selene-embargo", "arrears2 purchase embargo lifted")
	return true
