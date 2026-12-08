extends RefCounted
const Result = preload("res://game/core/result.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Rifts = preload("res://game/ops/world/rifts.gd")
const Places = preload("res://game/ops/world/places.gd")
const Patches = preload("res://game/ops/world/patches.gd")

static func run(s: Dictionary, ctx: Dictionary, hooks: Dictionary) -> Dictionary:
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var keys: Array = s.rifts.keys(); keys.sort()
	for id in keys:
		var rift: Dictionary = s.rifts[id]; var def := Rifts.rift_definition(ctx, rift)
		if not Result.is_ok(def):
			return def
		if rift.phase == "closed":
			continue
		var instant: bool = false
		if rift.phase == "opening": instant = hooks.anchorInstant.call(s, ctx, rift) if hooks.has("anchorInstant") else Rifts.anchor_instant(s, ctx, rift)
		if rift.phase == "opening" and (instant or s.clock.day - rift.openedDay >= rules.value.rifts.openingDays) and not def.value.get("selfClose", false):
			var a := Rifts.anchor(s, ctx, rift, false)
			if not Result.is_ok(a):
				return a
			continue
		if s.clock.phase != "spring" or s.clock.day < rift.nextCheck:
			continue
		if def.value.get("selfClose", false) and s.clock.day > rift.openedDay:
			var c := Rifts.close(s, ctx, rift)
			if not Result.is_ok(c):
				return c
			continue
		match rift.phase:
			"opening":
				if s.clock.day - rift.openedDay >= rules.value.rifts.openingDays:
					var a := Rifts.anchor(s, ctx, rift, false)
					if not Result.is_ok(a):
						return a
			"anchored":
				var base: Dictionary = Result.success(rules.value.blight.myceliumPerTide) if def.value.family == "mycelium" else load("res://game/ops/content/cond.gd").eval_ops_num(s, ctx, def.value.spreadPerTide, {"rift": id})
				if not Result.is_ok(base):
					return base
				var delta: float = hooks.spreadDelta.call(s, ctx, s.clock.day) if hooks.has("spreadDelta") else 0.0
				var count: int = maxi(0, int(floor(float(base.value) + delta)))
				for n in count:
					var grown := Patches.grow_patch(s, ctx, rift)
					if not Result.is_ok(grown):
						return grown
					if grown.value == null:
						break
				rift["anchorAge"] += 1
			"unanchored", "sealing":
				var defense: Variant = null
				var contracts: Array = s.contracts.keys(); contracts.sort()
				for cid in contracts:
					var c: Dictionary = s.contracts[cid]
					if c.status not in ["active", "stage"] or c.target.get("rift") != id or c.deadlineDay < s.clock.day:
						continue
					var template: Dictionary = ctx.world.require_def("contract", c.template)
					if not Result.is_ok(template):
						return template
					if template.value.kind in ["seal", "defend"]:
						defense = c; break
				var here: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
				if not Result.is_ok(here):
					return here
				var nearby := Places.nearby_places(s, ctx, rift.site)
				if not Result.is_ok(nearby):
					return nearby
				var in_position: bool = here.value == rift.site or here.value in nearby.value
				if defense != null and in_position and not s.ship.get("path") and not s.get("pendingBattle"):
					var sid := Ids.next_id(s, "sortie")
					if not Result.is_ok(sid):
						return sid
					var loc: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, rift.site)
					if not Result.is_ok(loc):
						return loc
					s["pendingBattle"] = {"id": sid.value, "day": s.clock.day, "place": rift.site, "loc": loc.value, "rift": id, "contract": defense.id, "trigger": "defend", "units": [], "supplies": {"airstrikeTickets": 0, "restraintRounds": 0, "shipOverhead": here.value == rift.site}, "injected": []}
					var event: Dictionary = ctx.emit.call("Encounter", {"node": rift.site, "rift": id, "sortie": sid.value})
					if not Result.is_ok(event):
						return event
				elif s.get("pendingBattle", {}).get("rift") != id:
					var a := Rifts.anchor(s, ctx, rift, true)
					if not Result.is_ok(a):
						return a
				if s.get("pendingBattle", {}).get("rift") == id:
					continue
			"sealed", "receding":
				if s.clock.day >= rift.get("recedeDay", rift.nextCheck):
					var youngest: Variant = s.patches.get(rift.patches.back() if not rift.patches.is_empty() else "")
					if youngest != null and (def.value.family != "mycelium" or youngest.get("burned", false)):
						var removed := Patches.remove_patch(s, ctx, youngest.id)
						if not Result.is_ok(removed):
							return removed
					var p := Rifts.phase(s, ctx, rift, "receding") if not rift.patches.is_empty() else Rifts.close(s, ctx, rift)
					if not Result.is_ok(p):
						return p
					var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
					if not Result.is_ok(cal):
						return cal
					rift["recedeDay"] = s.clock.day + cal.value.daysPerMonth
		var next := Rifts.next_spring(s, ctx)
		if not Result.is_ok(next):
			return next
		rift["nextCheck"] = next.value
	return Result.success(null)
