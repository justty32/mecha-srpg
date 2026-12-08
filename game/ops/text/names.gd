extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Tokens=preload("res://game/ops/text/tokenize.gd")

static var _databases: Dictionary = {}
const LABELS: Dictionary = {
  "clear": "清剿", "seal": "封印", "reclaim": "收復", "escort": "護送", "scout": "偵察", "rival": "處理同業", "survey": "奪回遺物", "defend": "守城", "smuggle": "走私", "join": "參戰",
  "repair": "修理", "rebuild": "重建", "research": "研究", "graft": "嫁接", "incubate": "培育", "install": "安裝", "mod": "改裝", "restrain": "拘束維護", "mount": "整屍改裝", "embalm": "防腐", "prune": "修剪",
  "opening": "開口", "anchored": "坐錨", "sealing": "封印中", "unanchored": "拔錨", "receding": "退潮", "sealed": "封印", "closed": "閉合",
  "insect": "蟲族", "beast": "獸族", "alien": "異形", "mycelium": "菌絲",
  "cash": "幣", "debt": "船債", "stock:flesh": "屍料", "stock:fuel": "燃料", "stock:scrap": "廢鐵", "stock:chitin": "甲殼", "stock:core-C": "丙級魂核", "stock:core-S": "特級魂核", "stock:crystal": "裂晶", "stock:ammo": "彈藥", "stock:inventory": "實物庫存",
  "hostile": "敵對", "cold": "冷淡", "neutral": "中立", "friendly": "友好", "allied": "同盟", "war": "交戰",
  "muster": "集結", "march": "行軍", "engage": "交火", "resolve": "結算", "aftermath": "善後", "aborted": "中止", "failed": "失敗", "done": "完成",
  "player": "我方", "enemy": "敵方", "ally": "盟軍", "none": "無", "world": "世界", "full": "全額補給", "field": "野戰補給", "arsenal": "軍械補給",
}

static func register_text_db(world: Variant, db: Variant) -> void:
	_databases[world.get_instance_id()] = {"world":weakref(world),"db":weakref(db)}

static func text_context(world: Variant) -> Variant:
	if world == null: return null
	var entry: Variant = _databases.get(world.get_instance_id())
	if entry == null or entry.world.get_ref() == null or entry.db.get_ref() == null: return null
	return {"world":world,"db":entry.db.get_ref(),"emit":func(_type: String,_payload: Dictionary={}) -> Dictionary: return {"ok":false,"error":"文字查詢不可寫入事件"}}

static func _latest(names: Array, kind: String) -> Variant:
	for i in range(names.size()-1,-1,-1):
		if names[i].kind == kind: return names[i].name
	return null

static func _named(definition: Variant,field: String="name") -> Variant:
	return definition.get(field) if definition != null else null

static func entity_name(id: String,state: Dictionary,world: Variant) -> String:
	var names: Array = state.roster.names.get(id,[])
	var nickname: Variant = _latest(names,"nickname")
	var epithet: Variant = _latest(names,"epithet")
	var named: Variant = state.get("text",{}).get("names",{}).get(id)
	if named == null:
		if nickname: named = (str(epithet)+"・" if epithet else "") + nickname
		else:
			for kind in ["title","registry"]:
				named = _latest(names,kind)
				if named != null: break
			if named == null and not names.is_empty(): named = names[-1].name
	if named != null and not Tokens.trim_string(str(named)).is_empty(): return named
	if LABELS.has(id): return LABELS[id]
	var ctx: Variant = text_context(world)
	var db: Variant = ctx.db if ctx != null else null
	var person: Variant = state.roster.persons.get(id)
	if person != null:
		var title: Variant = _named(db.get_def("person",person.def)) if db != null else null
		return title if title != null else "船員"
	var mech: Variant = state.mechs.get(id)
	if mech != null:
		var siblings: Array = state.mechs.values().filter(func(m: Dictionary) -> bool: return m.frame == mech.frame)
		Collation.stable_sort(siblings, _collation_18)
		var index := 0
		for i in siblings.size():
			if siblings[i].id == id: index = i+1
		return "%s %d 號" % [entity_name(mech.frame,state,world),index]
	var actor: Variant = state.actors.get(id)
	if actor != null:
		var kinds := {"force":"作戰部隊","patrol":"巡邏隊","caravan":"商隊","swarm":"裂獸群","band":"獵團"}
		var title: Variant = _named(world.get_def("actor",actor.get("def","actor/"+actor.kind)))
		return "%s %s" % [title if title != null else kinds[actor.kind],str(actor.id).replace("-","/").split("/")[-1]]
	var rift: Variant = state.rifts.get(id)
	if rift != null:
		var site: Variant = state.places.get(rift.site,{}).get("dyn")
		if site != null: return site.name
		var definition: Variant = world.get_def("rift",rift.family)
		var family: String = definition.family if definition != null else rift.family
		return "%s的%s裂縫" % [entity_name(rift.site,state,world),LABELS.get(family,"異界")]
	var contract: Variant = state.contracts.get(id)
	if contract != null:
		var template: Variant = world.get_def("contract",contract.template)
		return template.name if template != null and template.has("name") else "%s：%s" % [LABELS.get(template.get("kind","") if template != null else "","委託"),entity_name(contract.target.place,state,world)]
	for job: Dictionary in state.jobs:
		if job.id == id: return "%s：%s" % [LABELS.get(job.kind,"工作"),"指定對象" if job.target==id else entity_name(job.target,state,world)]
	var faction: Variant = world.get_def("faction-ops",id)
	if faction != null:
		var title: Variant = _named(db.get_def("faction",faction.faction)) if db != null else null
		return title if title != null else "委託勢力"
	var model: Variant = world.get_def("model",id)
	if model != null:
		var title: Variant = _named(db.get_def("frame",model.frame)) if db != null else null
		return title if title != null else "%s %s 型" % [entity_name(model.lineage,state,world),model.mark]
	if state.get("operations",{}).has(id): return entity_name(state.operations[id].def,state,world)
	var place: Variant = load("res://game/ops/world/places.gd").place_def(state,{"world":world},id)
	if place != null: return place.name
	for kind in ["map","room","research","background","model","lineage","operation","market","contract"]:
		var definition: Variant = world.get_def(kind,id)
		if definition == null: continue
		if definition.get("name") is String and not Tokens.trim_string(definition.name).is_empty(): return definition.name
		if definition.get("title") is String: return definition.title
		if kind == "market" and definition.has("place"): return entity_name(definition.place,state,world)+"市場"
		if kind == "contract" and definition.has("kind"): return LABELS.get(definition.kind,"委託")+"契約"
	if db != null:
		for kind in ["person","frame","component","faction","species","monster"]:
			var definition: Variant = db.get_def(kind,id)
			if definition != null and definition.get("name"): return definition.name
	if RegEx.create_from_string("\\p{Han}").search(id) != null:
		var title := Tokens.trim_string(id.replace("/","・"))
		return title if not title.is_empty() else "未具名對象"
	var stripped := RegEx.create_from_string("^[^:]+:").sub(id,"")
	var kind: String = stripped.replace("-","/").split("/")[0]
	var short := {"person":"船員","candidate":"應徵者","mech":"機甲","frame":"機型","faction":"勢力","place":"地點","rift":"裂縫","contract":"契約","job":"工作","model":"機型","operation":"作戰","lineage":"血統","treaty":"條約","action":"勢力行動","component":"部件"}
	var number := RegEx.create_from_string("\\d+$").search(id)
	return ("庫存" if id.begins_with("stock:") else short.get(kind,"未具名對象")) + (" "+number.get_string()+" 號" if number != null else "")


static func _collation_18(a: Dictionary,b: Dictionary) -> bool:
	return Collation.en_numeric_compare(a.id,b.id)<0
