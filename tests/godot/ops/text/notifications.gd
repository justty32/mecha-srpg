extends RefCounted
const Templates=preload("res://game/ops/text/templates.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Clone=preload("res://game/core/clone_state.gd")

static func _event(type: String,seq: int,payload: Variant=null,day: int=1) -> Dictionary:
	return {"seq":seq,"day":day,"type":type,"payload":{} if payload==null else payload}

static func _custom(world: Variant,entries: Dictionary,event: Variant=null) -> Dictionary:
	var copied_templates:=Clone.clone_value(world.all("templates"))
	if not copied_templates.ok: return copied_templates
	var templates: Array=copied_templates.value
	for definition: Dictionary in templates:
		if definition.id=="base:templates/default": definition.entries.merge(entries,true)
	var table: Dictionary={}
	for definition: Dictionary in templates: table[definition.id]=definition
	var tables: Dictionary={"templates":table}
	if event!=null: tables["event"]={event.id:event}
	return load("res://game/ops/content/worlddb.gd").create_world_db(world.packs,tables)

static func run(t: Variant,state: Dictionary,world: Variant) -> bool:
	var types: Array=["WagePaid","ActorSpawned","ActorSpawned","DayStart","ActorSpawned","ActorSpawned","ActorSpawned"]
	var events: Array=[]
	for i in types.size(): events.append(_event(types[i],i,{},2 if i==6 else 1))
	var copied_before:=Clone.clone_value(events)
	t.ok(copied_before.ok,"notification source event graph snapshot")
	if not copied_before.ok: return true
	var before: Array=copied_before.value
	var rows: Array=Templates.events_log(events,state,world)
	Compare.compare(t,rows,[Templates.event_log(events[0],state,world),{"day":1,"text":"天網收到 2 則行動訊號。","kind":"info"},Templates.event_log(events[3],state,world),{"day":1,"text":"天網收到 2 則行動訊號。","kind":"info"},Templates.event_log(events[6],state,world)],"continuous same-day only aggregation")
	Compare.compare(t,Templates.events_log(events,state,world,3),rows.slice(-3),"aggregate before row limit")
	t.eq(Templates.events_log(events,state,world,0),[],"zero log limit")
	Compare.compare(t,events,before,"history untouched by summary")
	var flood: Array=[]
	for i in 250: flood.append(_event("ActorSpawned",i+1))
	Compare.compare(t,Templates.events_log([events[0]]+flood,state,world,2),[rows[0],{"day":1,"text":"天網收到 250 則行動訊號。","kind":"info"}],"large background flood summaries")
	types=["EventOffered","EncounterOffered","ContractContested","Arrived","Plundered","LostMech","MechSeized","WageOwed","DebtArrears","TravelBlocked","BattleResolved","ContractOffered","ContractOffered"]
	var important: Array=[]
	for i in types.size(): important.append(_event(types[i],i))
	flood=[]
	for i in 250: flood.append(_event(["ActorSpawned","Sighted","ActorDespawned","WorldAction"][i%4],i+types.size()))
	events=important+flood
	for filter: String in ["important","contracts","money","crew","world","all"]:
		t.ok(not Templates.filter_log_events(events,state,filter,world).any(func(e: Dictionary) -> bool: return e.seq>=types.size()),"map routine excluded from "+filter)
	Compare.compare(t,Templates.filter_log_events(events,state,"important",world),important,"important alerts survive map flood")
	t.eq(Templates.events_log(Templates.filter_log_events(events,state,"important",world),state,world,200).size(),types.size()-1,"filter then presentation limit")
	t.eq(Templates.filter_log_events(events,state,"money",world).map(func(e: Dictionary) -> String: return e.type),["Plundered","MechSeized","WageOwed","DebtArrears"],"money classification")
	t.eq(Templates.filter_log_events(events,state,"contracts",world).map(func(e: Dictionary) -> String: return e.type),["ContractContested","ContractOffered","ContractOffered"],"contract classification")
	var built: Dictionary=_custom(world,{"WorldNewDanger":{"kind":"warn","text":"新危機。"},"WorldNewInfo":{"kind":"info","text":"一般消息。"}})
	t.ok(built.ok,"notification custom WorldDB factory")
	if not built.ok: return true
	var custom: RefCounted=built.value
	events=[_event("ContractAccepted",0,{"contract":"taken"}),_event("ContractExpired",1,{"contract":"taken"}),_event("ContractExpired",2,{"contract":"offered"}),_event("WagePaid",3),_event("WorldNewDanger",4),_event("WarDeclared",5,{"a":"distant","b":"other"}),_event("OperationFailed",6,{"player":1}),_event("WorldNewInfo",7),_event("Posted",8),_event("WagePaid",9,{"person":"person-1"})]
	for pair: Array in [["important",[0,1,4,6,9]],["contracts",[0,1,2]],["money",[3,9]],["world",[5,6]],["all",[0,1,2,3,4,5,6,7,9]]]:
		t.eq(Templates.filter_log_events(events,state,pair[0],custom).map(func(e: Dictionary) -> Variant: return e.seq),pair[1],"unknown/routine classification "+pair[0])
	var definition: Dictionary={"id":"base:event/recap-test","text":"終端傳來債主的聲音。","choices":[{"text":"確認欠款。","effects":[],"next":"base:event/secret-next","requires":{"tag":"secret-requirement"}}]}
	built=_custom(world,{},definition)
	t.ok(built.ok,"notification story WorldDB factory")
	if not built.ok: return true
	custom=built.value
	var payload: Dictionary={"event":definition.id,"choice":1}
	var offered: Dictionary=_event("EventOffered",0,payload,0)
	var chosen: Dictionary=_event("Chosen",1,payload,0)
	var waiting: Dictionary=_event("EventOffered",2,payload,0)
	events=[offered,chosen,waiting]
	Compare.compare(t,Templates.filter_log_events(events,state,"important",custom),[chosen,waiting],"answered story shows only chosen and pending")
	Compare.compare(t,Templates.filter_log_events(events,state,"all",custom),events,"all story keeps history")
	t.eq(Templates.events_log(events,state,custom).map(func(row: Dictionary) -> String: return row.text),[definition.text,"你選擇：確認欠款。",definition.text],"revealed story exact text")
	t.ok(not str(Templates.events_log(events,state,custom)).contains("secret"),"story does not reveal future or condition")
	var repeated: Array=[offered,chosen,_event("EventOffered",2,payload,0),_event("Chosen",3,payload,0)]
	t.eq(Templates.filter_log_events(repeated,state,"important",custom).map(func(e: Dictionary) -> Variant: return e.seq),[1,3],"sequential repeated story pairing")
	var ambiguous: Array=[offered,_event("EventOffered",1,payload,0),_event("Chosen",2,payload,0)]
	Compare.compare(t,Templates.filter_log_events(ambiguous,state,"important",custom),ambiguous,"simultaneous ambiguous offers retained")
	for bad: Dictionary in [{"choice":1},{"event":"event/missing","choice":1},{"event":definition.id,"choice":0},{"event":definition.id,"choice":1.5},{"event":definition.id,"choice":2},{"event":definition.id,"choice":"1"}]:
		var invalid: Array=[offered,_event("Chosen",1,bad,0)]
		Compare.compare(t,Templates.filter_log_events(invalid,state,"important",custom),invalid,"invalid old answer does not pair")
		t.eq(Templates.event_log(invalid[1],state,custom).text,"你做了決定，船上的人照做。","invalid answer fallback text")
	var uncertain: Array=[offered,_event("Chosen",1,{"choice":1},0),_event("Chosen",2,payload,0)]
	Compare.compare(t,Templates.filter_log_events(uncertain,state,"important",custom),uncertain,"missing ID clears uncertain pairing")
	built=_custom(world,{"EventOffered":{"text":"自訂提示。","kind":"info"},"Chosen":{"text":"自訂選擇。","kind":"info"}},definition)
	t.ok(built.ok,"notification override WorldDB factory")
	if not built.ok: return true
	custom=built.value
	Compare.compare(t,Templates.filter_log_events([offered,chosen],state,"important",custom),[offered,chosen],"custom templates do not pair away")
	t.eq(Templates.events_log([offered,chosen],state,custom).map(func(row: Dictionary) -> String: return row.text),["自訂提示。","自訂選擇。"],"custom story exact text")
	return true
