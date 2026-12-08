extends RefCounted

const Result = preload("res://game/core/result.gd")
const Restraint = preload("res://game/ops/crew/restraint.gd")
const Behavior = preload("res://game/ops/crew/beast_behavior.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Ids = preload("res://game/ops/state/ids.gd")

static func restraint_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var calendar: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(calendar): return calendar
	var cal: Dictionary = calendar.value
	var monthly: bool = s.clock.dom == cal.spring.min()
	var ids: Array = s.restraint.beasts.keys(); ids.sort()
	for id: String in ids:
		var beast: Dictionary = s.restraint.beasts[id]
		var mech: Variant = s.mechs.get(id)
		var cfg: Variant = Restraint.beast_rules(s, ctx, id)
		if mech == null or cfg == null: continue
		var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
		if not Result.is_ok(frame): return frame
		var body: Dictionary = ctx.db.require_def("bodyplan", frame.value.bodyPlan)
		if not Result.is_ok(body): return body
		if beast.kind == "corpse":
			if monthly and s.flags.get("embalmChecked:" + id) != s.clock.month + 1:
				if s.flags.get("embalmMonth:" + id, 0) < s.clock.month: Restraint.decay_parts(mech.parts, body.value.parts, cfg.decay)
				s.flags["embalmChecked:" + id] = s.clock.month + 1
			continue
		if s.flags.get("wearDay:" + id) != s.clock.day + 1:
			var injured: bool = false
			for p: Dictionary in body.value.parts:
				for i: int in range(p.layers.size()):
					var layers: Array = mech.parts.get(p.id, {}).get("layers", [])
					if (layers[i].hp if i < layers.size() else 0) < p.layers[i].hp: injured = true; break
				if injured: break
			var old: float = beast.wear
			beast["wear"] = min(100, old + cfg.wearPerDay.get(frame.value.grade, 0) * (cfg.injuryMult if injured or s.flags.get("looseDay:" + id) == s.clock.day - 1 else 1))
			s.flags["wearDay:" + id] = s.clock.day + 1
			if old < 50 and beast.wear >= 50:
				var emitted: Dictionary = ctx.emit.call("WearWarning", {"mech": id, "wear": beast.wear})
				if not Result.is_ok(emitted): return emitted
		if not beast.has("sustainDue"):
			var due: Dictionary = Restraint.next_sustain(s, ctx)
			if not Result.is_ok(due): return due
			beast["sustainDue"] = due.value
		if monthly and s.clock.day >= beast.sustainDue:
			var sustained: bool = false
			if cfg.sustain.kind == "devour": sustained = s.flags.get("devourDue:" + id) == beast.sustainDue
			elif cfg.sustain.kind == "tide-soak":
				if not s.ship.has("path"):
					var blight: Dictionary = Blight.blight_at(s, ctx, s.ship.pos)
					if not Result.is_ok(blight): return blight
					sustained = blight.value != null
					if not sustained:
						for r: Dictionary in s.rifts.values():
							if r.phase != "anchored": continue
							var at: Dictionary = Loc.place_at(s, ctx, s.ship.pos)
							if not Result.is_ok(at): return at
							if r.site == (at.value if at.value != null else ""): sustained = true; break
				if sustained: beast["vitality"] = 100
			else: sustained = true
			if not sustained: beast["vitality"] = max(0, beast.vitality - cfg.sustain.loss)
			else:
				s.flags["sustainedMonth:" + id] = s.clock.month + 1
				var emitted: Dictionary = ctx.emit.call("Sustained", {"mech": id})
				if not Result.is_ok(emitted): return emitted
			var due: Dictionary = Restraint.next_sustain(s, ctx)
			if not Result.is_ok(due): return due
			beast["sustainDue"] = due.value
		if beast.vitality <= 0:
			var stiffened: Dictionary = load("res://game/ops/content/opseffect.gd").stiffen(s, ctx, id)
			if not Result.is_ok(stiffened): return stiffened
			continue
		var pending: bool = false
		for p: Dictionary in s.pendingChoices:
			for c: Dictionary in p.choices:
				for e: Dictionary in c.effects:
					if e.get("restraintChoice", {}).get("mech") == id: pending = true; break
		if beast.wear >= 100 and not pending:
			var emitted: Dictionary = ctx.emit.call("BrokeLoose", {"mech": id})
			if not Result.is_ok(emitted): return emitted
			var suppress: Dictionary = {"mech": id, "action": "suppress"}; suppress.merge(cfg.suppress, true)
			s.pendingChoices.append({"text": id + " 掙脫拘束", "choices": [{"text": "硬壓", "effects": [{"restraintChoice": suppress}]}, {"text": "放走", "effects": [{"restraintChoice": {"mech": id, "action": "release"}}]}, {"text": "殺", "effects": [{"restraintChoice": {"mech": id, "action": "kill"}}]}]})
		var behaved: Dictionary = Behavior.family_behavior(s, ctx, id, cfg)
		if not Result.is_ok(behaved): return behaved
	var mycelium: bool = s.restraint.has("myceliumRoom")
	if not mycelium:
		for id: String in s.restraint.beasts:
			var cfg: Variant = Restraint.beast_rules(s, ctx, id)
			if cfg != null and cfg.sustain.kind == "prune": mycelium = true; break
	if monthly and s.flags.get("myceliumMonth") != s.clock.month + 1 and mycelium:
		var config: Dictionary = ctx.world.require_def("beasts", "beasts/mycelium")
		if not Result.is_ok(config): return config
		var cfg: Dictionary = config.value
		if not s.restraint.has("myceliumRoom"): s.restraint["myceliumRoom"] = {"layers": 0, "growth": 0, "lastPrune": s.clock.day}
		var room: Dictionary = s.restraint.myceliumRoom
		var pruning: bool = false
		for j: Dictionary in s.jobs:
			if j.kind == "prune": pruning = true; break
		if pruning or s.clock.day - room.lastPrune >= cal.daysPerMonth:
			room["layers"] += cfg.prune.growth; room["growth"] += 1
			var emitted: Dictionary = ctx.emit.call("MyceliumOvergrown", {"layers": room.layers, "growth": room.growth})
			if not Result.is_ok(emitted): return emitted
			if room.growth >= 2: s.flags["restraintHoursOwed"] = s.flags.get("restraintHoursOwed", 0) + cfg.prune.hours
		if not pruning:
			var identity: Dictionary = Ids.next_id(s, "job")
			if not Result.is_ok(identity): return identity
			s.jobs.append({"id": identity.value, "kind": "prune", "target": "mycelium", "needHours": cfg.prune.hours, "doneHours": 0, "materials": {}, "paid": false, "priority": 0})
		s.flags["myceliumMonth"] = s.clock.month + 1
	for carcass: Dictionary in s.restraint.carcasses:
		var mounting: bool = false
		for j: Dictionary in s.jobs:
			if j.kind == "mount" and j.target == carcass.id and j.paid: mounting = true; break
		if mounting: continue
		var species: Dictionary = ctx.db.require_def("species", carcass.species)
		if not Result.is_ok(species): return species
		var body: Dictionary = ctx.db.require_def("bodyplan", species.value.bodyPlan)
		if not Result.is_ok(body): return body
		Restraint.decay_parts(carcass.parts, body.value.parts, carcass.decayPerDay)
	return Result.success(null)
