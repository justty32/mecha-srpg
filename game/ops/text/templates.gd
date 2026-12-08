extends RefCounted
const Names = preload("res://game/ops/text/names.gd")
const Filters = preload("res://game/ops/text/template_filters.gd")
const OPS_LOG_FILTERS: Array = [{"id":"important","label":"重點"},{"id":"contracts","label":"契約"},{"id":"money","label":"帳務"},{"id":"crew","label":"船員與機體"},{"id":"world","label":"世界消息"},{"id":"all","label":"全部記錄"}]
const BACKGROUND: Dictionary = {"ActorSpawned":"天網收到 %d 則行動訊號。","Sighted":"瞭望員回報 %d 則附近隊伍目擊情報，可到世界圖查看。","WorldAction":"天網收到 %d 則勢力動向。","ContractOffered":"艦橋收到 %d 份新契約，可到「契約」頁籤查看地點、報酬與期限。"}

static func interpolate(template: String,values: Dictionary) -> String:
	var pattern := RegEx.create_from_string("\\{([\\w.-]+)\\}")
	var out := ""
	var offset := 0
	for found: RegExMatch in pattern.search_all(template):
		out += template.substr(offset,found.get_start()-offset)
		var value: Variant = values
		for key: String in found.get_string(1).split("."):
			if key in ["__proto__","prototype","constructor"]:
				value = null
				break
			if value is Dictionary and value.has(key): value=value[key]
			elif value is Array and key.is_valid_int() and str(int(key))==key and int(key)>=0 and int(key)<value.size(): value=value[int(key)]
			else:
				value=null
				break
		if value is Dictionary and value.has("name"): value = value.name
		if value is bool: out += "true" if value else "false"
		elif value is int or value is float: out += preload("res://game/ops/text/format.gd").number_string(value)
		elif value is String: out += value
		offset = found.get_end()
	return out + template.substr(offset)

static func template_entries(world: Variant) -> Dictionary:
	var entries := {}
	for pack: Dictionary in world.packs:
		for definition: Dictionary in world.all("templates"):
			if definition.id.begins_with(pack.id+":"): entries.merge(definition.entries,true)
	return entries

static func event_log(event: Dictionary,state: Dictionary,world: Variant) -> Dictionary:
	var template: Variant = template_entries(world).get(event.type)
	var values: Dictionary = event.payload.duplicate()
	values["day"] = event.day
	for key: String in values:
		if values[key] is int or values[key] is float: values[key] = preload("res://game/core/number_text.gd").number(preload("res://game/ops/text/fixed_number.gd").fixed(float(values[key]),1))
	for key: String in event.payload:
		if event.payload[key] is String: values[key] = {"id":event.payload[key],"name":Names.entity_name(event.payload[key],state,world)}
	if event.type=="Named" and event.payload.get("mech") is String:
		var names: Array = state.roster.names.get(event.payload.mech,[])
		var index: Variant = event.payload.get("index")
		if not (index is int or index is float): index = null
		values["name"] = names[-1].name if index==null and not names.is_empty() else names[int(index)].name if index!=null and index>=0 and index<names.size() else null
	if template != null:
		for found: RegExMatch in RegEx.create_from_string("\\{([\\w.-]+)\\}").search_all(template.text):
			var key: String = found.get_string(1).split(".")[0]
			if not values.has(key) or (values[key] is String and values[key]==""): values[key] = {"name":{"person":"船員","node":"當地","mech":"機甲","to":"目的地","from":"原地","amount":"未記錄","days":"若干"}.get(key,"未記錄")}
	var revealed: Variant = world.get_def("event",event.payload.event) if event.payload.get("event") is String else null
	if event.type=="EventOffered" and template!=null and template.text=="有件事等你拍板。" and revealed!=null: return {"day":event.day,"text":revealed.text,"kind":template.kind}
	if event.type=="Chosen" and template!=null and template.text=="你做了決定，船上的人照做。" and revealed!=null and _positive_integer(event.payload.get("choice")):
		var index: int = int(event.payload.choice)-1
		if index<revealed.choices.size(): return {"day":event.day,"text":"你選擇："+revealed.choices[index].text,"kind":template.kind}
	return {"day":event.day,"text":interpolate(template.text,values) if template!=null else "天網收到一則新動態。","kind":template.kind if template!=null else "info"}

static func _positive_integer(value: Variant) -> bool:
	return preload("res://game/core/number_text.gd").is_safe_integer(value) and value>=1

static func events_log(events: Array,state: Dictionary,world: Variant,limit: float=INF) -> Array:
	var rows: Array = []
	var end: int = events.size()-1
	while end>=0 and rows.size()<limit:
		var event: Dictionary = events[end]
		var start := end
		if BACKGROUND.has(event.type):
			while start>0 and events[start-1].type==event.type and events[start-1].day==event.day: start-=1
		var count := end-start+1
		rows.append({"day":event.day,"text":BACKGROUND[event.type]%count,"kind":"info"} if count>1 else event_log(event,state,world))
		end=start-1
	rows.reverse()
	return rows

static func filter_log_events(events: Array,state: Dictionary,filter: String,world: Variant) -> Array:
	var entries := template_entries(world)
	var answered := {}
	if filter=="important" and entries.get("EventOffered",{}).get("text")=="有件事等你拍板。" and entries.get("Chosen",{}).get("text")=="你做了決定，船上的人照做。":
		var pending := {}
		for i in events.size():
			var event: Dictionary = events[i]
			if not event.type in ["EventOffered","Chosen"]: continue
			var definition: Variant = world.get_def("event",event.payload.event) if event.payload.get("event") is String else null
			if definition==null:
				if event.type=="Chosen": pending.clear()
				continue
			if event.type=="EventOffered":
				if not pending.has(definition.id): pending[definition.id]=[]
				pending[definition.id].append(i)
			elif _positive_integer(event.payload.get("choice")) and event.payload.choice<=definition.choices.size():
				if pending.get(definition.id,[]).size()==1:
					answered[pending[definition.id][0]]=true
					pending.erase(definition.id)
			else: pending.erase(definition.id)
	var player_events: Array = load("res://game/ops/state/events.gd").EVENT_TYPES.duplicate()
	player_events.append_array(["Sailed","Arrived","EncounterOffered","Intercepted","Evaded","Plundered","TravelBlocked","ContractContested","Assigned","JoinSettled","OrderViolated","Betrayed","AllySupplied","MechLoaned","MechReturned","MechLost","ShellSeized","ProxyExposed","ReputationChanged","WanchaoGateOffered","WanchaoGateDeclined","WanchaoWallResult"])
	var reasons: Array = state.ledger.entries.map(func(e: Dictionary) -> Variant: return e.reason)
	var accepted: Array = events.filter(func(e: Dictionary) -> bool: return e.type=="ContractAccepted").map(func(e: Dictionary) -> Variant: return e.payload.contract)
	var out: Array=[]
	for i in events.size():
		var event: Dictionary=events[i]
		var type: String=event.type
		if answered.has(i) or type in Filters.MAP_ONLY_EVENTS or type=="Posted": continue
		var keep := false
		match filter:
			"all": keep=true
			"contracts": keep=type.begins_with("Contract") or type in ["JoinSettled","OrderViolated","Betrayed","AllySupplied","MechLoaned","MechReturned","MechLost"]
			"money": keep=type in Filters.MONEY_EVENTS or type in reasons
			"crew": keep=type in Filters.CREW_EVENTS or type in ["BattleResolved","MechSeized","MechLoaned","MechReturned","MechLost"]
			"world": keep=type in Filters.WORLD_EVENTS or type.begins_with("Wanchao")
			_:
				if type=="ContractExpired": keep=event.payload.get("contract") in accepted
				elif type=="WagePaid" and event.payload.get("person") is String: keep=true
				elif type in Filters.ROUTINE_EVENTS: keep=false
				elif type in Filters.WORLD_EVENTS:
					keep=event.payload.get("player")==1 or event.payload.get("actor")=="player"
					for value: Variant in event.payload.values():
						if value is String and (state.roster.persons.has(value) or state.mechs.has(value) or value in accepted or state.contracts.has(value) and not state.contracts[value].status in ["offered","expired"]): keep=true
				elif type in player_events or type in Filters.CREW_EVENTS or type in Filters.MONEY_EVENTS or type in reasons: keep=true
				else: keep=entries.get(type,{}).get("kind") in ["warn","blood"]
		if keep: out.append(event)
	return out
