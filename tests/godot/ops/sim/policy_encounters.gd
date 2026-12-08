extends RefCounted
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Policies=preload("res://game/ops/sim/policies.gd")
const Commands=preload("res://game/ops/time/commands.gd")

static func run(t: Variant,loaded: Dictionary) -> bool:
	var created:=Fixture.create(loaded)
	t.ok(created.ok,"merc escape source fixture")
	if not created.ok: return true
	var f: Dictionary=created.value
	f.contract["operation"]="operation-test"; f.s.hangar["bays"]=[]
	f.s.ship["path"]={"cells":[f.sortie.loc.cell],"legs":[{"map":f.sortie.loc.map,"cells":[f.sortie.loc.cell]}],"to":{"place":f.contract.target.place},"via":[]}
	var ambush: Dictionary=f.sortie.duplicate(); ambush["loc"]=f.s.ship.pos.duplicate(true); ambush["trigger"]="ambush"; ambush["units"]=[]
	f.s["pendingBattle"]=ambush
	var command: Dictionary=Policies.merc(f.s,f.ctx)
	t.eq(command,{"ok":true,"value":{"v":"drift"}},"merc with no units escapes voyage ambush")
	if not command.ok: return true
	var escaped:=Commands.apply_command(f.s,loaded.db,loaded.world,command.value)
	t.ok(escaped.result.ok,"merc drift accepted")
	t.ok(not escaped.state.has("pendingBattle") and not escaped.state.ship.has("path"),"merc drift clears battle and path")
	var resumed:=Commands.apply_command(escaped.state,loaded.db,loaded.world,{"v":"wait","days":1})
	t.eq(resumed.state.clock.day,f.s.clock.day+1,"merc escape advances next day")
	created=Fixture.create(loaded)
	if not created.ok: t.ok(false,"random encounter source fixture"); return true
	f=created.value
	f.s["actors"]={"test":{"id":"test","kind":"swarm","faction":"enemy","pos":f.s.ship.pos.duplicate(true),"mp":60,"str":10,"goal":{"type":"idle"},"stance":"hostile","born":0,"flags":[]}}
	f.s.ship["drifting"]=true; f.ctx["battleAvailable"]=false
	t.ok(load("res://game/ops/world/encounter.gd").check_actor_contacts(f.s,f.ctx).ok,"real actor encounter contact")
	t.eq(Policies.random(f.s,f.ctx),{"ok":true,"value":{"v":"choose","choice":1}},"random without runner evades swarm")
	f.s.actors.test["kind"]="patrol"
	command=Policies.random(f.s,f.ctx)
	t.ok(command.ok and command.value.v=="choose" and command.value.choice in [1,3],"random without runner chooses peaceful option")
	var ready: Dictionary=f.ctx.duplicate(); ready["battleAvailable"]=true
	for strength in [0,9007199254740991]:
		f.s.actors.test["str"]=strength
		t.eq(Policies.greedy(f.s,ready),{"ok":true,"value":{"v":"choose","choice":3}},"greedy negotiates patrol regardless strength "+str(strength))
	f.s.actors.test["kind"]="swarm"; f.s.actors.test["str"]=1
	t.eq(Policies.greedy(f.s,ready),{"ok":true,"value":{"v":"choose","choice":1}},"greedy low strength swarm still evades")
	f.s.erase("pendingEncounter")
	var intercept: Dictionary=f.sortie.duplicate(); intercept["trigger"]="intercept"; intercept["actors"]=["test"]
	f.s["pendingBattle"]=intercept
	command=Policies.random(f.s,f.ctx)
	t.eq(command,{"ok":true,"value":{"v":"drift"}},"random without runner drifts pending intercept")
	if not command.ok: return true
	escaped=Commands.apply_command(f.s,loaded.db,loaded.world,command.value)
	t.ok(escaped.result.ok and escaped.state.ship.fuel.cur<f.s.ship.fuel.cur,"pending intercept escape spends fuel")
	ambush=f.sortie.duplicate(); ambush["trigger"]="ambush"; f.s["pendingBattle"]=ambush
	f.s.ship.fuel["cur"]=0; f.s.ledger.balances["stock:fuel"]=0
	command=Policies.random(f.s,ready)
	t.ok(command.ok and command.value.v=="sortie","runner allows ambush battle with no fuel")
	if command.ok:
		var out:=Commands.apply_command(f.s,loaded.db,loaded.world,command.value,{"battle":func(state: Dictionary,_ctx: Dictionary,_sortie: Dictionary) -> Dictionary:
			state.erase("pendingBattle"); return {"ok":true}})
		t.ok(out.result.ok,"ambush runner resolves pending battle")
	return true
