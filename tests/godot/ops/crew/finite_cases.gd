extends RefCounted

const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Rng = preload("res://game/core/rng.gd")
const Workqueue = preload("res://game/ops/crew/workqueue.gd")

static func run(t: RefCounted) -> bool:
	for hours: Variant in [true, null, "1"]:
		_case(t, "prune", hours, 1, false, "prune hours " + str(hours))
	_case(t, "prune", 1, 1, true, "prune numeric hours")
	for material: Variant in [true, null, "1"]:
		_case(t, "research", 1, material, false, "research material " + str(material))
	_case(t, "research", true, 1, false, "research boolean hours")
	_case(t, "research", 1, 1, true, "research numeric material and hours")
	return true

static func _case(t: RefCounted, kind: String, hours: Variant, material: Variant, accepted: bool, label: String) -> void:
	var world: Dictionary = WorldDB.create_world_db([{"id": "test"}], {
		"beasts": {"test:beasts/mycelium": {"id": "test:beasts/mycelium", "prune": {"hours": hours}}},
		"research": {"test:research/r": {"id": "test:research/r", "requires": [], "cost": {"techHours": hours, "coin": 0}, "consumes": {"stock:scrap": material}}}
	})
	if not world.ok: t.ok(false, label + " real WorldDB"); return
	var seeded: Dictionary = Rng.create_rng(4)
	if not seeded.ok: t.ok(false, label + " RNG"); return
	var s: Dictionary = {"idCounter": 7, "clock": {"day": 1}, "jobs": [], "research": {}, "flags": {}, "restraint": {"beasts": {}, "carcasses": [], "myceliumRoom": {"layers": 0}}, "rng": seeded.value, "log": []}
	var before: Dictionary = s.duplicate(true)
	var result: Dictionary = Workqueue.cmd_queue(s, {"world": world.value}, {"job": {"kind": kind, "target": "mycelium" if kind == "prune" else "research/r"}})
	t.eq(result, {"ok": true} if accepted else {"ok": false, "error": "invalid-job-cost"}, label + " Number.isFinite outcome")
	if not accepted:
		t.eq(s, before, label + " rejection preserves state RNG id and log")
		return
	t.eq(s.jobs.size(), 1, label + " queues exactly one job")
	if s.jobs.is_empty(): return
	t.eq(s.jobs[0].needHours, 1, label + " preserves numeric job hours")
	if kind == "research": t.eq(s.jobs[0].materials["stock:scrap"], 1, label + " preserves numeric material")
	t.eq(s.idCounter, 8, label + " allocates one id")
	t.eq(s.rng, before.rng, label + " does not consume RNG")
	t.eq(s.log, before.log, label + " does not add events")
