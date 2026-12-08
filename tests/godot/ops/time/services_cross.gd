extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Undefined=preload("res://game/core/undefined.gd")
const Commands=preload("res://game/ops/time/commands.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")

static func _new(loaded: Dictionary,seed: int=7) -> Dictionary:
	return load("res://game/ops/content/start.gd").new_campaign(loaded.db,loaded.world,"start/default",seed)

static func _tables(world: Variant) -> Dictionary:
	var out: Dictionary={}
	for kind: String in load("res://game/ops/content/load.gd").WORLD_KINDS:
		var entries: Dictionary={}
		for definition: Dictionary in world.all(kind): entries[definition.id]=definition
		out[kind]=entries
	return out

static func _ctx(s: Dictionary,loaded: Dictionary) -> Dictionary:
	return load("res://game/ops/content/start.gd").create_ops_ctx(s,loaded.db,loaded.world)

static func _day(s: Dictionary,loaded: Dictionary,n: int) -> Dictionary:
	var calendar: Dictionary=loaded.world.require_def("calendar",s.calendar)
	if not Result.is_ok(calendar): return calendar
	var clock: Dictionary=load("res://game/ops/state/clock.gd").clock(n,calendar.value)
	if Result.is_ok(clock): s["clock"]=clock.value
	return clock

static func run(t: Variant,loaded: Dictionary) -> bool:
	for method: String in ["_sea_boundary","_borrow","_wear","_salvage","_board","_embargo","_nullish_chain","_nullish_sortie"]:
		if load("res://tests/godot/ops/time/services_cross.gd").call(method,t,loaded)!=true: return false
	return true

static func _sea_boundary(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded)
	if not created.ok: t.ok(false,"sea boundary initial state"); return true
	var s: Dictionary=created.value
	var ctx:=_ctx(s,loaded)
	var located: Dictionary=load("res://game/ops/war/loc.gd").loc_at(ctx,s.ship.pos.map,{"x":0,"y":0})
	t.ok(located.ok,"sea boundary valid world coordinate")
	if not located.ok: return true
	s.ship["pos"]=located.value
	var place: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
	t.eq(place,{"ok":true,"value":null},"sea boundary has no place")
	var grid: Dictionary=load("res://game/ops/world/grid.gd").grid_of(ctx.world,s.ship.pos.map)
	if not grid.ok: t.ok(false,"sea boundary real grid"); return true
	var terrain: Dictionary=load("res://game/ops/world/grid.gd").terrain_at(grid.value,s.ship.pos.cell)
	t.ok(terrain.ok and terrain.value.airCost!=null,"sea boundary air ship can occupy coordinate")
	var units: Dictionary=load("res://game/ops/sim/policy_units.gd").all_units(s,ctx)
	if not units.ok or units.value.is_empty(): t.ok(false,"sea boundary legal formation"); return true
	var actors: Array=["boundary-actor"]
	var observation: Dictionary={}
	var output:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"sortie","sortie":{"units":units.value,"actors":actors}},{"battle":func(actual_state: Dictionary,actual_ctx: Dictionary,sortie: Dictionary) -> Dictionary:
		observation["own"]=sortie.has("place")
		observation["undefined"]=Undefined.is_undefined(sortie.get("place"))
		observation["actorsSame"]=is_same(sortie.actors,actors)
		observation["validated"]=load("res://game/ops/sortie/validate.gd").validate_sortie(actual_state,actual_ctx,sortie).ok
		return {"ok":false,"error":"boundary-observed"}})
	t.eq(observation,{"own":true,"undefined":true,"actorsSame":true,"validated":true},"sea runner observes own undefined place and direct actor reference")
	t.eq(output.result,{"ok":false,"error":"boundary-observed"},"sea runner custom denial")
	Compare.compare(t,output.state,s,"sea runner denial complete rollback")
	return true

static func _borrow(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded,1)
	if not created.ok: t.ok(false,"borrow initial state"); return true
	var s: Dictionary=created.value
	var ctx:=_ctx(s,loaded)
	var emitted: Dictionary=ctx.emit.call("Fixture",{"amount":30000})
	t.ok(emitted.ok,"borrow fixture ledger event")
	if not emitted.ok: return true
	var posted: Dictionary=load("res://game/ops/state/ledger.gd").post(s,ctx,{"account":"cash","delta":30000-s.ledger.balances.cash,"reason":"fixture","ref":load("res://game/ops/state/events.gd").event_ref(emitted.value)})
	t.ok(posted.ok,"borrow fixture cash")
	t.eq(load("res://game/ops/crew/debt.gd").cmd_pay_debt(s,ctx,{"v":"pay","account":"debt","amount":s.ledger.balances.debt}),{"ok":true},"debt cleared opens credit")
	t.eq(load("res://game/ops/crew/debt.gd").cmd_borrow(s,ctx,{"v":"borrow","amount":6000}),{"ok":true},"credit used to limit")
	var copied_before: Dictionary=Clone.clone_value(s)
	t.ok(copied_before.ok,"full graph fixture clone before")
	if not copied_before.ok: return true
	var before: Dictionary=copied_before.value
	var rejected:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"borrow","amount":1})
	t.eq(rejected.result,{"ok":false,"error":"credit-limit"},"apply_command borrow wrapper credit limit")
	Compare.compare(t,rejected.state,before,"borrow rejected full state RNG rollback")
	return true

static func _wear(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded)
	if not created.ok: t.ok(false,"wear initial state"); return true
	var s: Dictionary=created.value
	var ctx:=_ctx(s,loaded)
	for row: Array in [["beast-test","frame/bio-mite"],["beast-a","frame/bio-nestmother"]]:
		var built: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_mech(loaded.db,row[0],row[1])
		if not built.ok: t.ok(false,"wear real beast build"); return true
		var admitted: Dictionary=load("res://game/ops/crew/restraint.gd").admit_beast(s,ctx,built.value)
		t.ok(admitted.ok and admitted.value,"wear beast admitted")
		if not admitted.ok or not admitted.value: return true
	for day in range(1,5):
		t.ok(_day(s,loaded,day).ok,"wear fixture day")
		if day==2: s.mechs["beast-test"].parts.body.layers[0]["hp"]-=1
		if day==3: s.restraint.beasts["beast-test"]["wear"]=49
		if day==4: s.restraint.beasts["beast-test"]["wear"]=99
		var daily: Dictionary=load("res://game/ops/crew/restraint.gd").restraint_daily5(s,ctx)
		t.ok(daily.ok,"real daily wear "+str(day))
	t.eq(s.pendingChoices[0].choices.size() if not s.pendingChoices.is_empty() else 0,3,"broke loose three choices")
	var chosen:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"choose","choice":1})
	t.ok(chosen.result.ok,"choose suppression command")
	t.eq(chosen.state.restraint.beasts["beast-test"].wear,60,"choose suppresses wear to 60")
	t.eq(chosen.state.flags.get("restraintHoursOwed"),8,"choose suppression owes eight hours")
	return true

static func _salvage(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded)
	if not created.ok: t.ok(false,"salvage initial state"); return true
	var s: Dictionary=created.value
	var ctx:=_ctx(s,loaded)
	var dead: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_mech(loaded.db,"enemy-0","frame/bio-mite")
	t.ok(dead.ok,"real corpse fixture")
	if not dead.ok: return true
	dead.value["owner"]="enemy"
	var at: Dictionary=load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
	if not at.ok: t.ok(false,"salvage real place"); return true
	var sortie: Dictionary={"id":"dead-test","day":0,"place":at.value,"loc":s.ship.pos.duplicate(true),"trigger":"ambush","units":[],"supplies":{"airstrikeTickets":0,"restraintRounds":0,"shipOverhead":false},"injected":[]}
	var battle: Dictionary={"winner":"player","reason":"eliminate","rounds":3,"units":[{"id":"enemy-0","state":dead.value,"status":"dead"}],"persons":[],"loot":[{"fromUnit":"enemy-0","components":[],"materials":{"flesh":1}}],"log":{"events":1,"hash":"manual-battle"}}
	var applied: Dictionary=load("res://game/ops/sortie/apply.gd").apply_battle_result(s,ctx,sortie,battle)
	t.ok(applied.ok,"battle corpse generates choices")
	if not applied.ok or s.pendingChoices.is_empty(): return true
	t.eq(s.pendingChoices[0].choices[0].text,"拆","carcass first choice is dismantle")
	for command: Dictionary in [{"v":"help"},{"v":"sail","to":"missing"}]:
		var cloned:=Commands.apply_command(s,loaded.db,loaded.world,command)
		t.eq(cloned.result.ok,command.v=="help","alias clone success versus rejection "+command.v)
		var first: Dictionary=cloned.state.pendingChoices[0].choices[0].effects[0].salvage
		var second: Dictionary=cloned.state.pendingChoices[0].choices[1].effects[0].salvage
		t.ok(is_same(first.loot,second.loot) and is_same(first.carcass,second.carcass),"valid state clone preserves shared salvage aliases "+command.v)
		first.loot.materials["alias-probe"]=3
		t.eq(second.loot.materials.get("alias-probe"),3,"mutating one salvage alias updates its peer "+command.v)
		t.ok(not s.pendingChoices[0].choices[0].effects[0].salvage.loot.materials.has("alias-probe"),"salvage alias clone detached from source "+command.v)
	var chosen:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"choose","choice":2})
	t.ok(chosen.result.ok,"whole carcass salvage choose")
	t.eq(chosen.state.restraint.carcasses.size(),1,"whole salvage yields one carcass")
	return true

static func _board(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded,1)
	if not created.ok: t.ok(false,"board initial state"); return true
	var s: Dictionary=created.value
	var ctx:=_ctx(s,loaded); s["rifts"]={}
	s.pendingContracts.append({"template":"contract/escort-sealed-convoy","near":"territory"})
	var offered: Dictionary=load("res://game/ops/contracts/index.gd").contracts_daily2(s,ctx)
	t.ok(offered.ok,"board source offer")
	t.ok(not s.contracts.is_empty(),"board contract exists")
	if not offered.ok or s.contracts.is_empty(): return true
	var contract: Dictionary=s.contracts.values()[0]
	var target: Dictionary=load("res://game/ops/world/places.gd").require_place(s,ctx,"place/selene-city")
	if not target.ok: t.ok(false,"board lunar target"); return true
	contract.target["place"]=target.value.id
	var tables:=_tables(loaded.world); tables["lane"]={}
	var isolated: Dictionary=load("res://game/ops/content/worlddb.gd").create_world_db(loaded.world.packs,tables)
	t.ok(isolated.ok,"contract board isolated WorldDB factory")
	if not isolated.ok: return true
	var rendered: Dictionary=load("res://game/ops/text/render.gd").render(s,[],isolated.value,loaded.db)
	t.ok(rendered.ok,"isolated contract board render")
	if rendered.ok:
		var matches: Array=rendered.value.actions.filter(func(a: Dictionary) -> bool: return a.cmd.v=="accept" and a.cmd.get("contract")==contract.id)
		t.ok(not matches.is_empty() and bool(matches[0].get("disabled")),"unreachable accept action disabled")
	return true

static func _embargo(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded,1)
	if not created.ok: t.ok(false,"embargo initial state"); return true
	var s: Dictionary=created.value
	var ctx:=_ctx(s,loaded)
	var place: Dictionary=load("res://game/ops/war/loc.gd").place_loc(s,ctx,"place/singapore")
	if not place.ok: t.ok(false,"embargo source port"); return true
	s.ship["pos"]=place.value; s["debtState"]={"arrears":3,"due":100,"paid":0,"seized":[]}
	var market: Dictionary=loaded.world.require_def("market","market/singapore")
	if not market.ok: t.ok(false,"embargo source market"); return true
	var denied:=Commands.apply_command(s,loaded.db,loaded.world,{"v":"trade","market":market.value.id,"buy":["stock:fuel"]})
	t.eq(denied.result,{"ok":false,"error":"selene-embargo"},"Selene market embargo through command wrapper")
	Compare.compare(t,denied.state,s,"embargo complete transaction rollback")
	return true

static func _nullish_chain(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded)
	if not created.ok: t.ok(false,"nullish chain initial state"); return true
	var s: Dictionary=created.value
	var tables:=_tables(loaded.world)
	tables.event=tables.event.duplicate()
	tables.event["test:event/first"]={"id":"test:event/first","next":"test:event/follow","text":"first","choices":[]}
	tables.event["test:event/follow"]={"id":"test:event/follow","text":"follow","choices":[{"text":"finish","effects":[]}]}
	var world: Dictionary=load("res://game/ops/content/worlddb.gd").create_world_db(loaded.world.packs,tables)
	t.ok(world.ok,"nullish chain WorldDB factory")
	if not world.ok: return true
	s["pendingChoices"]=[{"event":"test:event/first","text":"first","choices":[{"text":"choose","next":null,"effects":[]}]}]
	var chosen:=Commands.apply_command(s,loaded.db,world.value,{"v":"choose","choice":1})
	t.ok(chosen.result.ok,"nullish choice next boundary")
	t.eq(chosen.state.pendingChoices[0].event if not chosen.state.pendingChoices.is_empty() else null,"test:event/follow","present-null choice next falls back to event next")
	return true

static func _nullish_sortie(t: Variant,loaded: Dictionary) -> bool:
	var created:=_new(loaded)
	if not created.ok: t.ok(false,"nullish sortie fixture"); return true
	var command: Dictionary=load("res://game/ops/text/parse.gd").parse('出戰 {"units":null,"supplies":null,"injected":null}',created.value,loaded.world)
	t.ok(not command.has("error"),"source parser accepts null compound optional sortie fields")
	if command.has("error"): return true
	var seen: Dictionary={}
	var output:=Commands.apply_command(created.value,loaded.db,loaded.world,command,{"battle":func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
		seen["defaults"]=sortie.units is Array and sortie.units.is_empty() and sortie.injected is Array and sortie.injected.is_empty() and sortie.supplies is Dictionary and sortie.supplies.airstrikeTickets==0
		return load("res://game/ops/sortie/validate.gd").validate_sortie(s,ctx,sortie)})
	t.eq(seen.get("defaults"),true,"null optional sortie compounds use source nullish defaults")
	t.eq(output.result,{"ok":false,"error":"empty-sortie"},"null units become normal empty-sortie rejection")
	Compare.compare(t,output.state,created.value,"nullish sortie normal denial rolls back")
	var own_undefined: Dictionary={}
	for key: String in ["id","loc","place","trigger","units","supplies","injected","contract","rift","lordEncounter","operation","actors"]: own_undefined[key]=Undefined.value()
	seen.clear()
	output=Commands.apply_command(created.value,loaded.db,loaded.world,{"v":"sortie","sortie":own_undefined},{"battle":func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
		seen["omitted"]=not ["contract","rift","lordEncounter","operation","actors"].any(func(key: String) -> bool: return sortie.has(key))
		seen["trigger"]=sortie.trigger; seen["detached"]=not is_same(sortie.loc,s.ship.pos)
		return load("res://game/ops/sortie/validate.gd").validate_sortie(s,ctx,sortie)})
	t.eq(seen,{"omitted":true,"trigger":"ambush","detached":true},"own undefined optional sortie values follow nullish defaults and conditional spreads")
	t.eq(output.result,{"ok":false,"error":"empty-sortie"},"own undefined units normally rejected empty")
	Compare.compare(t,output.state,created.value,"own undefined sortie rejection complete rollback")
	return true
