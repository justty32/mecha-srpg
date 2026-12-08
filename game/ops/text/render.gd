extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result=preload("res://game/core/result.gd")
const Names=preload("res://game/ops/text/names.gd")
const Rooms=preload("res://game/ops/text/rooms.gd")
const Templates=preload("res://game/ops/text/templates.gd")

static func _action(label: String,cmd: Dictionary,state: Dictionary,world: Variant,room: Dictionary,used: Dictionary,disabled: Variant=null) -> Dictionary:
	var specific: String="go:"+cmd.room if cmd.v=="go" else "choose:"+str(cmd.choice) if cmd.v=="choose" else cmd.v
	var context: String="prompt" if state.get("pendingEncounter") or not state.pendingChoices.is_empty() else "room"
	var bindings: Array=[]
	for keymap: Dictionary in world.all("keymap"):
		for binding: Dictionary in keymap.bindings:
			if binding.get("context","prompt" if binding.action.begins_with("choose:") else "room")==context: bindings.append(binding)
	var binding: Variant=null
	for candidate: Dictionary in bindings:
		if candidate.action==specific: binding=candidate; break
	if binding==null:
		for candidate: Dictionary in bindings:
			if candidate.action==cmd.v: binding=candidate; break
	var key: Variant=null
	if binding!=null:
		for candidate: String in binding.keys:
			if not used.has(candidate.to_lower()): key=candidate; used[candidate.to_lower()]=true; break
	var group: String="rooms" if cmd.v=="go" else "choices" if cmd.v=="choose" else "system" if cmd.v in ["save","help"] else room.id
	var encoded: Dictionary=preload("res://game/core/js_json.gd").stringify(cmd)
	if not Result.is_ok(encoded): return encoded
	var out: Dictionary={"id":specific+":"+encoded.value,"label":label,"cmd":cmd,"group":group,"tooltip":label+("（"+key+"）" if key!=null else "")+("："+disabled if disabled else "")}
	if key!=null: out["key"]=key
	if disabled: out["disabled"]=disabled
	return Result.success(out)

static func render(state: Dictionary,events: Array,world: Variant,db: Variant,show_map: bool=false) -> Dictionary:
	Names.register_text_db(world,db)
	var ctx: Dictionary={"db":db,"world":world,"emit":func(_type: String,_payload: Dictionary={}) -> Dictionary: return Result.failure("唯讀查詢")}
	var described:=Rooms.describe_room(Rooms.current_room(state),state,world,db)
	if not Result.is_ok(described): return described
	var room: Dictionary=described.value
	var traces: Array=load("res://game/ops/world/lords.gd").lord_trace(state,ctx)
	if room.id=="bridge":
		for trace: Dictionary in traces: room.desc.append("王跡　%s（最後目擊第 %s 天）"%[trace.text,preload("res://game/ops/text/format.gd").number_string(trace.sinceDay)])
	var used: Dictionary={}
	var action: Callable=func(label: String,cmd: Dictionary,disabled: Variant=null) -> Dictionary: return _action(label,cmd,state,world,room,used,disabled)
	var panels: Dictionary={"ledger":[],"roster":[],"rifts":[],"queue":[],"ship":[]}
	if show_map:
		panels["map"]=[]
		for place: Dictionary in load("res://game/ops/world/places.gd").all_places(state,ctx):
			var path: Dictionary=load("res://game/ops/world/move.gd").shortest_path(state,ctx,state.ship.pos,place.id)
			if not Result.is_ok(path): return path
			var blight: Dictionary=load("res://game/ops/world/blight.gd").blight_at(state,ctx,{"map":place.map,"cell":place.at,"region":""})
			if not Result.is_ok(blight): return blight
			panels.map.append({"id":place.id,"name":place.name,"map":place.map,"x":place.at.x,"y":place.at.y,"blight":blight.value.depth if blight.value!=null else "clean","days":path.value.days if path.value!=null else null,"travel":"%s 天"%path.value.days if path.value!=null else "無法抵達"})
	if not traces.is_empty(): panels["namedLords"]=traces.map(func(trace: Dictionary) -> Dictionary: return trace.duplicate())
	for account in ["cash","debt","stock:flesh","stock:fuel"]: panels.ledger.append({"account":account,"balance":state.ledger.balances.get(account,0)})
	var ids: Array=state.roster.persons.keys(); ids.sort()
	for id: String in ids: panels.roster.append({"id":id,"name":Names.entity_name(id,state,world),"role":state.roster.employment.get(id,{}).get("role",""),"owed":state.roster.employment.get(id,{}).get("owed",0)})
	ids=state.rifts.keys(); ids.sort()
	for id: String in ids:
		var rift: Dictionary=state.rifts[id]
		var cells:=0
		for patch: String in rift.patches: cells+=state.patches.get(patch,{}).get("cells",[]).size()
		panels.rifts.append({"id":id,"place":rift.site,"map":rift.at.map,"x":rift.at.cell.x,"y":rift.at.cell.y,"name":Names.entity_name(rift.site,state,world),"patches":rift.patches.size(),"cells":cells,"phase":rift.phase,"width":rift.width})
	var jobs: Array=state.jobs.duplicate()
	Collation.stable_sort(jobs, _collation_21)
	for job: Dictionary in jobs: panels.queue.append({"id":job.id,"kind":job.kind,"target":job.target,"done":job.doneHours,"need":job.needHours,"priority":job.priority})
	var place: Dictionary=load("res://game/ops/war/loc.gd").place_at(state,ctx,state.ship.pos)
	if not Result.is_ok(place): return place
	var ship_destination: Variant=null
	if state.ship.get("path"):
		var encoded: Dictionary=preload("res://game/core/js_json.gd").stringify(state.ship.path.to)
		if not Result.is_ok(encoded): return encoded
		ship_destination=encoded.value
	panels.ship.append({"place":place.value,"map":state.ship.pos.map,"x":state.ship.pos.cell.x,"y":state.ship.pos.cell.y,"destination":ship_destination,"daysLeft":state.pendingTicks if state.ship.get("path") else 0,"fuel":state.ship.fuel.cur,"hull":state.ship.hull.cur})
	var screen: Dictionary={"room":room,"log":Templates.events_log(events,state,world),"panels":panels,"actions":[]}
	for initial: Array in [["環顧四周",{"v":"look"}],["存檔",{"v":"save"}],["指令說明",{"v":"help"}]]:
		var added: Dictionary=action.call(initial[0],initial[1])
		if not Result.is_ok(added): return added
		screen.actions.append(added.value)
	if state.get("pendingEncounter"):
		var choices: Dictionary=load("res://game/ops/world/encounter.gd").encounter_options(state,ctx)
		if not Result.is_ok(choices): return choices
		screen["prompt"]={"text":Names.entity_name(state.pendingEncounter.actor,state,world)+"進入接觸範圍。","choices":choices.value}
		for choice: Dictionary in choices.value:
			var added_1: Dictionary=action.call(choice.text,{"v":"choose","choice":choice.n},choice.get("disabled"))
			if not Result.is_ok(added_1): return added_1
			screen.actions.append(added_1.value)
		return Result.success(screen)
	if not state.pendingChoices.is_empty():
		var pending: Dictionary=state.pendingChoices[0]
		var choices: Array=[]
		for i in pending.choices.size():
			var choice: Dictionary=pending.choices[i]
			var allowed:=true
			if choice.get("requires"):
				var scope: Dictionary={}
				for key in ["person","faction"]:
					if pending.has(key): scope[key]=pending[key]
				var valid: Dictionary=load("res://game/ops/content/cond.gd").eval_ops_cond(state,{"world":world,"db":db},choice.requires,scope)
				if not Result.is_ok(valid): return valid
				allowed=valid.value
			var row: Dictionary={"n":i+1,"text":choice.text}
			if allowed:
				var added_2: Dictionary=action.call(choice.text,{"v":"choose","choice":i+1})
				if not Result.is_ok(added_2): return added_2
				screen.actions.append(added_2.value)
			else: row["disabled"]="條件尚未成立"
			choices.append(row)
		screen["prompt"]={"text":pending.text,"choices":choices}
		return Result.success(screen)
	if state.get("pendingBattle"): return Result.success(screen)
	for exit: String in room.exits:
		var destination:=Rooms.describe_room(exit,state,world,db)
		if not Result.is_ok(destination): return destination
		var added_3: Dictionary=action.call("走到"+destination.value.title,{"v":"go","room":exit})
		if not Result.is_ok(added_3): return added_3
		screen.actions.append(added_3.value)
	ids=state.ship.rooms.get(room.id,{}).get("persons",[]).duplicate(); ids.sort()
	for id: String in ids:
		if state.roster.persons.has(id):
			var added_4: Dictionary=action.call("與"+Names.entity_name(id,state,world)+"談話",{"v":"talk","who":id})
			if not Result.is_ok(added_4): return added_4
			screen.actions.append(added_4.value)
	if room.id=="bridge":
		var added_5: Dictionary=action.call("查看世界圖",{"v":"map"})
		if not Result.is_ok(added_5): return added_5
		screen.actions.append(added_5.value)
		var added_6: Dictionary=action.call("查看契約板",{"v":"board"})
		if not Result.is_ok(added_6): return added_6
		screen.actions.append(added_6.value)
		ids=state.contracts.keys(); ids.sort()
		for id: String in ids:
			var contract: Dictionary=state.contracts[id]
			if not contract.status in ["offered","active","stage"]: continue
			var added_7: Dictionary=action.call("查看"+Names.entity_name(id,state,world),{"v":"board","contract":id})
			if not Result.is_ok(added_7): return added_7
			screen.actions.append(added_7.value)
			if contract.status=="offered":
				var path: Dictionary=load("res://game/ops/world/move.gd").shortest_path(state,ctx,state.ship.pos,contract.target.place)
				if not Result.is_ok(path): return path
				var added_8: Dictionary=action.call("承接"+Names.entity_name(id,state,world),{"v":"accept","contract":id},null if path.value!=null else "沒有可抵達目標的航線")
				if not Result.is_ok(added_8): return added_8
				screen.actions.append(added_8.value)
	if room.id=="hangar":
		ids=(state.hangar.bays+state.hangar.dormant).filter(func(id: Variant) -> bool: return id!=null); ids.sort()
		for id: String in ids:
			if state.mechs.has(id) and not screen.actions.any(func(a: Dictionary) -> bool: return a.cmd.v=="look" and a.cmd.get("target")==id):
				var added_9: Dictionary=action.call("查看"+Names.entity_name(id,state,world),{"v":"look","target":id})
				if not Result.is_ok(added_9): return added_9
				screen.actions.append(added_9.value)
	if room.id=="restraint":
		var added:=_restraint(state,world,db,screen,action)
		if not Result.is_ok(added): return added
	var added_10: Dictionary=action.call("航行一天" if state.ship.get("path") else "等待一天",{"v":"wait","days":1})
	if not Result.is_ok(added_10): return added_10
	screen.actions.append(added_10.value)
	return Result.success(screen)

static func _restraint(s: Dictionary,world: Variant,db: Variant,screen: Dictionary,action: Callable) -> Dictionary:
	screen.panels["beasts"]=[]; screen.panels["names"]=[]
	var ids: Array=s.restraint.beasts.keys(); ids.sort()
	for id: String in ids:
		var beast: Dictionary=s.restraint.beasts[id]
		screen.panels.beasts.append({"id":id,"name":Names.entity_name(id,s,world),"kind":beast.kind,"wear":beast.wear,"vitality":beast.vitality})
	var named_ids: Array=s.roster.names.keys(); named_ids.sort()
	for id: String in named_ids:
		for name: Dictionary in s.roster.names[id]:
			var row: Dictionary={"mech":id}; row.merge(name,true); screen.panels.names.append(row)
	for id: String in ids:
		var beast: Dictionary=s.restraint.beasts[id]
		if not s.mechs.has(id): continue
		var frame: Dictionary=db.require_def("frame",s.mechs[id].frame)
		if not Result.is_ok(frame): return frame
		var species: Array=db.all("species").filter(func(sp: Dictionary) -> bool: return sp.capture.frame==frame.value.id)
		var cfg: Variant=world.get_def("beasts","beasts/"+species[0].family) if not species.is_empty() else null
		if beast.kind=="live" and cfg!=null and cfg.sustain.kind=="devour":
			var amount: Variant=cfg.sustain.amount[frame.value.grade]
			var disabled: Variant="本期已投屍" if s.flags.get("devourDue:"+id)==beast.sustainDue else "屍體材料不足" if s.ledger.balances.get(cfg.sustain.stock,0)<amount else null
			var added_11: Dictionary=action.call("投屍給"+Names.entity_name(id,s,world),{"v":"devour","beast":id,"amount":amount},disabled)
			if not Result.is_ok(added_11): return added_11
			screen.actions.append(added_11.value)
		var kind: String="restrain" if beast.kind=="live" else "embalm"
		var added_12: Dictionary=action.call("維護拘束器" if beast.kind=="live" else "防腐",{"v":"queue","job":{"kind":kind,"target":id}},"已排入工時佇列" if s.jobs.any(func(j: Dictionary) -> bool: return j.kind==kind and j.target==id) else null)
		if not Result.is_ok(added_12): return added_12
		screen.actions.append(added_12.value)
	for carcass: Dictionary in s.restraint.carcasses:
		var added_13: Dictionary=action.call("改裝整屍",{"v":"queue","job":{"kind":"mount","target":carcass.id}},"已排入工時佇列" if s.jobs.any(func(j: Dictionary) -> bool: return j.kind=="mount" and j.target==carcass.id) else null)
		if not Result.is_ok(added_13): return added_13
		screen.actions.append(added_13.value)
	return Result.success(null)


static func _collation_21(a: Dictionary,b: Dictionary) -> bool:
	if a.priority < b.priority: return true
	if a.priority > b.priority: return false
	return Collation.default_compare(a.id, b.id) < 0
