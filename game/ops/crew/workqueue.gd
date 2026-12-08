extends RefCounted

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Research = preload("res://game/ops/crew/research.gd")

static func part_template(s: Dictionary, ctx: Dictionary, target: String, part: Variant = null) -> Dictionary:
	var mech: Variant = s.mechs.get(target)
	if mech == null: return Result.success(null)
	var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
	if not Result.is_ok(frame): return frame
	var body: Dictionary = ctx.db.require_def("bodyplan", frame.value.bodyPlan)
	if not Result.is_ok(body): return body
	for p: Dictionary in body.value.parts:
		if p.id == part: return Result.success(p)
	return Result.success(null)

static func cmd_queue(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var input: Dictionary = cmd.job
	var kind: Variant = input.get("kind")
	var target: Variant = input.get("target")
	if kind == null or Undefined.is_undefined(kind) or target == null or Undefined.is_undefined(target) or target == "" or not ["repair", "rebuild", "research", "graft", "incubate", "install", "mod", "restrain", "mount", "embalm", "prune"].has(kind): return Shared.fail("invalid-job")
	var priority: Variant = input.get("priority", 0)
	if priority == null or Undefined.is_undefined(priority): priority = 0
	if not Shared.is_finite_number(priority): return Shared.fail("invalid-priority")
	var need_hours: Variant = 0
	var materials: Dictionary = {}
	var canonical: String = target
	var slot: Variant = null
	var recipe: Variant = null
	if ["restrain", "mount", "embalm", "prune"].has(kind):
		var beast: Variant = s.restraint.beasts.get(target)
		var carcass: Variant = null
		for c: Dictionary in s.restraint.carcasses:
			if c.id == target: carcass = c; break
		var cfg: Variant = ctx.world.get_def("beasts", "beasts/mycelium") if kind == "prune" else load("res://game/ops/crew/restraint.gd").beast_rules(s, ctx, target)
		if cfg == null or (kind == "restrain" and (beast == null or beast.kind != "live")) or (kind == "embalm" and (beast == null or beast.kind != "corpse")) or (kind == "mount" and carcass == null) or (kind == "prune" and not s.restraint.has("myceliumRoom")): return Shared.fail("invalid-beast-job")
		if kind == "prune": canonical = "mycelium"; need_hours = cfg.prune.hours
		else:
			var grade: String
			if carcass != null: grade = carcass.grade
			else:
				var frame: Dictionary = ctx.db.require_def("frame", s.mechs[target].frame)
				if not Result.is_ok(frame): return frame
				grade = frame.value.grade
			var mult: float = cfg.gradeMult.get(grade, 0)
			if mult == 0: return Shared.fail("missing-grade-cost")
			need_hours = cfg[kind].hours * (mult * mult if kind == "mount" else mult)
			materials = {"stock:scrap": cfg[kind].scrap * mult}
			if kind == "mount":
				if ctx.db.get_def("frame", "frame/corpse-" + carcass.species.split("/")[-1]) == null: return Shared.fail("missing-corpse-frame")
				materials["stock:core-" + grade] = 1
	elif ["repair", "rebuild"].has(kind):
		var mech: Variant = s.mechs.get(target)
		var template: Dictionary = part_template(s, ctx, target, input.get("part"))
		if not Result.is_ok(template): return template
		var layer: Variant = input.get("layer")
		if mech == null or template.value == null or layer == null or not (layer is int or layer is float) or not is_finite(layer) or floor(layer) != layer or layer < 0 or layer >= template.value.layers.size() or layer >= mech.parts.get(template.value.id, {}).get("layers", []).size(): return Shared.fail("invalid-repair-target")
		var def: Dictionary = template.value.layers[int(layer)]
		var state: Dictionary = mech.parts[template.value.id].layers[int(layer)]
		var missing: float = max(0, state.get("maxHp", def.hp) - state.hp)
		var rebuild: bool = def.get("structural", false) and state.hp <= 0
		if missing == 0 or rebuild != (kind == "rebuild"): return Shared.fail("invalid-repair-kind")
		var config: Variant = null
		for j: Dictionary in ctx.world.all("job"):
			if j.kind == "repair" and j.get("hoursPerHp", {}).has(def.type): config = j; break
		if config == null or not config.has("hoursPerHp") or not config.has("perHp") or config.get("material", {}).get(def.type, "") == "": return Shared.fail("missing-repair-coefficients")
		var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
		if not Result.is_ok(frame): return frame
		var material: String = "stock:core-" + frame.value.grade if frame.value.get("repairPolicy") == "repair-only" else config.material[def.type]
		need_hours = missing * config.hoursPerHp[def.type] * (config.get("rebuildMult", {}).get("hours", 1) if rebuild else 1)
		materials[material] = missing * config.perHp[def.type] * (config.get("rebuildMult", {}).get("material", 1) if rebuild else 1)
	elif kind == "research":
		var def: Variant = ctx.world.get_def("research", target)
		if def == null: return Shared.fail("unknown-research")
		if s.research.get(def.id, {}).get("done", false): return Shared.fail("research-done")
		if not Research.research_ready(s, ctx, def): return Shared.fail("research-prerequisite")
		canonical = def.id; need_hours = def.cost.techHours; materials = def.consumes.duplicate()
		materials["cash"] = materials.get("cash", 0) + def.cost.coin
	else:
		if input.get("recipe", "") != "": recipe = ctx.world.get_def("job", input.recipe)
		else:
			for j: Dictionary in ctx.world.all("job"):
				if j.kind == kind: recipe = j; break
		if recipe == null or recipe.kind != kind or not recipe.has("needHours"): return Shared.fail("missing-job-recipe")
		need_hours = recipe.needHours; materials = recipe.get("materials", {}).duplicate(); materials["cash"] = materials.get("cash", 0) + recipe.get("coin", 0)
		if kind == "incubate":
			var def: Variant = ctx.db.get_def("person", recipe.get("person", ""))
			if def == null or def.kind != "soul": return Shared.fail("missing-soul-template")
			var queued: int = 0
			for j: Dictionary in s.jobs:
				if j.kind == "incubate": queued += 1
			if s.roster.persons.size() + queued >= s.ship.capacity.berths: return Shared.fail("no-berth")
		else:
			var mech: Variant = s.mechs.get(target)
			var part: Dictionary = part_template(s, ctx, target, input.get("part"))
			if not Result.is_ok(part): return part
			if mech == null or part.value == null or input.get("component", "") == "": return Shared.fail("invalid-install-target")
			var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
			if not Result.is_ok(frame): return frame
			if frame.value.get("repairPolicy") == "repair-only": return Shared.fail("repair-only")
			var component: Variant = null
			for c: Dictionary in s.inventory.components:
				if c.id == input.component: component = c; break
			var def: Variant = ctx.db.get_def("component", component.def) if component != null else null
			if component == null or def == null or (component.get("boundTo", "") != "" and not s.roster.persons.has(component.boundTo)): return Shared.fail("unknown-component")
			for v: Dictionary in part.value.slots:
				if (input.get("slot", "") == "" or input.slot == v.id) and v.type == def.slot and v.size >= def.size: slot = v.id; break
			if slot == null or not mech.parts[part.value.id].components.has(slot): return Shared.fail("no-compatible-slot")
			if kind == "mod" and (recipe.get("result", "") == "" or ctx.db.get_def("component", recipe.result) == null): return Shared.fail("missing-modification-result")
	if not Shared.is_finite_number(need_hours) or need_hours <= 0: return Shared.fail("invalid-job-cost")
	for account: String in materials:
		if not Ledger.is_account(account) or account == "debt" or not Shared.is_finite_number(materials[account]) or materials[account] < 0: return Shared.fail("invalid-job-cost")
	for j: Dictionary in s.jobs:
		if (j.kind == kind and j.target == canonical and j.get("part") == input.get("part") and j.get("layer") == input.get("layer")) or (input.get("component", "") != "" and j.get("component") == input.component): return Shared.fail("job-already-queued")
	var identity: Dictionary = Ids.next_id(s, "job")
	if not Result.is_ok(identity): return identity
	var job: Dictionary = {"id": identity.value, "kind": kind, "target": canonical, "needHours": need_hours, "doneHours": 0, "materials": materials, "paid": false, "priority": priority}
	for field: String in ["part", "layer", "component"]:
		if input.has(field) and (field != "component" or input[field] != ""): job[field] = input[field]
	if slot != null: job["slot"] = slot
	if recipe != null:
		job["recipe"] = recipe.id
		if recipe.has("rejectChance"): job["rejectChance"] = recipe.rejectChance
		if recipe.get("result", "") != "": job["result"] = recipe.result
	s.jobs.append(job)
	return Shared.ok()

static func cmd_reorder(s: Dictionary, _ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var job: Variant = null
	for j: Dictionary in s.jobs:
		if j.id == cmd.job: job = j; break
	if job == null: return Shared.fail("unknown-job")
	if not Shared.is_finite_number(cmd.get("priority")): return Shared.fail("invalid-priority")
	job["priority"] = cmd.priority
	return Shared.ok()

static func workqueue_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/crew/job_daily.gd").workqueue_daily5(s, ctx)
