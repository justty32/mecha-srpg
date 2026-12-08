extends RefCounted
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Files=preload("res://game/platform/content_files.gd")
const Parse=preload("res://game/ops/text/parse.gd")
const Format=preload("res://game/ops/text/format.gd")
const Names=preload("res://game/ops/text/names.gd")
const Rooms=preload("res://game/ops/text/rooms.gd")
const Templates=preload("res://game/ops/text/templates.gd")
const Render=preload("res://game/ops/text/render.gd")
const Clone=preload("res://game/core/clone_state.gd")

static func run(t: Variant) -> bool:
	var manifest: Dictionary=Compare.read_json("res://tests/godot/oracles/ops/integration/text/manifest.json")
	t.ok(manifest.ok,"text source manifest exists")
	if not manifest.ok: return true
	t.eq(manifest.value.get("complete"),true,"text manifest complete")
	t.eq(manifest.value.get("codecVersion"),"ops-oracle-value/2","text lossless value codec")
	t.eq(manifest.value.get("outputs",[]).map(func(out: Dictionary) -> String: return out.name),["fixture","screens","events"],"text exact three source artifacts")
	var fixture: Dictionary=Compare.read_json("res://tests/godot/oracles/ops/integration/text/fixture.json")
	t.ok(fixture.ok,"text oracle fixture exists")
	if not fixture.ok: return true
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"text oracle real base load")
	if not loaded.errors.is_empty(): return true
	var state: Dictionary=fixture.value.state
	t.eq(fixture.value.parse.size(),77,"text exact source parse case count")
	t.eq(fixture.value.format.size(),39,"text exact source format case count")
	t.eq(fixture.value.names.size(),12,"text exact source name case count")
	t.eq(fixture.value.rooms.size(),loaded.world.all("room").size(),"text all room vectors")
	var copied:=Clone.clone_value(state)
	t.ok(copied.ok,"text full graph before snapshot")
	if not copied.ok: return true
	var before: Dictionary=copied.value
	Names.register_text_db(loaded.world,loaded.db)
	for entry: Dictionary in fixture.value.parse: Compare.compare(t,Parse.parse(entry.line,state,loaded.world),entry.expected,"parse source "+entry.line)
	for entry: Dictionary in fixture.value.format:
		var formatted:=Format.format_command(entry.command,state,loaded.world)
		t.ok(formatted.ok,"format source success")
		if formatted.ok: t.eq(formatted.value,entry.expected,"format source exact string "+entry.command.v)
	for entry: Dictionary in fixture.value.names: t.eq(Names.entity_name(entry.id,state,loaded.world),entry.expected,"name source "+entry.id)
	for entry: Dictionary in fixture.value.rooms:
		Compare.compare(t,Rooms.room_available(entry.id,state,loaded.world,loaded.db),{"ok":true,"value":entry.available},"room available "+entry.id)
		Compare.compare(t,Rooms.describe_room(entry.id,state,loaded.world,loaded.db),{"ok":true,"value":entry.expected},"room description "+entry.id)
	var screens:=Compare.read_json("res://tests/godot/oracles/ops/integration/text/screens.json")
	t.ok(screens.ok,"screen oracles exist")
	if screens.ok:
		for kind: String in ["default","map","hangar","restraint"]:
			var screen_state:=Clone.clone_value(state)
			t.ok(screen_state.ok,"text screen full graph fixture "+kind)
			if not screen_state.ok: continue
			var s: Dictionary=screen_state.value
			if kind in ["hangar","restraint"]: s.text["room"]=kind
			var output:=Render.render(s,[],loaded.world,loaded.db,kind=="map")
			t.ok(output.ok,"render source success "+kind)
			if output.ok: Compare.compare(t,output.value,screens.value[kind],"complete screen "+kind)
	var event_data:=Compare.read_json("res://tests/godot/oracles/ops/integration/text/events.json")
	t.ok(event_data.ok,"event oracles exist")
	if event_data.ok:
		var data: Dictionary=event_data.value
		for i in data.events.size(): Compare.compare(t,Templates.event_log(data.events[i],state,loaded.world),data.rows[i],"event source "+data.events[i].type)
		Compare.compare(t,Templates.events_log(data.events,state,loaded.world),data.combined,"complete combined events")
		for filter: String in data.filters: Compare.compare(t,Templates.filter_log_events(data.events,state,filter,loaded.world),data.filters[filter],"complete filter "+filter)
	Compare.compare(t,state,before,"text oracle input purity")
	if load("res://tests/godot/ops/text/notifications.gd").run(t,state,loaded.world)!=true: return false
	return true
