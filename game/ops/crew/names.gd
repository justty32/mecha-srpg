extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Shared = preload("res://game/ops/crew/shared.gd")

static func register_person_name(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var person: Variant = s.roster.persons.get(id)
	if person == null or not s.roster.names.get(id, []).is_empty(): return Result.success(null)
	var found: Dictionary = ctx.db.require_def("person", person.def)
	if not Result.is_ok(found): return found
	var def: Dictionary = found.value
	var used: Array = []
	for list: Array in s.roster.names.values():
		for n: Dictionary in list: used.append(n.name)
	var culture: String = "han"
	for tag: String in def.tags:
		if tag.begins_with("culture:"): culture = tag.substr(8); break
	var pool: Array = []
	for n: Dictionary in ctx.world.all("names"):
		if n.culture == culture: pool = n.names; break
	var name: String = def.name
	if used.has(name):
		var count: int = 0
		for p: Dictionary in s.roster.persons.values():
			if p.def == person.def: count += 1
		name = "%s %s 號" % [def.name, count]
		for n: String in pool:
			if not used.has(n): name = n; break
	var suffix: int = 2
	while used.has(name): name = "%s %s 號" % [def.name, suffix]; suffix += 1
	s.roster.names[id] = [{"name": name, "by": id, "day": s.clock.day, "kind": "registry"}]
	return Result.success(null)

static func _prompt(text: String, mech: String, by: String, candidates: Array, kind: String = "") -> Dictionary:
	var choices: Array = []
	for name: String in candidates:
		var effect: Dictionary = {"mech": mech, "name": name, "by": by}
		if kind != "": effect["kind"] = kind
		choices.append({"text": name, "effects": [{"nameMech": effect}]})
	choices.append({"text": "自填", "effects": []})
	var naming: Dictionary = {"mech": mech, "by": by, "customChoice": candidates.size()}
	if kind != "": naming["kind"] = kind
	return {"text": text, "person": by, "choices": choices, "naming": naming}

static func offer_nickname(s: Dictionary, ctx: Dictionary, mech: String) -> Dictionary:
	var beast: Variant = s.restraint.beasts.get(mech)
	var cfg: Variant = load("res://game/ops/crew/restraint.gd").beast_rules(s, ctx, mech)
	if beast == null or cfg == null: return Result.success(null)
	for n: Dictionary in s.roster.names.get(mech, []):
		if n.kind == "nickname": return Result.success(null)
	for p: Dictionary in s.pendingChoices:
		if p.get("naming", {}).get("mech") == mech: return Result.success(null)
	var bonded: Variant = null
	var ids: Array = beast.bond.keys(); ids.sort()
	for id: String in ids:
		if s.roster.persons.has(id) and beast.bond[id] >= cfg.nicknameBond: bonded = id; break
	if bonded == null and s.flags.get("battles:" + mech, 0) < cfg.nicknameBattles: return Result.success(null)
	var by: Variant = bonded
	if by == null:
		ids = s.roster.employment.keys(); ids.sort()
		for id: String in ids:
			if s.roster.employment[id].role == "technician": by = id; break
	if by == null:
		ids = s.roster.persons.keys(); ids.sort()
		if not ids.is_empty(): by = ids[0]
	if by == null: return Result.success(null)
	var found: Dictionary = ctx.world.require_def("names", "names/nick-" + cfg.family)
	if not Result.is_ok(found): return found
	var available: Array = found.value.names.duplicate()
	var candidates: Array = []
	for _i: int in range(mini(3, available.size())):
		var draw: Dictionary = Rng.next_int(s.rng, available.size())
		if not Result.is_ok(draw): return draw
		candidates.append(available[draw.value]); available.remove_at(draw.value)
	s.pendingChoices.append(_prompt("給牠一個小名", mech, by, candidates, "nickname"))
	return Result.success(null)

static func cmd_wake(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	if s.clock.phase != "spring": return Shared.fail("not-spring-night")
	var mech: Variant = s.mechs.get(cmd.shell)
	var person: Variant = s.roster.persons.get(cmd.by)
	var employee: Variant = s.roster.employment.get(cmd.by)
	if mech == null or not s.hangar.dormant.has(cmd.shell): return Shared.fail("not-dormant")
	if person == null or employee == null: return Shared.fail("unknown-person")
	var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
	if not Result.is_ok(frame): return frame
	var def: Dictionary = ctx.db.require_def("person", person.def)
	if not Result.is_ok(def): return def
	if frame.value.cls != "ancient" or not frame.value.has("resonance") or def.value.kind != "human": return Shared.fail("cannot-wake")
	for b: Dictionary in s.get("crew", {}).get("bonds", {}).values():
		if b.person == cmd.by: return Shared.fail("already-bound")
	var req: Dictionary = frame.value.resonance
	var beliefs: int = 0
	for belief: String in req.beliefs:
		if def.value.will.beliefs.has(belief): beliefs += 1
	var computed: float = float(beliefs) / req.beliefs.size() if not req.beliefs.is_empty() else 0
	var resonance: float = clamp(person.will.resonance.get(frame.value.id, computed), 0, 1)
	if resonance < req.threshold: return Shared.fail("resonance-too-low")
	for deed: String in req.get("deeds", []):
		if not s.flags.get(deed, 0) and not s.flags.get(deed + ":" + cmd.by, 0): return Shared.fail("resonance-too-low")
	var body: Dictionary = ctx.db.require_def("bodyplan", frame.value.bodyPlan)
	if not Result.is_ok(body): return body
	var seat: Variant = null
	for p: Dictionary in body.value.parts:
		for candidate: Dictionary in p.get("seats", []):
			if candidate.accepts.has("pilot"): seat = candidate; break
		if seat != null: break
	if seat == null or mech.seats.get(seat.id) != null: return Shared.fail("no-seat")
	var culture: Variant = s.get("crew", {}).get("cultures", {}).get(cmd.by)
	if culture == null:
		for tag: String in def.value.tags:
			if tag.begins_with("culture:"): culture = tag.substr(8); break
	if culture == null:
		var cfg: Dictionary = Shared.rules(ctx)
		if not Result.is_ok(cfg): return cfg
		culture = cfg.value.defaultCulture
	var table: Variant = null
	for n: Dictionary in ctx.world.all("names"):
		if n.culture == culture: table = n; break
	var available: Array = []
	if table != null:
		for name: String in table.names:
			if not available.has(name): available.append(name)
	if available.size() < 3: return Shared.fail("missing-name-table")
	var candidates: Array = []
	for _i: int in range(3):
		var draw: Dictionary = Rng.next_int(s.rng, available.size())
		if not Result.is_ok(draw): return draw
		candidates.append(available[draw.value]); available.remove_at(draw.value)
	Shared.detach(s, cmd.by); mech.seats[seat.id] = cmd.by; mech["controlMode"] = "pilot"
	person["seat"] = {"mech": mech.id, "role": "pilot"}; person.will.resonance[frame.value.id] = resonance; employee["seat"] = mech.id
	Shared.crew(s).bonds[mech.id] = {"person": cmd.by, "seat": seat.id, "awayDays": 0}
	s.hangar["dormant"] = s.hangar.dormant.filter(func(id: String) -> bool: return id != mech.id)
	if s.flags.get("grudge:" + mech.id, 0):
		var cfg: Dictionary = Shared.rules(ctx)
		if not Result.is_ok(cfg): return cfg
		if cfg.value.get("grudge", "") != "":
			var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effect(s, ctx, {"applyEffect": {"target": "person", "id": cmd.by, "effect": cfg.value.grudge}})
			if not Result.is_ok(applied): return applied
		s.flags["grudge:" + cmd.by] = 1
	s.pendingChoices.append(_prompt("給它一個名字", mech.id, cmd.by, candidates))
	var emitted: Dictionary = ctx.emit.call("Woken", {"mech": mech.id, "by": cmd.by})
	return Shared.ok() if Result.is_ok(emitted) else emitted

static func apply_name(s: Dictionary, ctx: Dictionary, mech: String, by: String, name: String) -> Dictionary:
	if not s.mechs.has(mech): return Shared.fail("unknown-mech")
	if not s.roster.persons.has(by) and not s.factions.has(by): return Shared.fail("unknown-namer")
	var trimmed: String = _trim_name(name)
	if trimmed == "": return Shared.fail("empty-name")
	var kind: String = "title"
	var index: int = -1
	for i: int in range(s.pendingChoices.size()):
		var naming: Dictionary = s.pendingChoices[i].get("naming", {})
		if naming.get("mech") == mech and naming.get("by") == by: kind = naming.get("kind", "title"); index = i; break
	var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effect(s, ctx, {"nameMech": {"mech": mech, "by": by, "name": trimmed, "kind": kind}})
	if not Result.is_ok(applied): return applied
	if index >= 0: s.pendingChoices.remove_at(index)
	return Shared.ok()

static func _trim_name(value: String) -> String:
	var first: int = 0
	var last: int = value.length()
	while first < last and _is_trim_space(value.unicode_at(first)): first += 1
	while last > first and _is_trim_space(value.unicode_at(last - 1)): last -= 1
	return value.substr(first, last - first)

static func _is_trim_space(code: int) -> bool:
	return (code >= 9 and code <= 13) or [32, 160, 5760, 8232, 8233, 8239, 8287, 12288, 65279].has(code) or (code >= 8192 and code <= 8202)
