extends RefCounted
const Result = preload("res://game/core/result.gd")
const Loader = preload("res://game/ops/content/load.gd")
const Start = preload("res://game/ops/content/start.gd")
const Places = preload("res://game/ops/world/places.gd")
const Patches = preload("res://game/ops/world/patches.gd")
const Clock = preload("res://game/ops/state/clock.gd")

class WithoutRifts extends RefCounted:
	var base: RefCounted
	var packs: Array:
		get: return base.packs
	func _init(world: RefCounted) -> void: base = world
	func get_def(kind: String, id: String) -> Variant: return base.get_def(kind, id)
	func all(kind: String) -> Array: return base.all(kind)
	func require_def(kind: String, id: String) -> Dictionary:
		var result: Dictionary = base.require_def(kind, id)
		if result.ok and kind == "start":
			var value: Dictionary = result.value.duplicate(); value["rifts"] = []; return {"ok": true, "value": value}
		return result

static func create(loaded: Dictionary, seed: int = 7) -> Dictionary:
	var world := WithoutRifts.new(loaded.world)
	var started := Start.new_campaign(loaded.db, world, "start/default", seed)
	if not started.ok: return started
	return Result.success({"s": started.value, "ctx": Start.create_ops_ctx(started.value, loaded.db, loaded.world)})

static func day(s: Dictionary, ctx: Dictionary, n: int) -> Dictionary:
	var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not cal.ok: return cal
	var c := Clock.clock(n, cal.value)
	if c.ok: s["clock"] = c.value
	return Result.success(null) if c.ok else c

static func add_rift(s: Dictionary, ctx: Dictionary, patch: Dictionary = {}) -> Dictionary:
	var site: Dictionary = Places.require_place(s, ctx, patch.get("site", "place/delta"))
	if not site.ok: return site
	var loc: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, site.value.id)
	if not loc.ok: return loc
	var family: Dictionary = ctx.world.require_def("rift", "rift/insect")
	if not family.ok: return family
	var r := {"id": "rift-test", "site": site.value.id, "at": loc.value, "family": family.value.id, "width": "C", "phase": "opening", "openedDay": 0, "anchorAge": 0, "patches": [], "fedCount": 0, "nextCheck": 14}
	r.merge(patch, true); s.rifts[r.id] = r
	if r.phase != "closed":
		var core := Patches.ensure_core(s, ctx, r, 1 if r.phase == "anchored" else 0)
		if not core.ok: return core
	return Result.success(r)
