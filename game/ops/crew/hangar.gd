extends RefCounted

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")

static func cmd_assign(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var p: Variant = s.roster.persons.get(cmd.person)
	var e: Variant = s.roster.employment.get(cmd.person)
	if p == null or e == null: return Shared.fail("unknown-person")
	if cmd.has("role") and not ["pilot", "technician", "medic", "crew"].has(cmd.role): return Shared.fail("invalid-role")
	var rt: Dictionary = s.get("crew", {})
	for key: String in rt.get("bonds", {}):
		var bond: Dictionary = rt.bonds[key]
		if bond.person == cmd.person and (not cmd.has("seat") or cmd.seat.mech != key or cmd.seat.seat != bond.seat or (cmd.get("role", "") != "" and cmd.role != e.role)): return Shared.fail("seat-locked")
	var role: String = "passenger"
	if cmd.has("seat"):
		var mech: Variant = s.mechs.get(cmd.seat.mech)
		if mech == null: return Shared.fail("unknown-mech")
		if s.hangar.dormant.has(mech.id): return Shared.fail("dormant")
		if mech.seats.get(cmd.seat.seat) != null and mech.seats[cmd.seat.seat] != cmd.person: return Shared.fail("seat-occupied")
		var bond: Variant = rt.get("bonds", {}).get(mech.id)
		if bond != null and bond.seat == cmd.seat.seat and bond.person != cmd.person: return Shared.fail("seat-locked")
		var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
		if not Result.is_ok(frame): return frame
		var body: Dictionary = ctx.db.require_def("bodyplan", frame.value.bodyPlan)
		if not Result.is_ok(body): return body
		var seat: Variant = null
		for part: Dictionary in body.value.parts:
			for candidate: Dictionary in part.get("seats", []):
				if candidate.id == cmd.seat.seat: seat = candidate; break
			if seat != null: break
		var person: Dictionary = ctx.db.require_def("person", p.def)
		if not Result.is_ok(person): return person
		role = "soul" if person.value.kind == "soul" else "pilot"
		if seat == null or not mech.seats.has(seat.id): return Shared.fail("unknown-seat")
		if not seat.accepts.has(role):
			if not seat.accepts.has("passenger"): return Shared.fail("seat-incompatible")
			role = "passenger"
		if s.restraint.beasts.get(mech.id, {}).get("kind") == "live": return Shared.fail("captured-requires-instinct")
	Shared.detach(s, cmd.person)
	if cmd.get("role", "") != "": e["role"] = cmd.role
	var payload: Dictionary = {"person": cmd.person}
	if cmd.has("seat"):
		s.mechs[cmd.seat.mech].seats[cmd.seat.seat] = cmd.person
		p["seat"] = {"mech": cmd.seat.mech, "role": role}; e["seat"] = cmd.seat.mech
		payload["mech"] = cmd.seat.mech; payload["seat"] = cmd.seat.seat
	var emitted: Dictionary = ctx.emit.call("Assigned", payload)
	return Shared.ok() if Result.is_ok(emitted) else emitted

static func hangar_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var rt: Variant = Shared.peek_crew(s)
	if rt == null: return Result.success(null)
	var keys: Array = rt.bonds.keys(); keys.sort()
	for mech: String in keys:
		var bond: Dictionary = rt.bonds[mech]
		var p: Variant = s.roster.persons.get(bond.person)
		if p == null or not s.mechs.has(mech): continue
		bond["awayDays"] = 0 if p.get("seat", {}).get("mech") == mech else bond.awayDays + 1
		var days: Dictionary = Shared.month_days(s, ctx)
		if not Result.is_ok(days): return days
		if bond.awayDays > days.value and not s.flags.get("withering:" + bond.person, 0):
			s.flags["withering:" + bond.person] = 1
			var cfg: Dictionary = Shared.rules(ctx)
			if not Result.is_ok(cfg): return cfg
			if cfg.value.get("withering", "") != "":
				var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effect(s, ctx, {"applyEffect": {"target": "person", "id": bond.person, "effect": cfg.value.withering}})
				if not Result.is_ok(applied): return applied
			var emitted: Dictionary = ctx.emit.call("Withering", {"person": bond.person, "mech": mech})
			if not Result.is_ok(emitted): return emitted
	return Result.success(null)
