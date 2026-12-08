extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/content/loader.gd")
const Result = preload("res://game/core/result.gd")
const Session = preload("res://game/sim/session.gd")

const SESSIONS := 12


static func run(t: Variant) -> bool:
	var exercise := _exercise(t)
	if not Result.is_ok(exercise):
		t.eq(exercise.get("error"), "", "session lifecycle exercise")
		return false
	var references: Dictionary = exercise.value
	var released := true
	for key in references:
		var alive := 0
		for reference: WeakRef in references[key]:
			if reference.get_ref() != null:
				alive += 1
		t.eq(alive, 0, "released %s after owning scope ends" % key)
		released = released and alive == 0
	print("SIM_LIFECYCLE sessions=", SESSIONS, " released=", released)
	return released


static func _exercise(t: Variant) -> Dictionary:
	var schema := Files.read_schema_defs()
	var pack := Files.read_pack_dir("content/base")
	var reading_errors: Array = schema.errors + pack.errors
	if not reading_errors.is_empty():
		return Result.failure(str(reading_errors))
	var loaded := Loader.load_packs([pack], schema.defs)
	if not loaded.errors.is_empty():
		return Result.failure(str(loaded.errors))
	var db: Variant = loaded.db
	var references := {"db": [weakref(db)], "session": [], "query": [], "observers": []}
	var setup := {"id": "release-sim-session", "map": {"width": 2, "height": 2, "fill": "terrain/plain", "exits": []},
		"units": [{"id": "p", "owner": "player", "frame": "frame/hound-mk2", "crew": "remote", "pos": {"x": 0, "y": 0}},
			{"id": "e", "owner": "enemy", "frame": "frame/hound-mk2", "crew": "remote", "pos": {"x": 0, "y": 1}}],
		"objectives": [], "maxRounds": 2}
	var sim := {"setup": setup, "slotProfiles": {}, "unitPolicies": {}}
	for index in range(SESSIONS):
		var created := Session.create_session({"db": db, "sim": sim, "seed": index, "human": ["player", "enemy"]})
		if not Result.is_ok(created):
			return created
		var session: Variant = created.value
		references.session.append(weakref(session))
		references.query.append(weakref(session.rules_query))
		references.observers.append(weakref(session._observers))
		var unsubscribe: Variant = session.track_knowledge("player")
		if not unsubscribe is Callable:
			return Result.failure("knowledge subscription not created: " + str(unsubscribe))
		var actor: Variant = session.current_actor()
		if not actor is String:
			return Result.failure("manual actor not found: " + str(actor))
		var reply: Dictionary = session.submit({"kind": "end", "actor": actor})
		if not reply.ok:
			return Result.failure("manual command rejected: " + str(reply))
		if index % 2 == 0:
			unsubscribe.call()
		t.ok(session.state.knowledge.has("player"), "session %d installed knowledge tracker" % index)
	return Result.success(references)
