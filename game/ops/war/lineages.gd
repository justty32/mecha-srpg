extends RefCounted

const Result = preload("res://game/core/result.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")

static func month_days(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(found): return found
	return Result.success(found.value.daysPerMonth)

static func lineage_shells(s: Dictionary, ctx: Dictionary, lineage: Dictionary) -> Array:
	var tags: Array = lineage.tags.filter(func(t: String) -> bool: return t.begins_with("shell:"))
	var count: int = 0
	for l: Dictionary in ctx.world.all("lineage"):
		if l.source == lineage.source: count += 1
	var shells: Array = []
	for shell: Dictionary in s.get("shells", {}).values():
		if (tags.has("shell:" + shell.id) if not tags.is_empty() else shell.frame == lineage.source and count == 1): shells.append(shell)
	return shells

static func held_lineages(s: Dictionary, ctx: Dictionary, faction: String) -> Array:
	var ids: Array = []
	for lineage: Dictionary in ctx.world.all("lineage"):
		var held: bool = lineage.source == "generic"
		if not held:
			for shell: Dictionary in lineage_shells(s, ctx, lineage):
				if shell.holder is String and Relations.faction_id(s, ctx, shell.holder) == faction: held = true; break
		if held: ids.append(lineage.id)
	return ids

static func _shared_lineages(s: Dictionary, ctx: Dictionary, faction: String) -> Array:
	var ids: Array = []
	for r: Dictionary in s.get("relations", {}).values():
		if [r.a, r.b].has(faction) and Relations.has_treaty(s, ctx, r, "shell-pact"): ids.append_array(held_lineages(s, ctx, r.b if r.a == faction else r.a))
	return ids

static func open_lineage(s: Dictionary, ctx: Dictionary, faction: String, lineage: String) -> Dictionary:
	var rnd: Variant = s.factions.get(faction, {}).get("rnd")
	if rnd == null: return Result.success(null)
	var fresh: bool = not rnd.lineages.has(lineage)
	var stalled: bool = rnd.stalled.has(lineage)
	if not fresh and not stalled: return Result.success(null)
	if fresh: rnd.lineages.append(lineage)
	rnd.lineages.sort(); rnd["stalled"] = rnd.stalled.filter(func(id: String) -> bool: return id != lineage)
	var emitted: Dictionary = ctx.emit.call("LineageOpened", {"faction": faction, "lineage": lineage})
	if not Result.is_ok(emitted): return emitted
	if not ctx.world.all("affinity").is_empty(): return Drivers.drive(s, ctx, "shell-envy", faction, faction)
	return Result.success(null)

static func share_treaty_lineages(s: Dictionary, ctx: Dictionary, a: String, b: String) -> Dictionary:
	for pair: Array in [[a, b], [b, a]]:
		for lineage: String in held_lineages(s, ctx, pair[0]):
			var opened: Dictionary = open_lineage(s, ctx, pair[1], lineage)
			if not Result.is_ok(opened): return opened
	return Result.success(null)

static func sync_lineages(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var ids: Array = s.factions.keys(); ids.sort()
	for id: String in ids:
		var f: Dictionary = s.factions[id]
		var rnd: Variant = f.get("rnd")
		if rnd == null or not f.alive: continue
		var held: Array = held_lineages(s, ctx, id)
		var shared: Array = _shared_lineages(s, ctx, id)
		if not f.has("rndProgress"): f["rndProgress"] = {"acquired": {}, "held": held.duplicate()}
		var progress: Dictionary = f.rndProgress
		for lineage: Dictionary in ctx.world.all("lineage"):
			if lineage.source == "generic": continue
			var has_lineage: bool = held.has(lineage.id)
			var had: bool = progress.held.has(lineage.id)
			if has_lineage and not had:
				var shells: Array = lineage_shells(s, ctx, lineage)
				var acquisition: Variant = null
				for i: int in range(s.log.size() - 1, -1, -1):
					var e: Dictionary = s.log[i]
					if e.type != "ShellSeized" or e.payload.get("to") != id: continue
					for shell: Dictionary in shells:
						if shell.id == e.payload.get("shell"): acquisition = e; break
					if acquisition != null: break
				progress.acquired[lineage.id] = acquisition.day if acquisition != null else s.clock.day
			if not has_lineage: progress.acquired.erase(lineage.id)
			if not has_lineage and not shared.has(lineage.id) and rnd.lineages.has(lineage.id) and not rnd.stalled.has(lineage.id): rnd.stalled.append(lineage.id)
			var open_now: bool = shared.has(lineage.id)
			if not open_now and has_lineage and progress.acquired.has(lineage.id):
				var days: Dictionary = month_days(s, ctx)
				if not Result.is_ok(days): return days
				open_now = s.clock.day >= progress.acquired[lineage.id] + 2 * days.value
			if open_now:
				var opened: Dictionary = open_lineage(s, ctx, id, lineage.id)
				if not Result.is_ok(opened): return opened
		rnd.stalled.sort(); progress["held"] = held
	return Result.success(null)
