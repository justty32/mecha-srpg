extends RefCounted

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")

static func workqueue_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var attrs: Array = ctx.db.registries.attrs.keys(); attrs.sort()
	var craft: Variant = null
	for id: String in attrs:
		if id == "craft" or ctx.db.registries.attrs[id].get("tags", []).has("craft"): craft = id; break
	var def: Dictionary = ctx.world.require_def("job", "job/repair")
	if not Result.is_ok(def): return def
	var base: float = def.value.get("technicianHours", 0)
	var ids: Array = s.roster.employment.keys(); ids.sort()
	for id: String in ids:
		if s.roster.employment[id].role == "technician": s["techHours"] += s.roster.persons.get(id, {}).get("attrsBase", {}).get(craft, 0) if craft != null else base
	var owed: float = min(s.techHours, s.flags.get("restraintHoursOwed", 0))
	if owed != 0: s["techHours"] -= owed; s.flags["restraintHoursOwed"] -= owed
	var done: Array = []
	var jobs: Array = s.jobs.duplicate()
	jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id if a.priority == b.priority else a.priority < b.priority)
	for job: Dictionary in jobs:
		if s.techHours <= 0: break
		if job.kind == "incubate" and s.roster.persons.size() >= s.ship.capacity.berths: continue
		if job.kind == "mount":
			var exists: bool = false
			for c: Dictionary in s.restraint.carcasses:
				if c.id == job.target: exists = true; break
			if not exists: continue
		elif not ["research", "incubate", "prune"].has(job.kind) and not s.mechs.has(job.target): continue
		if s.flags.get("molting:" + job.target, 0): continue
		if not job.paid:
			var accounts: Array = job.materials.keys(); accounts.sort()
			var enough: bool = true
			for a: String in accounts:
				if s.ledger.balances.get(a, 0) < job.materials[a]: enough = false; break
			if not enough: continue
			for account: String in accounts:
				var spent: Dictionary = Shared.expense(s, ctx, account, job.materials[account], "JobStarted", {"job": job.id})
				if not Result.is_ok(spent): return spent
			job["paid"] = true
		var hours: float = min(s.techHours, job.needHours - job.doneHours)
		job["doneHours"] += hours; s["techHours"] -= hours
		if job.kind == "research":
			if not s.research.has(job.target): s.research[job.target] = {"def": job.target, "hoursDone": 0, "coinPaid": false, "done": false}
			s.research[job.target]["hoursDone"] = job.doneHours; s.research[job.target]["coinPaid"] = true
		if job.doneHours >= job.needHours:
			var finished: Dictionary = load("res://game/ops/crew/job_finish.gd").finish_job(s, ctx, job)
			if not Result.is_ok(finished): return finished
			done.append(job.id)
	s["jobs"] = s.jobs.filter(func(j: Dictionary) -> bool: return not done.has(j.id)); s["techHours"] = 0
	return Result.success(null)
