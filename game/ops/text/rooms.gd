extends RefCounted
const Result = preload("res://game/core/result.gd")

static func room_definition(id: String,world: Variant) -> Variant:
	return world.get_def("room",id if id.contains("/") else "room/"+id)

static func room_available(id: String,state: Dictionary,world: Variant,db: Variant) -> Dictionary:
	var room: Variant = room_definition(id,world)
	if room == null: return Result.success(false)
	if not room.get("requires"): return Result.success(true)
	return load("res://game/ops/content/cond.gd").eval_ops_cond(state,{"world":world,"db":db},room.requires,{"tags":["mycelium-room"] if state.restraint.get("myceliumRoom",false) else []})

static func describe_room(id: String,state: Dictionary,world: Variant,db: Variant) -> Dictionary:
	var room: Variant = room_definition(id,world)
	var available := room_available(id,state,world,db)
	if not Result.is_ok(available): return available
	if room == null or not available.value: return Result.success({"id":id,"title":"未開放的房間","desc":["門尚未開放。"],"exits":[]})
	var values := {"campaign":state,"ship":state.ship,"restraint":state.restraint,"ledger":state.ledger,"flags":state.flags,"calendar":state.clock}
	var desc: Array = room.base.duplicate()
	for phrase: Dictionary in room.phrases:
		var valid: Dictionary = load("res://game/ops/content/cond.gd").eval_ops_cond(state,{"world":world,"db":db},phrase.when)
		if not Result.is_ok(valid): return valid
		if valid.value: desc.append(phrase.text)
	for i in desc.size(): desc[i] = load("res://game/ops/text/templates.gd").interpolate(desc[i],values)
	var exits: Array = []
	for exit: String in room.exits:
		var opened := room_available(exit,state,world,db)
		if not Result.is_ok(opened): return opened
		if opened.value: exits.append(room_definition(exit,world).id.split("/")[-1])
	return Result.success({"id":room.id.split("/")[-1],"title":room.title,"desc":desc,"exits":exits})

static func current_room(state: Dictionary) -> String:
	return state.get("text",{}).get("room","bridge")
