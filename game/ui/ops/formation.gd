extends RefCounted
const Validate = preload("res://game/ops/sortie/validate.gd")
const Loc = preload("res://game/ops/war/loc.gd")

static func seats(s: Dictionary, ctx: Dictionary, id: String) -> Array:
	var frame: Variant = ctx.db.get_def("frame",s.mechs[id].frame)
	if frame == null: return []
	var body: Variant = ctx.db.get_def("bodyplan",frame.bodyPlan)
	var out: Array = []
	if body != null:
		for part: Dictionary in body.parts: out.append_array(part.get("seats",[]))
	return out

static func options(s: Dictionary, ctx: Dictionary, mech: String, seat: Dictionary) -> Array:
	if s.restraint.beasts.get(mech,{}).get("kind") == "live": return []
	var bonds: Dictionary = s.get("crew",{}).get("bonds",{})
	var out: Array = []; var ids: Array = s.roster.persons.keys(); ids.sort()
	for id: String in ids:
		var p: Dictionary = s.roster.persons[id]
		if s.roster.dead.any(func(d: Dictionary) -> bool: return d.person == id) or p.pools.get("hp",{}).get("cur",1) == 0 or s.flags.get("withering:"+id,0): continue
		if p.effects.any(func(e: Dictionary) -> bool: return str(e.effect).get_file() == "withering"): continue
		var bound: bool = false
		for key: String in bonds:
			if bonds[key].person == id and (key != mech or bonds[key].seat != seat.id): bound = true
		if bound or bonds.has(mech) and bonds[mech].seat == seat.id and bonds[mech].person != id: continue
		var def: Variant = ctx.db.get_def("person",p.def)
		if def != null and (seat.accepts.has("soul" if def.kind == "soul" else "pilot") or seat.accepts.has("passenger")): out.append(id)
	return out

static func mode(s: Dictionary, ctx: Dictionary, unit: Dictionary) -> String:
	if s.restraint.beasts.get(unit.mech,{}).get("kind") == "live": return "instinct"
	var human: bool = false; var soul: bool = false
	for id: Variant in unit.seats.values():
		if id == null or not s.roster.persons.has(id): continue
		var def: Variant = ctx.db.get_def("person",s.roster.persons[id].def)
		if def != null:
			human = human or def.kind == "human"; soul = soul or def.kind == "soul"
	return "shared" if human and soul else "pilot" if human else "soul" if soul else "scripted" if unit.get("crew") == "ai" else "none"

static func unit(s: Dictionary, ctx: Dictionary, id: String, used: Array) -> Dictionary:
	var out: Dictionary = {"mech":id,"seats":{},"controlMode":"none"}
	if s.mechs[id].get("crew") == "ai": out["crew"] = "ai"
	for seat: Dictionary in seats(s,ctx,id):
		var available: Array = options(s,ctx,id,seat).filter(func(pid: String) -> bool: return not pid in used)
		var preferred: Variant = s.get("crew",{}).get("bonds",{}).get(id,{}).get("person",s.mechs[id].seats.get(seat.id))
		var person: Variant = preferred if preferred in available else available[0] if not available.is_empty() else null
		out.seats[seat.id] = person
		if person != null: used.append(person)
	out.controlMode = mode(s,ctx,out)
	return out

static func ready(s: Dictionary, ctx: Dictionary, id: String) -> bool:
	if not s.mechs.has(id) or id in s.hangar.dormant: return false
	var mech: Dictionary = s.mechs[id]
	var frame: Variant = ctx.db.get_def("frame",mech.frame)
	if frame == null: return false
	var body: Variant = ctx.db.get_def("bodyplan",frame.bodyPlan)
	if body == null: return false
	for part: Dictionary in body.parts:
		if part.functions.any(func(f: String) -> bool: return f in ["core","locomotion"]) and (not mech.parts.has(part.id) or mech.parts[part.id].broken): return false
	if s.jobs.any(func(j: Dictionary) -> bool: return j.target == id and (j.paid or j.doneHours > 0) and j.doneHours < j.needHours): return false
	var abilities: Array = frame.innateAbilities.duplicate()
	for part: Dictionary in mech.parts.values():
		if part.broken: continue
		var components: Array = []; var slots: Array = part.components.keys(); slots.sort()
		for slot: String in slots:
			var component: Variant = part.components[slot]
			if not component: continue
			var def_id: Variant = component
			for owned: Dictionary in s.inventory.components:
				if owned.id == component: def_id = owned.def
			var def: Variant = ctx.db.get_def("component",def_id)
			if def != null: components.append(def)
		var layer: int = part.layers.size()-components.filter(func(def: Dictionary) -> bool: return def.has("hp")).size()
		for def: Dictionary in components:
			if def.has("hp"):
				var hp: Dictionary = part.layers[layer] if layer >= 0 and layer < part.layers.size() else {}; layer += 1
				if hp.is_empty() or hp.get("broken",false) or hp.hp <= 0: continue
			abilities.append_array(def.abilities)
	for id_ability: String in abilities:
		var ability: Variant = ctx.db.get_def("ability",id_ability)
		if ability == null or ability.mode != "activated": continue
		var pools: Array = [ability.ammoPool] if ability.get("ammoPool") else []
		for cost: Dictionary in ability.costs:
			if str(cost.pool).begins_with("ammo"): pools.append(cost.pool)
		if pools.all(func(pool: String) -> bool: return mech.pools.get(pool,{}).get("cur",0) > 0): return true
	return false

static func draft(s: Dictionary, ctx: Dictionary, contract: String = "") -> Dictionary:
	var active: Variant = s.contracts.get(contract)
	if active == null:
		for c: Dictionary in s.contracts.values():
			if c.status in ["active","stage"]: active = c; break
	var here: Dictionary = Loc.place_at(s,ctx,s.ship.pos)
	var place: Variant = active.target.place if active != null else here.get("value")
	var located: Dictionary = Loc.place_loc(s,ctx,place) if place != null else {"ok":true,"value":s.ship.pos}
	var out: Dictionary = s.pendingBattle.duplicate(true) if s.get("pendingBattle") != null else {"id":"ui-draft","day":s.clock.day,"place":place,"loc":located.get("value",s.ship.pos).duplicate(true),"trigger":"contract" if active != null else "ambush","units":[],"supplies":{"airstrikeTickets":0,"restraintRounds":0,"shipOverhead":s.ship.hull.cur > 0},"injected":[]}
	if active != null and not s.get("pendingBattle"):
		out["contract"] = active.id
		if active.target.get("rift"): out["rift"] = active.target.rift
	if out.units.is_empty():
		var used: Array = []
		for id: String in candidates(s):
			if not ready(s,ctx,id): continue
			var next: Dictionary = unit(s,ctx,id,used)
			var test: Dictionary = out.duplicate(true); test.erase("contract"); test.erase("rift")
			test.place = here.get("value"); test.loc = s.ship.pos.duplicate(true); test.supplies.shipOverhead = false; test.units = [next]
			if next.controlMode != "none" and Validate.validate_sortie(s,ctx,test).ok: out.units.append(next)
			else:
				for person: Variant in next.seats.values(): used.erase(person)
	return out

static func candidates(s: Dictionary) -> Array:
	var out: Array = []
	for id: Variant in s.hangar.bays + s.restraint.slots + s.hangar.dormant:
		if id != null and s.mechs.has(id) and not id in out: out.append(id)
	out.sort(); return out

static func error(s: Dictionary, ctx: Dictionary, value: Dictionary) -> String:
	var valid: Dictionary = Validate.validate_sortie(s,ctx,value)
	if not valid.ok: return load("res://game/ui/ops/labels.gd").rejection(str(valid.error))
	return "機體尚未配置駕駛或機魂" if value.units.any(func(u: Dictionary) -> bool: return u.controlMode == "none" and u.get("crew") != "ai") else ""

static func toggle(s: Dictionary, ctx: Dictionary, value: Dictionary, mech: String) -> void:
	if value.is_empty() or not s.mechs.has(mech): return
	for i: int in range(value.units.size()):
		if value.units[i].mech == mech: value.units.remove_at(i); return
	var used: Array = []
	for u: Dictionary in value.units: used.append_array(u.seats.values())
	value.units.append(unit(s,ctx,mech,used))

static func set_ai(s: Dictionary, ctx: Dictionary, value: Dictionary, action: Dictionary) -> void:
	for u: Dictionary in value.get("units",[]):
		if u.mech == action.mech:
			if action.enabled: u["crew"] = "ai"
			else: u.erase("crew")
			u.controlMode = mode(s,ctx,u)

static func set_seat(s: Dictionary, ctx: Dictionary, value: Dictionary, action: Dictionary) -> String:
	for u: Dictionary in value.get("units",[]):
		if u.mech != action.mech: continue
		for seat: Dictionary in seats(s,ctx,u.mech):
			if seat.id != action.seat: continue
			if action.person != null and not action.person in options(s,ctx,u.mech,seat): return "人物與座位不相容"
			u.seats[seat.id] = action.person; u.controlMode = mode(s,ctx,u); return ""
	return "人物與座位不相容"
