extends RefCounted
const Fixture=preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Clone=preload("res://game/core/clone_state.gd")
const Generate=preload("res://game/ops/sortie/scenario.gd")
const Sim=preload("res://game/sim/run.gd")

static func _fixture(t: Variant,loaded: Dictionary) -> Dictionary:
	var result:=Fixture.create(loaded); t.ok(result.ok,"encounter original fixture")
	return result.value if result.ok else {}

static func _human(t: Variant,loaded: Dictionary) -> Dictionary:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return {}
	var encounter: Dictionary={"id":"base:encounter/test-human","family":"insect","depth":"core","size":{"w":6,"h":6},"terrainMix":[{"terrain":"terrain/tidal-flat","w":1}],"budgetByGrade":{"D":3},"anchorHere":true,"faction":"faction/residual-league","units":[{"frame":"frame/union-fr7","pilots":["person/adewale-balogun","person/arun-velan"]}]}
	var original: Dictionary=loaded.world.require_def("contract",f.contract.template)
	if not original.ok: t.ok(false,"human original contract"); return {}
	var template: Dictionary=original.value.duplicate(); template["encounter"]=[encounter.id]; template["objectives"]=[{"kind":"eliminate","params":{}}]
	var over:=Fixture.world_overlay(f.ctx,{"encounter":{encounter.id:encounter},"contract":{template.id:template}})
	t.ok(over.ok,"human world overlay")
	if not over.ok: return {}
	f["encounter"]=encounter; f["template"]=template
	return f

static func _generate(t: Variant,f: Dictionary) -> Dictionary:
	var result:=Generate.generate_scenario(f.s,f.ctx,f.sortie); t.ok(result.ok,"encounter scenario generates")
	return result.value if result.ok else {}

static func _sim(t: Variant,f: Dictionary,sc: Dictionary,seed: Variant=null) -> Dictionary:
	var result:=Sim.scenario_to_setup(f.ctx.db,sc,sc.seed if seed==null else seed); t.ok(result.ok,"encounter materializes")
	return result.value if result.ok else {}

static func run(t: Variant,loaded: Dictionary,which: String="short") -> bool:
	if which=="human-battles": return _human_battles(t,loaded)
	var script: GDScript=load("res://tests/godot/ops/sortie/encounter_cases.gd")
	for method: String in ["_fingerprint","_human_roster","_weighted","_stable","_fallback","_escort","_epithet","_mastery","_remote"]:
		if script.call(method,t,loaded)!=true: return false
	return true

static func _hash(t: Variant,sc: Dictionary,rng: Dictionary,expected: String,label: String) -> void:
	var json: Dictionary=load("res://game/core/js_json.gd").stringify({"sc":sc,"rng":rng})
	t.ok(json.ok,label+" source wire JSON")
	if json.ok: t.eq(load("res://game/core/canonical_json.gd").fnv1a64(json.value),expected,label)

static func _fingerprint(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	f.s["rng"]={"state":"0522a486b3bda0d1","inc":"000000000000006d"}
	var sc:=_generate(t,f)
	if sc.is_empty(): return true
	_hash(t,sc,f.s.rng,"ffd42971d1f09ce0","original encounter complete fingerprint")
	var prior:=Clone.clone_value(sc)
	if not prior.ok: return false
	for map: Dictionary in [prior.value.mapDef,prior.value.ops.map]: map.erase("exitsBySlot")
	_hash(t,prior.value,f.s.rng,"3d6e033ffcd15824","original pre-slot-exits fingerprint")
	var legacy:=Clone.clone_value(prior.value)
	if not legacy.ok: return false
	for map: Dictionary in [legacy.value.mapDef,legacy.value.ops.map]: map.erase("objects"); map.erase("features")
	_hash(t,legacy.value,f.s.rng,"be2027dc27300024","original pre-objects fingerprint")
	var map: Dictionary=sc.mapDef; Compare.compare(t,sc.ops.map,map,"scenario mapDef equals ops map graph")
	for kind: String in ["pickup","debris"]: t.ok(map.get("objects",[]).any(func(o: Dictionary) -> bool: return o.kind==kind),"battlefield object recipe "+kind)
	t.ok(map.get("features",[]).any(func(feature: Dictionary) -> bool: return bool(loaded.db.get_def("terrain",feature.terrain).get("destructible"))),"battlefield destructible feature recipe")
	var reserved: Array=map.exits.duplicate(); var occupied: Dictionary={}
	for cells: Array in map.deployZones.values(): reserved.append_array(cells)
	for entry: Dictionary in map.get("objects",[])+map.get("features",[]):
		var key: String="%s,%s"%[entry.at.x,entry.at.y]
		t.ok(not occupied.has(key),"battlefield objects and features do not overlap"); occupied[key]=true
		t.ok(entry.at not in reserved,"battlefield recipe avoids deployment and exits")
	return true

static func _human_roster(t: Variant,loaded: Dictionary) -> bool:
	var f:=_human(t,loaded)
	if f.is_empty(): return true
	f.contract.target.snapshot["phase"]="opening"
	var roster_person:=Clone.clone_value(f.s.roster.persons.values()[0])
	if not roster_person.ok: t.ok(false,"enemy collision full person graph clone"); return true
	f.s.roster.persons["enemy-"+f.sortie.id+"-0"]=roster_person.value
	var sc:=_generate(t,f)
	if sc.is_empty(): return true
	t.eq(sc.slots.enemy.units.size(),3,"human explicit composition ignores rift budget")
	var faction: Dictionary=loaded.db.require_def("faction","faction/residual-league"); var frame: Dictionary=loaded.db.require_def("frame","frame/union-fr7")
	if not faction.ok or not frame.ok: return false
	t.eq(sc.slots.enemy.faction,faction.value.id,"human explicit faction normalized")
	t.ok(sc.slots.enemy.units.all(func(u: Dictionary) -> bool: return u.mech==frame.value.id and not u.has("monster") and not u.has("components")),"human explicit mech with omitted components")
	var people: Array=[]; var ids: Dictionary={}; var defs: Dictionary={}
	for unit: Dictionary in sc.slots.enemy.units:
		for person: Dictionary in unit.persons: people.append(sc.personStates[person.id])
	for i in people.size():
		ids[people[i].id]=true
		if i<2: defs[people[i].def]=true
		t.ok(not f.s.roster.persons.has(people[i].id) and people[i].id.begins_with("enemy-"+f.sortie.id+"-"),"enemy pilot does not collide with roster")
	t.eq(defs.size(),2,"first two human templates distinct"); t.eq(ids.size(),3,"enemy pilot instance IDs unique")
	_sim(t,f,sc)
	return true

static func _weighted(t: Variant,loaded: Dictionary) -> bool:
	var f:=_human(t,loaded)
	if f.is_empty(): return true
	f.encounter.units.append({"frame":"frame/union-at12","w":0}); f.encounter.units[0]["components"]={}
	if not Fixture.world_overlay(f.ctx,{"encounter":{f.encounter.id:f.encounter}}).ok: return false
	var sc:=_generate(t,f)
	if sc.is_empty(): return true
	t.ok(sc.slots.enemy.units.all(func(u: Dictionary) -> bool: return u.mech.ends_with("/union-fr7")),"zero weighted frame never selected")
	for unit: Dictionary in sc.slots.enemy.units: t.eq(unit.get("components"),{},"explicit empty components retained")
	return true

static func _stable(t: Variant,loaded: Dictionary) -> bool:
	var f:=_human(t,loaded)
	if f.is_empty(): return true
	var other: Dictionary=f.encounter.duplicate(); other["id"]="base:encounter/test-other"; other["faction"]="faction/anvil-hunters"
	f.template["encounter"]=[f.encounter.id,other.id]
	if not Fixture.world_overlay(f.ctx,{"encounter":{other.id:other},"contract":{f.template.id:f.template}}).ok: return false
	var first:=_generate(t,f); var second:=_generate(t,f)
	if not first.is_empty() and not second.is_empty(): t.eq(first.slots.enemy.faction,second.slots.enemy.faction,"contract encounter pick independent of RNG position")
	return true

static func _fallback(t: Variant,loaded: Dictionary) -> bool:
	for blighted: bool in [true,false]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		f.sortie.erase("rift"); f.contract["target"]={"place":f.sortie.place}
		if not blighted: t.ok(load("res://game/ops/world/patches.gd").remove_patch(f.s,f.ctx,f.s.rifts["rift-test"].patches[0]).ok,"remove fixture core patch")
		var sc:=_generate(t,f)
		if sc.is_empty(): return true
		var family: String="insect" if blighted else loaded.world.all("rift")[0].family
		for unit: Dictionary in sc.slots.enemy.units:
			var monster: Dictionary=loaded.db.require_def("monster",unit.monster)
			if not monster.ok: return false
			var species: Dictionary=loaded.db.require_def("species",monster.value.species)
			if not species.ok: return false
			t.eq(species.value.family,family,"place-only contract fallback family")
	return true

static func _human_battles(t: Variant,loaded: Dictionary) -> bool:
	for name: String in ["league-blight-checkpoint","rival-anvil-carcass","rival-saltgull-ambush","selene-whiteglove-audit","smuggler-farside-ship","tide-unshacklers"]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		var found: Dictionary=loaded.world.require_def("encounter","encounter/"+name)
		if not found.ok: return false
		var encounter: Dictionary=found.value; var original: Dictionary=loaded.world.require_def("contract",f.contract.template)
		if not original.ok: return false
		var template: Dictionary=original.value.duplicate(); template["encounter"]=[encounter.id]; template["objectives"]=[{"kind":"eliminate","params":{}}]
		if not Fixture.world_overlay(f.ctx,{"contract":{template.id:template}}).ok: return false
		var forbidden: Dictionary={}
		for start: Dictionary in f.ctx.world.all("start"):
			for person: Variant in start.persons: forbidden[person if person is String else person.def]=true
		for recruit: Dictionary in f.ctx.world.all("recruit"):
			for source: Dictionary in recruit.sources:
				var background: Dictionary=f.ctx.world.require_def("background",source.background)
				if not background.ok: return false
				forbidden[background.value.person]=true
		for entry: Dictionary in encounter.units:
			for pilot: String in entry.get("pilots",[]): t.ok(not forbidden.has(pilot),"encounter pilot not a campaign recruit "+name)
		var sc:=_generate(t,f)
		if sc.is_empty(): return true
		t.eq(sc.slots.enemy.faction,encounter.faction,"content encounter faction "+name)
		var count: Variant=0
		for budget: Variant in encounter.budgetByGrade.values(): count+=budget
		t.eq(sc.slots.enemy.units.size(),count,"content encounter per grade budget "+name)
		var sim:=_sim(t,f,sc,1701)
		if sim.is_empty(): return true
		for i in sc.slots.enemy.units.size():
			var spawn: Dictionary=sc.slots.enemy.units[i]; var entries: Array=encounter.units.filter(func(u: Dictionary) -> bool: return u.frame==spawn.mech)
			t.ok(not entries.is_empty() and not spawn.has("monster"),"content encounter human frame "+name)
			if entries.is_empty(): continue
			if entries[0].has("components"): Compare.compare(t,spawn.get("components"),entries[0].components,"content explicit components "+name)
			else: t.ok(not spawn.has("components"),"content omitted components "+name)
			var frame: Dictionary=loaded.db.require_def("frame",spawn.mech)
			if not frame.ok: return false
			var loadout: Variant=spawn.get("components",frame.value.get("defaultLoadout")); var expected: Variant=null
			if loadout!=null:
				expected={}
				for slot: String in loadout:
					var component: Dictionary=loaded.db.require_def("component",loadout[slot])
					if not component.ok: return false
					expected[slot]=component.value.id
			var units: Array=sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id=="enemy-%s"%i)
			t.ok(not units.is_empty(),"content encounter initialized unit "+name)
			if not units.is_empty(): Compare.compare(t,units[0].get("components"),expected,"content normalized loadout "+name)
		var battle:=Sim.run_battle({"db":loaded.db,"sim":sim,"seed":1701})
		t.ok(battle.ok and battle.value.result!=null,"content encounter fixed seed complete battle "+name)
	return true

static func _escort(t: Variant,loaded: Dictionary) -> bool:
	var f:=_human(t,loaded)
	if f.is_empty(): return true
	f.template["objectives"]=[{"kind":"escort","params":{"role":"convoy"}}]
	if not Fixture.world_overlay(f.ctx,{"contract":{f.template.id:f.template}}).ok: return false
	var sc:=_generate(t,f)
	if sc.is_empty(): return true
	var sim:=_sim(t,f,sc)
	if sim.is_empty(): return true
	var escorts: Array=sim.setup.objectives.filter(func(o: Dictionary) -> bool: return o.kind=="escort")
	if escorts.is_empty(): t.ok(false,"escort objective exists"); return true
	var identity: String=escorts[0].params.unit; t.eq(identity,"player-%s"%f.sortie.units.size(),"escort objective player unit ID")
	var units: Array=sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id==identity)
	if units.is_empty(): t.ok(false,"escorted unit exists"); return true
	t.eq(units[0].owner,"player","escort owner player"); t.ok(not units[0].get("persons",[]).is_empty(),"escort has independent persons")
	t.ok(units[0].get("persons",[]).all(func(p: Dictionary) -> bool: return not f.s.roster.persons.has(p.id)),"escort persons not campaign roster")
	var prepared: Dictionary=load("res://game/ops/sortie/run.gd").sortie_battle_setup(f.s,f.ctx,f.sortie)
	t.ok(prepared.ok,"escort mapped interactive setup")
	if not prepared.ok: return true
	escorts=prepared.sim.setup.objectives.filter(func(o: Dictionary) -> bool: return o.kind=="escort"); identity=escorts[0].params.unit
	t.eq(identity,"%s/escort-%s"%[f.sortie.id,f.sortie.units.size()],"escort temporary ID mapped to sortie")
	t.ok(prepared.sim.setup.units.any(func(u: Dictionary) -> bool: return u.id==identity),"mapped escort unit exists"); t.eq(f.contract.stageIdx,0,"escort preparation leaves contract stage")
	return true

static func _epithet(t: Variant,loaded: Dictionary) -> bool:
	for existing: bool in [false,true]:
		var f:=_fixture(t,loaded)
		if f.is_empty(): return true
		if existing: f.contract.target.snapshot["depth"]="core"
		var original: Dictionary=loaded.world.require_def("contract",f.contract.template)
		if not original.ok: return false
		var template: Dictionary=original.value.duplicate(); template["objectives"]=[{"kind":"killTarget","params":{"tags":["epithet"]}}]
		if not Fixture.world_overlay(f.ctx,{"contract":{template.id:template}}).ok: return false
		var sc:=_generate(t,f)
		if sc.is_empty(): return true
		var sim:=_sim(t,f,sc)
		if sim.is_empty(): return true
		var objective: Array=sim.setup.objectives.filter(func(o: Dictionary) -> bool: return o.kind=="killTarget")
		if objective.is_empty(): t.ok(false,"epithet objective exists"); return true
		var units: Array=sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id==objective[0].params.unit)
		if units.is_empty(): t.ok(false,"epithet target exists"); return true
		t.eq(units[0].owner,"enemy","epithet target enemy"); t.eq(units[0].monster.grade,"A","epithet target grade A")
		var index: int=int(String(objective[0].params.unit).split("-")[-1]); var target: Dictionary=loaded.db.require_def("monster",sc.slots.enemy.units[index].monster)
		if not target.ok: return false
		t.ok(bool(target.value.get("epithet")),"epithet target named")
		t.eq(sc.slots.enemy.units.filter(func(u: Dictionary) -> bool: return bool(loaded.db.get_def("monster",u.monster).get("epithet"))).size(),1,"epithet target not duplicated")
	return true

static func _mastery(t: Variant,loaded: Dictionary) -> bool:
	var f:=_fixture(t,loaded)
	if f.is_empty(): return true
	var original: Dictionary=loaded.db.require_def("effect","effect/perk-soul-heart-1")
	if not original.ok: return false
	var effect: Dictionary=original.value.duplicate(true); effect.contribs[0]["value"]={"product":[{"ref":"params.factor"},{"ref":"self.attrs.resolve"}]}
	f.ctx["db"]=Fixture.definition_overlay(loaded.db,"effect",effect)
	var applied: Dictionary=load("res://game/ops/content/opseffect.gd").apply_ops_effect(f.s,f.ctx,{"applyEffect":{"target":"person","id":f.person,"effect":{"effect":effect.id,"params":{"factor":0.5}}}})
	t.ok(applied.ok and applied.value,"parameterized operational effect applies")
	t.eq(f.s.roster.persons[f.person].contribs[-1].value,f.s.roster.persons[f.person].attrsBase.resolve*0.5,"operational contribution evaluated at source")
	f.ctx["db"]=loaded.db
	var soul: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_person(loaded.db,"test-soul","person/ash")
	if not soul.ok: return false
	var person: Dictionary=loaded.db.require_def("person",soul.value.def)
	if not person.ok: return false
	t.ok(person.value.growth.has("tree"),"source soul has growth tree")
	var tree: Dictionary=loaded.db.require_def("soultree",person.value.growth.tree)
	if not tree.ok: return false
	var node: Dictionary=tree.value.nodes[0]; soul.value.will.soulTree["nodes"]=[node.id]; f.s.roster.persons[soul.value.id]=soul.value
	f.s.roster.mastery[soul.value.id]={node.id:0.25}; f.sortie.units[0].seats["soul"]=soul.value.id
	var sc:=_generate(t,f)
	if sc.is_empty(): return true
	for p: Dictionary in sc.personStates.values(): t.ok(p.contribs.all(func(c: Dictionary) -> bool: return c.value is int or c.value is float),"all sortie person contributions are numbers")
	var perk: Dictionary=loaded.db.require_def("effect",node.perk)
	if not perk.ok: return false
	var value: Dictionary=load("res://game/core/numexpr.gd").eval_num(perk.value.contribs[0].value,{"ref":func(_path: String) -> Variant: return 0})
	if not value.ok: return false
	t.eq(sc.personStates[soul.value.id].contribs[0].value,value.value*0.25,"soul perk contribution multiplied by mastery")
	return true

static func _remote(t: Variant,loaded: Dictionary) -> bool:
	var f:=_human(t,loaded)
	if f.is_empty(): return true
	f.encounter["units"]=[{"frame":"frame/union-fr7","crew":"remote","core":false}]
	if not Fixture.world_overlay(f.ctx,{"encounter":{f.encounter.id:f.encounter}}).ok: return false
	var sc:=_generate(t,f)
	if sc.is_empty(): return true
	t.ok(sc.slots.enemy.units.all(func(u: Dictionary) -> bool: return u.core==false and u.crew=="remote" and u.persons.is_empty()),"remote core false preserved in UnitSpawn")
	var sim:=_sim(t,f,sc)
	if not sim.is_empty(): t.ok(sim.setup.units.filter(func(u: Dictionary) -> bool: return u.owner=="enemy").all(func(u: Dictionary) -> bool: return u.core==false and u.crew=="remote" and u.persons.is_empty()),"remote core false preserved in UnitInit")
	return true
