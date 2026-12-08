extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const ContentDB = preload("res://game/content/content_db.gd")
const Graph = preload("res://game/content/content_graph.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")


static func run(t: RefCounted) -> bool:
	var started := Time.get_ticks_usec()
	var loaded := Files.load_content_dirs(["content/base"])
	var load_us := Time.get_ticks_usec() - started
	t.eq(loaded.errors, [], "clone benchmark base content")
	if not loaded.errors.is_empty() or loaded.db == null:
		return false
	var db: ContentDB = loaded.db
	var source: Dictionary = db._data

	started = Time.get_ticks_usec()
	var cycle := Graph._has_cycle(source, [], {})
	var cycle_us := Time.get_ticks_usec() - started
	t.ok(not cycle, "clone benchmark acyclic source")
	if cycle:
		return false

	started = Time.get_ticks_usec()
	var errors := Clone._validate(source, [], {}, "$")
	var validate_us := Time.get_ticks_usec() - started
	t.eq(errors, "", "clone benchmark pure graph")
	if not errors.is_empty():
		return false

	started = Time.get_ticks_usec()
	var copy: Dictionary = Clone._clone(source, [], [], {})
	var copy_us := Time.get_ticks_usec() - started
	t.ok(not copy.is_read_only() and not is_same(copy.defs, source.defs), "clone benchmark detached writable copy")

	started = Time.get_ticks_usec()
	Graph._freeze(copy)
	var freeze_us := Time.get_ticks_usec() - started
	t.ok(copy.is_read_only() and copy.defs.is_read_only(), "clone benchmark frozen copy")
	t.eq(copy, source, "clone benchmark equal graph values")

	started = Time.get_ticks_usec()
	var factory := ContentDB.create_content_db(source.packs, source.registries, source.rules, source.defs)
	var factory_us := Time.get_ticks_usec() - started
	print("CONTENT CLONE BENCH base_load_us=", load_us, " cycle_us=", cycle_us, " clone_validate_us=", validate_us,
		" clone_copy_us=", copy_us, " freeze_us=", freeze_us, " factory_us=", factory_us)
	t.ok(Result.is_ok(factory), "clone benchmark full factory")
	if not Result.is_ok(factory):
		return false
	var rebuilt: ContentDB = factory.value
	t.eq(rebuilt.counts(), db.counts(), "clone benchmark content counts")
	return true
