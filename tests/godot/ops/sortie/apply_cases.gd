extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Apply=preload("res://game/ops/sortie/apply.gd")
const Templates=preload("res://game/ops/text/templates.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Ledger=preload("res://game/ops/state/ledger.gd")
const Contracts=preload("res://game/ops/contracts/index.gd")

static func _fixture(t: Variant,loaded: Dictionary) -> Dictionary:
	var created:=Fixture.create(loaded); t.ok(created.ok,"apply exact source fixture")
	return created.value if created.ok else {}

static func _battle() -> Dictionary:
	return {"winner":"player","reason":"eliminate","rounds":3,"units":[],"persons":[],"loot":[],"log":{"events":1,"hash":"manual-battle"}}

static func _mech(t: Variant,db: Variant,id: String,frame: String) -> Dictionary:
	var built: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_mech(db,id,frame)
	t.ok(built.ok,"apply real mech "+id)
	return built.value if built.ok else {}

static func _used(s: Dictionary) -> Variant:
	var used: Variant=s.inventory.components.size()+s.inventory.relics.size()
	for key: String in s.ledger.balances:
		if key.begins_with("stock:") and key!="stock:fuel": used+=s.ledger.balances[key]
	return used

static func run(t: Variant,loaded: Dictionary) -> bool:
	var script: GDScript=load("res://tests/godot/ops/sortie/apply_cases.gd")
	for method: String in ["_alive","_anchor","_ledger","_opening","_timeout","_escort","_collected","_cargo","_collected_beast","_own","_salvage","_salvage_overflow"]:
		if script.call(method,t,loaded)!=true: return false
	return true

static func _alive(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var battle:=_battle()
	var copied_full: Dictionary=Clone.clone_value(f.s.mechs[f.mech])
	t.ok(copied_full.ok,"complete source fixture graph full")
	if not copied_full.ok: return true
	var full: Dictionary=copied_full.value
	var ids: Array=full.parts.keys(); ids.sort(); var part: String=ids[0]; var maximum: Variant=full.parts[part].layers[0].hp
	f.s.mechs[f.mech].parts[part].layers[0]["hp"]=maximum-7; full.parts[part].layers[0]["hp"]=maximum-10
	battle.units.append({"id":f.mech,"status":"alive","state":full})
	var copied_person: Dictionary=Clone.clone_value(f.s.roster.persons[f.person])
	t.ok(copied_person.ok,"complete source fixture graph person")
	if not copied_person.ok: return true
	var person: Dictionary=copied_person.value
	f.s.roster.persons[f.person].pools.hp["cur"]-=4; person.pools.hp["cur"]-=6
	battle.persons.append({"id":f.person,"status":"alive","state":person,"xpGained":0})
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"alive result applies")
	t.eq(f.s.mechs[f.mech].parts[part].layers[0].hp,maximum-10,"alive preserves already included old damage")
	t.eq(f.s.roster.persons[f.person].pools.hp.cur,person.pools.hp.max-6,"alive person already included damage")
	t.eq(f.s.clock.day,f.sortie.day,"battle application does not advance clock")
	return true

static func _anchor(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var anchor:=_mech(t,loaded.db,"anchor-unit","frame/bio-nestmother")
	if anchor.is_empty(): return true
	anchor["owner"]="enemy"; var dead: Dictionary={"id":anchor.id,"status":"dead","state":anchor}
	var duplicated:=Clone.clone_value(dead)
	t.ok(duplicated.ok,"duplicate anchor full graph fixture")
	if not duplicated.ok: return true
	var battle:=_battle(); battle["units"]=[dead,duplicated.value]
	battle["events"]=[{"seq":0,"round":1,"type":"UnitDied","payload":{"unit":anchor.id}},{"seq":1,"round":1,"type":"UnitDied","payload":{"unit":anchor.id}}]
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"anchor duplicate result applies")
	t.eq(f.s.rifts[f.sortie.rift].phase,"unanchored","anchor death unanchors rift")
	var heads: Variant=0
	for count: Variant in f.contract.heads.values(): heads+=count
	t.eq(heads,1,"duplicate anchor head counted once"); t.eq(f.contract.status,"done","anchor contract completes")
	var copied_before: Dictionary=Clone.clone_value(f.s)
	t.ok(copied_before.ok,"full graph fixture clone before")
	if not copied_before.ok: return true
	var before: Dictionary=copied_before.value
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"anchor repeated apply")
	Compare.compare(t,f.s,before,"anchor repeated full state unchanged")
	return true

static func _ledger(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var battle:=_battle(); battle.loot.append({"fromUnit":"enemy-0","components":[],"materials":{"scrap":7}})
	var before: Variant=f.s.ledger.balances["stock:scrap"]
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"loot posted")
	t.eq(f.s.ledger.balances["stock:scrap"],before+7,"loot exact scrap amount")
	t.ok(f.s.ledger.entries.any(func(e: Dictionary) -> bool: return e.reason=="battle-loot:"+battle.log.hash and e.account=="stock:scrap" and bool(e.get("ref"))),"loot ledger contains battle hash and source reference")
	t.eq(Ledger.check_ledger(f.s),[],"loot ledger reconciles")
	t.ok(f.s.log.any(func(e: Dictionary) -> bool: return e.type=="BattleResolved" and e.payload.hash==battle.log.hash and e.payload.rounds==battle.rounds),"battle resolved exact hash and rounds")
	return true

static func _opening(t: Variant,loaded: Dictionary) -> bool:
	for status: String in ["dead","retreated","captured"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		var rift: Dictionary=f.s.rifts[f.sortie.rift]; rift["phase"]="opening"; rift.erase("anchor")
		f.contract.target.snapshot["phase"]="opening"
		var offered:=Contracts.offer_contract(f.s,f.ctx,"contract/seal",f.contract.issuer,f.contract.target)
		t.ok(offered.ok and offered.value!=null,"opening competing seal offered")
		if not offered.ok or offered.value==null: return true
		var vanguard:=_mech(t,loaded.db,"vanguard","frame/bio-mite")
		if vanguard.is_empty(): return true
		vanguard["owner"]="player" if status=="captured" else "enemy"
		var battle:=_battle(); battle.units.append({"id":vanguard.id,"status":status,"state":vanguard})
		t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"opening clear result "+status)
		t.eq(rift.phase,"closed","opening rift closes "+status)
		t.eq(Contracts.offer_contract(f.s,f.ctx,f.contract.template,f.contract.issuer,f.contract.target),{"ok":true,"value":null},"closed rift refuses future contract "+status)
		t.eq(offered.value.status,"expired","competing opening offer expired "+status)
		t.ok(not f.s.contracts.values().any(func(c: Dictionary) -> bool: return c.target.get("rift")==rift.id and c.status=="offered"),"closed rift leaves no live offers "+status)
	return true

static func _timeout(t: Variant,loaded: Dictionary) -> bool:
	for exit: String in ["retry","drop","expire"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		var battle:=_battle(); battle["winner"]=null; battle["reason"]="timeout"; battle["rounds"]=20
		var copied_worn: Dictionary=Clone.clone_value(f.s.mechs[f.mech])
		t.ok(copied_worn.ok,"complete source fixture graph worn")
		if not copied_worn.ok: return true
		var worn: Dictionary=copied_worn.value; worn.parts.torso.layers[0]["hp"]-=3; worn.pools["ammo-30"]["cur"]-=1
		battle.units.append({"id":f.mech,"status":"alive","state":worn}); var cash: Variant=f.s.ledger.balances.cash
		t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"timeout result "+exit)
		t.eq(f.contract.status,"active","timeout contract remains active "+exit); t.ok(not f.contract.get("settled",false),"timeout not settled "+exit)
		t.eq(f.s.ledger.balances.cash,cash,"timeout pays no cash "+exit)
		t.eq(f.s.mechs[f.mech].parts.torso.layers[0].hp,worn.parts.torso.layers[0].hp,"timeout persists damage "+exit)
		t.eq(f.s.mechs[f.mech].pools["ammo-30"].cur,worn.pools["ammo-30"].cur,"timeout persists ammo "+exit)
		if exit=="retry":
			var retry: Dictionary=f.sortie.duplicate(); retry["id"]="sortie-retry"
			t.ok(Apply.apply_battle_result(f.s,f.ctx,retry,_battle()).ok,"timeout retry result"); t.eq(f.contract.status,"done","timeout retry completes")
		elif exit=="drop": t.eq(Contracts.cmd_drop(f.s,f.ctx,{"v":"drop","contract":f.contract.id}),{"ok":true},"timeout can drop"); t.eq(f.contract.status,"cancelled","timeout dropped status")
		else: f.s.clock["day"]=f.contract.deadlineDay+1; t.ok(Contracts.contracts_daily7(f.s,f.ctx).ok,"timeout expiry daily"); t.eq(f.contract.status,"failed","timeout expires normally")
	return true

static func _escort(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var escort:=_mech(t,loaded.db,f.sortie.id+"/escort-0","frame/bio-nestmother")
	if escort.is_empty(): return true
	escort["owner"]="player"
	var copied_enemy: Dictionary=Clone.clone_value(f.s.mechs[f.mech])
	t.ok(copied_enemy.ok,"complete source fixture graph enemy")
	if not copied_enemy.ok: return true
	var enemy: Dictionary=copied_enemy.value; enemy["id"]="enemy-unit"; enemy["owner"]="enemy"
	var battle:=_battle(); battle["units"]=[{"id":escort.id,"status":"dead","state":escort},{"id":enemy.id,"status":"dead","state":enemy}]
	battle["events"]=[{"seq":0,"round":1,"type":"UnitDied","payload":{"unit":escort.id}},{"seq":1,"round":1,"type":"UnitDied","payload":{"unit":enemy.id}}]
	battle.loot.append({"fromUnit":escort.id,"components":[],"materials":{"scrap":3}}); var scrap: Variant=f.s.ledger.balances["stock:scrap"]
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"dead escort battle applies")
	t.eq(f.contract.heads,{f.sortie.id+"/"+enemy.id:1},"escort not counted as enemy head")
	t.eq(f.s.rifts[f.sortie.rift].phase,"anchored","escort does not count as anchor")
	t.eq(f.s.pendingChoices.size(),0,"escort corpse not salvageable"); t.eq(f.s.ledger.balances["stock:scrap"],scrap,"escort loot ignored")
	t.ok(not f.s.mechs.has(escort.id),"escort not added to owned mechs")
	return true

static func _collected(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var battle:=_battle(); battle["winner"]="enemy"; battle["reason"]="withdrew"
	var pickup: Dictionary={"fromUnit":"wreck-source","owner":"player","collected":true,"components":[],"materials":{"scrap":5}}
	battle["loot"]=[pickup,pickup.duplicate(true),{"fromUnit":pickup.fromUnit,"components":[],"materials":{"scrap":5}}]
	var scrap: Variant=f.s.ledger.balances["stock:scrap"]
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"withdrawn collected material result")
	t.eq(f.s.ledger.balances["stock:scrap"],scrap+5,"collected source paid once even withdrawal")
	t.eq(Ledger.check_ledger(f.s),[],"collected ledger clean")
	var copied_before: Dictionary=Clone.clone_value(f.s)
	t.ok(copied_before.ok,"full graph fixture clone before")
	if not copied_before.ok: return true
	var before: Dictionary=copied_before.value
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"collected result reapply")
	Compare.compare(t,f.s,before,"collected result full state idempotent")
	return true

static func _cargo(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	f.s.ship.capacity["cargo"]=_used(f.s)+2
	var before: Variant=f.s.ledger.balances.get("stock:flesh",0)
	var battle:=_battle(); battle.loot.append({"fromUnit":"corpse-source","owner":"player","collected":true,"components":[],"materials":{"flesh":5}})
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"cargo overflow result")
	t.eq(f.s.ledger.balances["stock:flesh"],before+2,"cargo accepts only free capacity")
	t.ok(f.s.places[f.sortie.place].wreckage.any(func(bundle: Dictionary) -> bool: return bundle.materials.get("stock:flesh")==3),"cargo overflow stashed at sortie place")
	t.eq(Ledger.check_ledger(f.s),[],"cargo overflow ledger clean")
	return true

static func _collected_beast(t: Variant,loaded: Dictionary) -> bool:
	for owner: String in ["player","enemy"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		var beast:=_mech(t,loaded.db,"collected-beast","frame/bio-nestmother")
		if beast.is_empty(): return true
		beast["owner"]="enemy"; var battle:=_battle(); battle.units.append({"id":beast.id,"status":"dead","state":beast})
		battle.loot.append({"fromUnit":beast.id,"owner":owner,"collected":true,"components":[],"materials":{"flesh":5}})
		var before: Variant=f.s.ledger.balances.get("stock:flesh",0)
		t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"collected beast result "+owner)
		t.eq(f.s.pendingChoices.size(),0,"collected beast no duplicate corpse choice "+owner)
		t.eq(f.s.ledger.balances.get("stock:flesh",0),before+(5 if owner=="player" else 0),"collected owner determines material recipient "+owner)
	return true

static func _own(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var own:=Clone.clone_value(f.s.mechs[f.mech])
	if not own.ok: t.ok(false,"own wreck state graph clone"); return true
	var battle:=_battle(); battle.units.append({"id":f.mech,"status":"dead","state":own.value})
	battle.loot.append({"fromUnit":f.mech,"owner":"enemy","collected":true,"components":[],"materials":{"scrap":5}})
	var copied_components:=Clone.clone_value(f.s.inventory.components); var copied_wreckage:=Clone.clone_value(f.s.places[f.sortie.place].wreckage)
	t.ok(copied_components.ok and copied_wreckage.ok,"own wreck complete inventory fixtures")
	if not copied_components.ok or not copied_wreckage.ok: return true
	var components: Array=copied_components.value; var scrap: Variant=f.s.ledger.balances["stock:scrap"]; var wreckage: Array=copied_wreckage.value
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"enemy collected own wreck result")
	Compare.compare(t,f.s.inventory.components,components,"own wreck components not duplicated")
	t.eq(f.s.ledger.balances["stock:scrap"],scrap,"enemy collected own wreck gives no scrap")
	Compare.compare(t,f.s.places[f.sortie.place].wreckage,wreckage,"enemy collected own wreck not stashed")
	return true

static func _salvage(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var beast:=_mech(t,loaded.db,"uncollected-beast","frame/bio-nestmother")
	if beast.is_empty(): return true
	beast["owner"]="enemy"; var battle:=_battle(); battle.units.append({"id":beast.id,"status":"dead","state":beast})
	t.ok(Apply.apply_battle_result(f.s,f.ctx,f.sortie,battle).ok,"uncollected corpse creates salvage choice")
	var prompts: Array=f.s.pendingChoices.filter(func(p: Dictionary) -> bool: return not p.choices.is_empty() and p.choices[0].text=="拆")
	t.ok(not prompts.is_empty(),"uncollected corpse dismantle prompt")
	if prompts.is_empty(): return true
	var before: Variant=f.s.ledger.balances.get("stock:flesh",0); var seq: int=f.s.log.size(); var amount: Variant=loaded.db.rules.constants.battlefieldCorpseSalvage
	t.ok(amount>0,"corpse fallback salvage positive")
	var applied: Dictionary=load("res://game/ops/content/opseffect.gd").apply_ops_effects(f.s,f.ctx,prompts[0].choices[0].effects)
	t.ok(applied.ok and applied.value,"dismantle effects applied")
	t.eq(f.s.ledger.balances["stock:flesh"],before+amount,"dismantle exact corpse material")
	t.eq(Ledger.check_ledger(f.s),[],"dismantle ledger clean")
	var lines: Array=f.s.log.slice(seq).map(func(e: Dictionary) -> String: return Templates.event_log(e,f.s,loaded.world).text)
	t.ok("拆下：屍料 +%s。"%int(amount) in lines,"dismantle Chinese material report")
	t.ok(not lines.any(func(line: String) -> bool: return line.contains("stock:") or line.contains("計畫外")),"dismantle report hides internal IDs")
	return true

static func _salvage_overflow(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	f.s.ship.capacity["cargo"]=_used(f.s)+1
	var carcass: Dictionary={"id":"carcass-x","species":loaded.db.all("species")[0].id,"grade":"C","parts":{},"decayPerDay":0.1,"slot":-1}
	var seq: int=f.s.log.size()
	var applied: Dictionary=load("res://game/ops/content/opseffect.gd").apply_ops_effects(f.s,f.ctx,[{"salvage":{"place":f.sortie.place,"loot":{"components":[],"materials":{"stock:flesh":3}},"carcass":carcass,"keep":false}}])
	t.ok(applied.ok and applied.value,"overflow dismantle effects applied")
	var lines: Array=f.s.log.slice(seq).map(func(e: Dictionary) -> String: return Templates.event_log(e,f.s,loaded.world).text)
	t.ok("拆下：屍料 +1。" in lines,"overflow dismantle stored amount report")
	t.ok(lines.any(func(line: String) -> bool: return line.begins_with("貨艙裝不下：屍料 2 份")),"overflow dismantle remainder report")
	return true
