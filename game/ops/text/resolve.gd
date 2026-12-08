extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result=preload("res://game/core/result.gd")
const Names=preload("res://game/ops/text/names.gd")

static func _add(out: Array,id: String,state: Dictionary,world: Variant,extra: Array=[]) -> void:
	out.append({"id":id,"names":[id,RegEx.create_from_string("^[^:]+:").sub(id,""),id.split("/")[-1],Names.entity_name(id,state,world)]+extra})

static func candidates(domain: String,state: Dictionary,world: Variant) -> Dictionary:
	var out: Array=[]
	if domain in ["room","all"]:
		for d: Dictionary in world.all("room"): _add(out,d.id.split("/")[-1],state,world,[d.id,d.title,"room/"+d.id.split("/")[-1]])
	if domain in ["actor","all"]:
		var ids: Array=state.actors.keys(); Collation.stable_sort(ids, _collation_19.bind(state))
		for id: String in ids: _add(out,id,state,world)
	for kind in ["person","mech","contract"]:
		if not domain in [kind,"all"]: continue
		var values: Dictionary=state.roster.persons if kind=="person" else state.mechs if kind=="mech" else state.contracts
		var ids: Array=values.keys(); ids.sort()
		for id: String in ids:
			var extra: Array=[]
			if kind=="person": extra=[values[id].def]
			elif kind=="mech": extra=[values[id].frame.split("/")[-1]]
			else:
				var place: Variant=load("res://game/ops/world/places.gd").place_def(state,{"world":world},values[id].target.place)
				extra=[values[id].template.split("/")[-1],place.name if place!=null else ""]
			_add(out,id,state,world,extra)
	if domain in ["place","all"]:
		for d: Dictionary in load("res://game/ops/world/places.gd").all_places(state,{"world":world}): _add(out,d.id,state,world,[d.name])
	if domain in ["job","all"]:
		for job: Dictionary in state.jobs: _add(out,job.id,state,world)
	var ctx: Variant=Names.text_context(world)
	if domain in ["candidate","all"]:
		var crew: Variant=load("res://game/ops/crew/shared.gd").peek_crew(state)
		for c: Dictionary in (crew.get("candidates",{}) if crew!=null else {}).values():
			var definition: Variant=ctx.db.get_def("person",c.person.def) if ctx!=null else null
			_add(out,c.id,state,world,[definition.name if definition!=null else "應徵者"])
	if domain in ["market","all"]:
		for d: Dictionary in world.all("market"):
			var place: Variant=load("res://game/ops/world/places.gd").place_def(state,{"world":world},d.place)
			_add(out,d.id,state,world,[place.name if place!=null else ""])
	if domain in ["research","all"]:
		for d: Dictionary in world.all("research"): _add(out,d.id,state,world,[d.name])
	if domain in ["item","all"]:
		for item: Dictionary in state.inventory.components: _add(out,item.id,state,world,[item.def])
		if ctx!=null:
			for market: Dictionary in world.all("market"):
				var listings: Dictionary=load("res://game/ops/world/market.gd").market_listings(state,ctx,market)
				if not Result.is_ok(listings): return listings
				for listing: Dictionary in listings.value: _add(out,listing.item.def,state,world)
	return Result.success(out)

static func resolve(word: String,domain: String,state: Dictionary,world: Variant) -> Dictionary:
	var found:=candidates(domain,state,world)
	if not Result.is_ok(found): return found
	var entries: Array=found.value
	for c: Dictionary in entries:
		if c.id==word: return Result.success(c.id)
	var matches: Array=entries.filter(func(c: Dictionary) -> bool: return word in c.names)
	if matches.is_empty(): matches=entries.filter(func(c: Dictionary) -> bool: return c.names.any(func(n: String) -> bool: return n.begins_with(word)))
	var unique: Dictionary={}
	for c: Dictionary in matches: unique[c.id]=c
	matches=unique.values(); Collation.stable_sort(matches, _collation_20)
	if matches.size()==1: return Result.success(matches[0].id)
	if matches.size()>1:
		return {"ok":false,"error":"你是指："+"、".join(matches.map(func(c: Dictionary) -> String: return "%s（%s）"%[Names.entity_name(c.id,state,world),c.id])),"candidates":matches.slice(0,8).map(func(c: Dictionary) -> String: return c.id)}
	if domain=="actor" or domain in ["candidate","item"] and RegEx.create_from_string("^(?:[\\w-]+:[\\w-]+/|[\\w-]+/|[\\w]+-\\d|stock:)[\\w./:-]*$").search(word)!=null: return Result.success(word)
	unique.clear()
	for c: Dictionary in entries: unique[c.id]=c
	return {"ok":false,"error":"找不到%s。"%word,"candidates":unique.values().slice(0,8).map(func(c: Dictionary) -> String: return "%s（%s）"%[Names.entity_name(c.id,state,world),c.id])}


static func _collation_20(a: Dictionary,b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0


static func _collation_19(a: String, b: String, state: Dictionary) -> bool:
	return Collation.default_compare(state.actors[a].id, state.actors[b].id) < 0
