extends RefCounted

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")

static func beast_rules(s: Dictionary, ctx: Dictionary, id: String) -> Variant:
	var carcass: Variant = null
	for c: Dictionary in s.restraint.carcasses:
		if c.id == id: carcass = c; break
	var species: Variant = ctx.db.get_def("species", carcass.species) if carcass != null else load("res://game/ops/content/opseffect.gd").beast_species(ctx, s.mechs.get(id, {}).get("frame", ""))
	return ctx.world.get_def("beasts", "beasts/" + species.family) if species != null else null

static func next_sustain(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(found): return found
	var first: float = found.value.spring.min()
	var due: float = s.clock.day - s.clock.dom + first
	return Result.success(due if due > s.clock.day else due + found.value.daysPerMonth)

static func admit_beast(s: Dictionary, ctx: Dictionary, mech: Dictionary, epithet: Variant = null) -> Dictionary:
	var slot: int = s.restraint.slots.find(null)
	var with_mech: Dictionary = s.duplicate(); with_mech["mechs"] = s.mechs.duplicate(); with_mech.mechs[mech.id] = mech
	var cfg: Variant = beast_rules(with_mech, ctx, mech.id)
	if slot < 0 or cfg == null: return Result.success(false)
	mech["seats"] = {}; mech["controlMode"] = "instinct"
	s.mechs[mech.id] = mech; s.restraint.slots[slot] = mech.id
	var due: Dictionary = next_sustain(s, ctx)
	if not Result.is_ok(due): return due
	s.restraint.beasts[mech.id] = {"mech": mech.id, "kind": "live", "wear": 0, "vitality": 100, "sustainDue": due.value, "bond": {}}
	if not s.inventory.mechs.has(mech.id): s.inventory.mechs.append(mech.id)
	if s.ship.rooms.has("restraint"): s.ship.rooms.restraint.items.append(mech.id)
	var n: float = s.flags.get("registry:" + cfg.family, 0) + 1
	s.flags["registry:" + cfg.family] = n
	var effect: Variant = load("res://game/ops/content/opseffect.gd")
	var applied: Dictionary = effect.apply_ops_effect(s, ctx, {"nameMech": {"mech": mech.id, "name": cfg.registryPattern.replace("{n}", str(int(n)).pad_zeros(2)), "by": "registry", "kind": "registry"}})
	if not Result.is_ok(applied): return applied
	var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
	if not Result.is_ok(frame): return frame
	if epithet != null and epithet != "" and ["A", "S"].has(frame.value.grade):
		applied = effect.apply_ops_effect(s, ctx, {"nameMech": {"mech": mech.id, "name": epithet, "by": "wild", "kind": "epithet"}})
		if not Result.is_ok(applied): return applied
	return Result.success(true)

static func cmd_devour(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var beast: Variant = s.restraint.beasts.get(cmd.beast)
	var cfg: Variant = beast_rules(s, ctx, cmd.beast)
	if beast == null or beast.kind != "live" or cfg == null or cfg.sustain.kind != "devour": return Shared.fail("cannot-devour")
	var frame: Dictionary = ctx.db.require_def("frame", s.mechs[cmd.beast].frame)
	if not Result.is_ok(frame): return frame
	var need: float = cfg.sustain.amount.get(frame.value.grade, 0)
	if not (cmd.amount is int or cmd.amount is float) or not is_finite(cmd.amount) or floor(cmd.amount) != cmd.amount or abs(cmd.amount) > 9007199254740991 or need == 0 or cmd.amount != need: return Shared.fail("invalid-amount")
	if s.flags.get("devourDue:" + cmd.beast) == beast.get("sustainDue"): return Shared.fail("already-sustained")
	if s.ledger.balances.get(cfg.sustain.stock, 0) < cmd.amount: return Shared.fail("insufficient-flesh")
	var spent: Dictionary = Shared.expense(s, ctx, cfg.sustain.stock, cmd.amount, "Devoured", {"mech": cmd.beast, "amount": cmd.amount})
	if not Result.is_ok(spent): return spent
	if beast.has("sustainDue"): s.flags["devourDue:" + cmd.beast] = beast.sustainDue
	else:
		var due: Dictionary = next_sustain(s, ctx)
		if not Result.is_ok(due): return due
		s.flags["devourDue:" + cmd.beast] = due.value
	return Shared.ok()

static func decay_parts(parts: Dictionary, templates: Array, rate: float) -> void:
	for template: Dictionary in templates:
		for i: int in range(template.layers.size()):
			var def: Dictionary = template.layers[i]
			if not ["flesh", "organ"].has(def.type): continue
			var layers: Array = parts.get(template.id, {}).get("layers", [])
			if i >= layers.size(): continue
			var layer: Dictionary = layers[i]
			layer["maxHp"] = max(0, layer.get("maxHp", def.hp) * (1 - rate)); layer["hp"] = min(layer.hp, layer.maxHp)

static func restraint_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/restraint_daily.gd").restraint_daily5(s, ctx)
