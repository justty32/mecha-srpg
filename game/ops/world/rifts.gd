extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Places = preload("res://game/ops/world/places.gd")
const Patches = preload("res://game/ops/world/patches.gd")

static func spread_delta(_s: Dictionary, _ctx: Dictionary, _day: int) -> int:
	return 0

static func anchor_instant(_s: Dictionary, _ctx: Dictionary, _rift: Dictionary) -> bool:
	return false

static func rift_definition(ctx: Dictionary, rift: Dictionary) -> Dictionary:
	var def: Variant = ctx.world.get_def("rift", rift.family)
	if def == null:
		for d in ctx.world.all("rift"):
			if d.family == rift.family:
				def = d; break
	return Result.failure("missing rift family: %s" % rift.family) if def == null else Result.success(def)

static func next_spring(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(cal):
		return cal
	var offset: int = cal.value.daysPerMonth
	for dom in cal.value.spring:
		var n: int = posmod(int(dom) - int(s.clock.dom), int(cal.value.daysPerMonth))
		offset = mini(offset, n if n != 0 else int(cal.value.daysPerMonth))
	return Result.success(s.clock.day + offset)

static func open_rift(s: Dictionary, ctx: Dictionary, at: Dictionary, family: Dictionary, width: String) -> Dictionary:
	var id := Ids.next_id(s, "rift")
	if not Result.is_ok(id):
		return id
	var site := Ids.next_id(s, "rift-site")
	if not Result.is_ok(site):
		return site
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var cfg: Dictionary = rules.value.blight
	var region: Variant = null
	for r in ctx.world.all("regions"):
		if r.map == at.map:
			region = r.regions.get(at.region, {}).get("name"); break
	if region == null:
		var map: Dictionary = ctx.world.require_def("map", at.map)
		if not Result.is_ok(map):
			return map
		region = map.value.name
	var name: String = cfg.siteName.template.replace("{region}", region).replace("{family}", cfg.siteName.families.get(family.family, family.family))
	s.places[site.value] = {"def": site.value, "flags": [], "wreckage": [], "dyn": {"id": site.value, "name": name, "map": at.map, "at": at.cell.duplicate(), "kind": "rift-site", "services": [], "tags": []}}
	var cloned := Clone.clone_value(at)
	if not Result.is_ok(cloned): return cloned
	var next := next_spring(s, ctx)
	if not Result.is_ok(next):
		return next
	var rift := {"id": id.value, "site": site.value, "at": cloned.value, "family": family.id, "width": width, "phase": "opening", "openedDay": s.clock.day, "anchorAge": 0, "patches": [], "fedCount": 0, "nextCheck": next.value}
	s.rifts[id.value] = rift
	var core := Patches.ensure_core(s, ctx, rift)
	if not Result.is_ok(core):
		return core
	var event: Dictionary = ctx.emit.call("RiftPhase", {"rift": id.value, "node": site.value, "phase": "opening"})
	return Result.success(rift) if Result.is_ok(event) else event

static func _phase(s: Dictionary, ctx: Dictionary, rift: Dictionary, to: String) -> Dictionary:
	if rift.phase == to:
		return Result.success(null)
	rift["phase"] = to
	var next := next_spring(s, ctx)
	if not Result.is_ok(next):
		return next
	rift["nextCheck"] = next.value
	if to == "sealed":
		var rules := Places.world_rules(ctx)
		if not Result.is_ok(rules):
			return rules
		s["pressure"] = maxf(0, s.pressure - rules.value.pressure.sealedRelief)
		var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
		if not Result.is_ok(cal):
			return cal
		rift["recedeDay"] = s.clock.day + cal.value.daysPerMonth
	var event: Dictionary = ctx.emit.call("RiftPhase", {"rift": rift.id, "phase": to, "fedCount": rift.fedCount})
	return Result.success(null) if Result.is_ok(event) else event

static func _close(s: Dictionary, ctx: Dictionary, rift: Dictionary) -> Dictionary:
	var ids: Array = rift.patches.duplicate(); ids.reverse()
	for id in ids:
		var removed := Patches.remove_patch(s, ctx, id)
		if not Result.is_ok(removed):
			return removed
	rift.erase("anchor")
	var phased := _phase(s, ctx, rift, "closed")
	if not Result.is_ok(phased):
		return phased
	var keys: Array = s.contracts.keys(); keys.sort()
	for id in keys:
		var c: Dictionary = s.contracts[id]
		if c.target.get("rift") == rift.id and c.status == "offered":
			c["status"] = "expired"; c["settled"] = true
			var e: Dictionary = ctx.emit.call("ContractExpired", {"contract": id, "rift": rift.id})
			if not Result.is_ok(e):
				return e
	var site: Variant = s.places.get(rift.site)
	if site != null and site.get("dyn", {}).get("kind") == "rift-site":
		var rules := Places.world_rules(ctx)
		if not Result.is_ok(rules):
			return rules
		if Rng.next_float(s.rng) < rules.value.blight.ruinChance:
			site.dyn["kind"] = "ruin"
			var def := rift_definition(ctx, rift)
			if not Result.is_ok(def):
				return def
			var event: Dictionary = ctx.world.require_def("event", rules.value.blight.seedTables.get(def.value.family, "event/ruin-entry"))
			if not Result.is_ok(event):
				return event
			site.dyn["ruin"] = {"depth": 1, "discovered": true, "seedTable": event.value.id}
		else:
			s.places.erase(rift.site)
	return Result.success(null)

static func _anchor(s: Dictionary, ctx: Dictionary, rift: Dictionary, fed: bool) -> Dictionary:
	var def := rift_definition(ctx, rift)
	if not Result.is_ok(def):
		return def
	if def.value.get("anchor"):
		rift["anchor"] = def.value.anchor
	if fed:
		rift["fedCount"] += 1
	var phase := _phase(s, ctx, rift, "anchored")
	return Patches.ensure_core(s, ctx, rift, 1) if Result.is_ok(phase) else phase

static func on_battle_rift(s: Dictionary, ctx: Dictionary, rift_id: String, outcome: String) -> Dictionary:
	var rift: Variant = s.rifts.get(rift_id)
	if rift == null or rift.phase == "closed":
		return Result.success(null)
	if outcome in ["vanguard-killed", "repelled"] and rift.phase == "opening":
		return _close(s, ctx, rift)
	elif outcome == "repelled" and rift.phase == "anchored":
		var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
		if not Result.is_ok(cal):
			return cal
		var due := next_spring(s, ctx)
		if not Result.is_ok(due):
			return due
		if s.clock.phase == "spring" and rift.nextCheck <= s.clock.day:
			due["value"] = s.clock.day
		var clone: Dictionary = s.duplicate(); clone["clock"] = s.clock.duplicate(); clone.clock["day"] = due.value
		clone.clock["dom"] = posmod(int(s.clock.dom - 1 + due.value - s.clock.day), int(cal.value.daysPerMonth)) + 1
		var after := next_spring(clone, ctx)
		if not Result.is_ok(after):
			return after
		rift["nextCheck"] = maxf(rift.nextCheck, after.value)
	elif outcome in ["anchor-killed", "anchor-captured"] and rift.phase == "anchored":
		rift.erase("anchor"); return _phase(s, ctx, rift, "unanchored")
	elif outcome == "defended" and s.clock.phase == "spring" and rift.get("defendedDay") != s.clock.day:
		if rift.phase == "unanchored":
			rift["defendedDay"] = s.clock.day; return _phase(s, ctx, rift, "sealing")
		elif rift.phase == "sealing" and s.clock.day >= rift.nextCheck:
			rift["defendedDay"] = s.clock.day; return _phase(s, ctx, rift, "sealed")
	elif outcome == "lost" and rift.phase in ["unanchored", "sealing"]:
		return _anchor(s, ctx, rift, true)
	return Result.success(null)

static func rifts_daily2(s: Dictionary, ctx: Dictionary, hooks: Dictionary = {}) -> Dictionary:
	return load("res://game/ops/world/rifts_daily.gd").run(s, ctx, hooks)

static func phase(s: Dictionary, ctx: Dictionary, rift: Dictionary, to: String) -> Dictionary:
	return _phase(s, ctx, rift, to)

static func close(s: Dictionary, ctx: Dictionary, rift: Dictionary) -> Dictionary:
	return _close(s, ctx, rift)

static func anchor(s: Dictionary, ctx: Dictionary, rift: Dictionary, fed: bool) -> Dictionary:
	return _anchor(s, ctx, rift, fed)
