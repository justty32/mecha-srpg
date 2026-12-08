extends RefCounted
const Ctx = preload("res://game/ops/content/check_context.gd")
const Loader = preload("res://game/ops/content/load.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Events = preload("res://game/ops/state/events.gd")
const Instantiate = preload("res://game/ops/content/instantiate.gd")

static func check_world(db: RefCounted, world: RefCounted) -> Dictionary:
	var c := Ctx.new(db, world)
	for def in world.all("keymap"): c.errors.append_array(WorldDB.keymap_errors(def))
	for kind in Loader.WORLD_KINDS:
		for def in world.all(kind):
			if kind in ["start", "market", "recruit"]:
				c.ref_check(def.get("place"), "%s.place" % def.id, "place")
				if def.has("node"): c.errors.append("%s.node: obsolete key; use place" % def.id)
			if kind == "start":
				for id in def.events if def.get("events") is Array else [] if not def.has("events") else [null]: c.ref_check(id, "%s.events" % def.id, "event")
			for key in Ctx.REQUIRED_ARRAYS.get(kind, []):
				if not def.get(key) is Array: c.errors.append("%s.%s: expected array" % [def.id, key])
			c.walk(def, def.id, kind)
	for actor in world.all("actor"):
		var at: String = actor.id
		if actor.get("kind") not in ["force", "patrol", "caravan", "swarm", "band"]: c.errors.append("%s.kind: unknown actor kind" % at)
		if not (actor.get("mp") is int or actor.get("mp") is float) or not is_finite(float(actor.mp)) or actor.mp <= 0: c.errors.append("%s.mp: must be positive" % at)
		if actor.get("layer") not in ["air", "ground"]: c.errors.append("%s.layer: unknown layer" % at)
		if not Ctx.integer(actor.get("contact")) or actor.contact < 0: c.errors.append("%s.contact: must be nonnegative integer" % at)
		if not actor.get("str") is Array or actor.str.size() != 2 or actor.str.any(func(n: Variant) -> bool: return not (n is int or n is float) or not is_finite(float(n)) or n <= 0) or actor.str[1] < actor.str[0]: c.errors.append("%s.str: invalid range" % at)
		if not actor.get("spawn") is Dictionary: c.errors.append("%s.spawn: expected object" % at)
		if not actor.get("behavior") is Dictionary: c.errors.append("%s.behavior: expected object" % at)
		var valid: bool = actor.get("aiChoice") is Dictionary; var total := 0.0
		if valid:
			for key in ["evade", "pursue", "parley", "fight"]:
				var v: Variant = actor.aiChoice.get(key)
				if not (v is int or v is float) or v < 0: valid = false
			for v in actor.aiChoice.values():
				if v is int or v is float: total += float(v)
		if not valid or total <= 0: c.errors.append("%s.aiChoice: invalid weights" % at)
	var grid_checks: GDScript = load("res://game/ops/content/check_grid.gd")
	grid_checks.build_grids(c)
	load("res://game/ops/content/check_lords.gd").run(c)
	grid_checks.check_places(c)
	load("res://game/ops/content/check_rules.gd").run(c)
	for start in world.all("start"):
		for i in start.get("mechs", []).size():
			var entry: Variant = start.mechs[i]; var at: String = "%s.mechs[%s]" % [start.id, i]
			if not entry is String and (not entry is Dictionary or not entry.get("frame") is String or entry.has("components") and (not entry.components is Dictionary or entry.components.values().any(func(id: Variant) -> bool: return not id is String))): c.errors.append(at + ": expected frame id or { frame, components? }"); continue
			var result := Instantiate.instantiate_mech(db, "check-start", entry if entry is String else entry.frame, {} if entry is String else entry.get("components", {}))
			if not result.ok: c.errors.append("%s: %s" % [at, result.error])
	var templates: Dictionary = {}
	for t in world.all("templates"):
		for key in t.get("entries", {}): templates[key] = true
	for type in Events.EVENT_TYPES:
		if not templates.has(type): c.warnings.append("templates: missing %s" % type)
	var errors: Array = []; var warnings: Array = []
	for e in c.errors:
		if e not in errors: errors.append(e)
	for e in c.warnings:
		if e not in warnings: warnings.append(e)
	return {"errors": errors, "warnings": warnings}

static func omen_errors(world: RefCounted) -> Array:
	return load("res://game/ops/content/check_omens.gd").omen_errors(world)

static func main(args: Array) -> int:
	var loaded: Dictionary = Loader.load_world_dirs(args if not args.is_empty() else ["res://content/base"])
	var checked := {"errors": [], "warnings": []}
	if loaded.db != null and loaded.world != null: checked = check_world(loaded.db, loaded.world)
	var errors: Array = loaded.errors.map(func(issue: Dictionary) -> String: return "%s %s %s" % [issue.file, issue.path, issue.message])
	var warnings: Array = loaded.warnings.map(func(issue: Dictionary) -> String: return "%s %s %s" % [issue.file, issue.path, issue.message])
	errors.append_array(checked.errors); warnings.append_array(checked.warnings)
	for kind: String in Loader.WORLD_KINDS:
		print("%s: %s" % [kind, loaded.world.all(kind).size() if loaded.world != null else 0])
	for warning: String in warnings: print("WARNING ", warning)
	for error: String in errors: print("ERROR ", error)
	print("FAIL %s errors, %s warnings" % [errors.size(), warnings.size()] if not errors.is_empty() else "OK 0 errors, %s warnings" % warnings.size())
	return 0 if errors.is_empty() else 1
