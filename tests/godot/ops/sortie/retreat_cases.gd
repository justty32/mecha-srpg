extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Apply=preload("res://game/ops/sortie/apply.gd")
const Result=preload("res://game/core/result.gd")

static func _battle() -> Dictionary:
	return {"winner":"player","reason":"eliminate","rounds":3,"units":[],"persons":[],"loot":[],"log":{"events":1,"hash":"manual-battle"}}

static func _fixture(t: Variant,loaded: Dictionary) -> Dictionary:
	var fixture:=Fixture.create(loaded)
	t.ok(fixture.ok,"retreat original source fixture")
	return fixture.value if fixture.ok else {}

static func run(t: Variant,loaded: Dictionary) -> bool:
	for outcome: String in ["win","repelled","withdrew","timeout"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		f.contract["terms"]={"total":1000,"advance":100,"perHead":0}; f.contract["paidAdvance"]=true
		var copied_own: Dictionary=Clone.clone_value(f.s.mechs[f.mech])
		t.ok(copied_own.ok,"complete source fixture graph own")
		if not copied_own.ok: return true
		var own: Dictionary=copied_own.value
		var enemy: Dictionary=own.duplicate(); enemy["owner"]="enemy"
		var battle:=_battle()
		battle["units"]=[{"id":f.mech,"status":"retreated" if outcome=="withdrew" else "alive","state":own},{"id":"enemy","status":"retreated" if outcome=="repelled" else "alive","state":enemy}]
		if outcome=="withdrew": battle["winner"]="enemy"
		if outcome=="timeout": battle["winner"]=null; battle["reason"]="timeout"
		var cash: Variant=f.s.ledger.balances.cash
		t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"contract retreat applies "+outcome)
		var retry: bool=outcome in ["withdrew","timeout"]
		t.eq(f.contract.status,"active" if retry else "done","contract retreat final status "+outcome)
		t.eq(f.s.ledger.balances.cash-cash,0 if retry else 500 if outcome=="repelled" else 900,"contract retreat exact payout "+outcome)
		t.eq(f.contract.consecutiveDraws,1 if retry else 0,"contract retreat retry count "+outcome)
		if retry:
			var next: Dictionary=f.sortie.duplicate(); next["id"]="retry"
			t.ok(Apply.apply_battle_result(f.s,f.ctx,next,battle).ok,"retreat second attempt "+outcome)
			t.eq(f.contract.consecutiveDraws,2,"retreat second attempt increments count "+outcome)
			t.eq(load("res://game/ops/sim/policies.gd").greedy(f.s,f.ctx),{"ok":true,"value":{"v":"drop","contract":f.contract.id}},"retreat policy drops after two failures "+outcome)
	for template: String in ["contract/clear","contract/seal"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		var definition: Dictionary=loaded.world.require_def("contract",template)
		if not definition.ok: t.ok(false,"retreat contract template"); return true
		f.contract["template"]=definition.value.id; f.contract["terms"]={"total":1000,"advance":0,"perHead":0}; f.contract["heads"]={}
		var copied_own: Dictionary=Clone.clone_value(f.s.mechs[f.mech])
		t.ok(copied_own.ok,"complete source fixture graph own")
		if not copied_own.ok: return true
		var own: Dictionary=copied_own.value; own["owner"]="enemy"
		var battle:=_battle()
		for i in 2: battle.units.append({"id":"enemy-%s"%i,"status":"dead" if i==0 else "retreated","state":own.duplicate()})
		var cash: Variant=f.s.ledger.balances.cash
		t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"half enemy kill ratio result "+template)
		t.eq(f.contract.status,"done","repelled contract completes "+template)
		t.eq(f.s.ledger.balances.cash-cash,800 if template=="contract/clear" else 1000,"clear weighted versus seal full payout "+template)
	for phase: String in ["opening","anchored"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		var rift: Dictionary=f.s.rifts[f.sortie.rift]; rift["phase"]=phase
		var battle:=_battle(); battle["reason"]="repelled"; battle["winner"]=null
		var due: Dictionary=load("res://game/ops/world/rifts.gd").next_spring(f.s,f.ctx)
		if not due.ok: t.ok(false,"retreat next spring"); return true
		rift["nextCheck"]=due.value
		var calendar: Dictionary=loaded.world.require_def("calendar",f.s.calendar)
		if not calendar.ok: t.ok(false,"retreat calendar"); return true
		var dom: Variant=f.s.clock.dom
		t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"rift repelled applies "+phase)
		t.eq(rift.phase,"closed" if phase=="opening" else "anchored","rift closes or remains anchored "+phase)
		if phase=="anchored":
			t.ok(rift.nextCheck>due.value,"repelled anchor skips one spring check")
			var patches: Array=rift.patches.duplicate(); var age: Variant=rift.anchorAge
			f.s.clock["dom"]=fmod(dom-1+due.value-f.s.clock.day,calendar.value.daysPerMonth)+1
			f.s.clock["day"]=due.value; f.s.clock["phase"]="spring"
			t.ok(load("res://game/ops/world/rifts.gd").rifts_daily2(f.s,f.ctx).ok,"skipped spring daily")
			t.eq(rift.patches,patches,"skipped spring keeps patches")
			t.eq(rift.anchorAge,age,"skipped spring does not age anchor")
			var next: Variant=rift.nextCheck
			f.s.clock["dom"]=fmod(f.s.clock.dom-1+next-f.s.clock.day,calendar.value.daysPerMonth)+1; f.s.clock["day"]=next
			t.ok(load("res://game/ops/world/rifts.gd").rifts_daily2(f.s,f.ctx).ok,"following spring daily")
			t.eq(rift.anchorAge,age+1,"following spring ages anchor once")
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var seal: Dictionary=loaded.world.require_def("contract","contract/seal")
	if not seal.ok: return false
	f.contract["template"]=seal.value.id; f.s.rifts[f.sortie.rift]["phase"]="unanchored"
	var repelled:=_battle(); repelled["winner"]=null; repelled["reason"]="repelled"
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,repelled).ok,"seal repelled result")
	t.eq(f.s.rifts[f.sortie.rift].phase,"sealing","seal repelled still holds rift")
	t.eq(f.contract.status,"done","seal repelled contract done")
	return _operation(t,loaded)

static func _operation(t: Variant,loaded: Dictionary) -> bool:
	for side: String in ["actor","target"]:
		var created:=Fixture.merc_create(loaded)
		t.ok(created.ok,"retreat merc source fixture "+side)
		if not created.ok: return true
		var f: Dictionary=created.value; var sortie: Dictionary
		if side=="actor":
			var made:=Fixture.merc_sortie(f)
			if not made.ok: t.ok(false,"retreat merc source sortie"); return true
			sortie=made.value
		else:
			t.ok(load("res://game/ops/contracts/lifecycle.gd").cmd_accept(f.s,f.ctx,{"v":"accept","contract":f.other.id}).ok,"retreat target accepts opposite join")
			f.c["status"]="expired"; f.op["phase"]="engage"
			var place: Dictionary=load("res://game/ops/war/loc.gd").place_at(f.s,f.ctx,f.s.ship.pos)
			if not place.ok: return false
			sortie={"id":"target-sortie","day":f.s.clock.day,"place":place.value,"loc":f.s.ship.pos.duplicate(true),"trigger":"operation","operation":f.op.id,"contract":f.other.id,"units":[],"supplies":{"airstrikeTickets":0,"restraintRounds":0,"shipOverhead":false},"injected":[]}
		var selected: Dictionary=f.c if side=="actor" else f.other
		selected.merc.terms["orders"]=[]; f.op["progress"]=0.6
		var own: Dictionary={}
		for id: Variant in f.s.hangar.bays:
			if id==null or id=="": continue
			var cloned_own:=Clone.clone_value(f.s.mechs[id])
			if not cloned_own.ok: t.ok(false,"operation retreat mech graph clone"); return true
			own=cloned_own.value; break
		own["owner"]="ally" if side=="actor" else "enemy"
		var identity: String=load("res://game/ops/war/merc.gd").force_unit_id(sortie.id,"friend" if side=="actor" else "enemy",f.model,0)
		var battle:=_battle(); battle.log["events"]=0; battle.log["hash"]="merc-fixture"
		battle["winner"]="enemy" if side=="actor" else "player"; battle["units"]=[{"id":identity,"status":"retreated","state":own}]
		var relations: Script=load("res://game/ops/war/relations.gd")
		var value: Variant=relations.relation(f.s,f.op.actor,f.op.target.faction).value
		t.ok(load("res://game/ops/war/merc.gd").apply_operation_battle(f.s,f.ctx,sortie,battle).ok,"operation retreat first result "+side)
		t.ok(absf(f.op.progress-0.4)<1e-10,"operation retreat original source progress bound "+side)
		t.eq(f.op.force.morale,-1,"operation retreat reduces morale "+side)
		t.eq(relations.relation(f.s,f.op.actor,f.op.target.faction).value,value-1,"operation retreat relation minus one "+side)
		t.eq(selected.status,"active","operation first retreat stays active "+side)
		var second: Dictionary=sortie.duplicate(); second["id"]="second"
		t.ok(load("res://game/ops/war/merc.gd").apply_operation_battle(f.s,f.ctx,second,battle).ok,"operation retreat second result "+side)
		t.eq(f.op.force.morale,-2,"second operation retreat morale "+side)
		t.eq(f.op.phase,"failed","second operation retreat ends failed "+side)
		t.eq(selected.status,"done" if side=="target" else "failed","operation outcome settles chosen side "+side)
	return true
