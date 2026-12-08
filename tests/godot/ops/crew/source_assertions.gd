extends RefCounted

const Shared = preload("res://game/ops/crew/shared.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Workqueue = preload("res://game/ops/crew/workqueue.gd")
static var _determinism: Dictionary = {}

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, actual: Variant) -> bool:
	var name: String = record.test
	var method: String = record.name
	if args.is_empty() or not args[0] is Dictionary or not args[0].has("roster"): return true
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	if method.begins_with("cmd") and actual is Dictionary and not actual.get("ok", false): t.eq(s, old, "source rejected crew command preserves full state")
	if name.begins_with("wages：全團等比例") and method == "ledgerDaily6":
		for e: Dictionary in s.roster.employment.values():
			t.eq(e.owed, e.wage / 56.0, "source proportional half wage arrears")
			t.eq(e.mood, -1, "source owed wage mood minus1")
		_compare_runs(t, name, s)
	if name.begins_with("wages：只有大潮") and method == "ledgerDaily6":
		var cfg: Dictionary = Shared.rules(args[1])
		if not cfg.ok: t.ok(false, "source wage config available"); return true
		t.eq(s.ledger.balances.debt, old.ledger.balances.debt * (1 + cfg.value.interestRate) if s.clock.day == 28 else old.ledger.balances.debt, "source monthly interest boundary")
		t.eq(s.log.filter(func(e: Dictionary) -> bool: return e.type == "InterestPosted").size(), 1 if s.clock.day == 28 else 0, "source interest occurs only once")
	if name.begins_with("wages：cmdPay") and method == "cmdPay" and actual.get("ok", false):
		t.eq(s.ledger.entries.size(), old.ledger.entries.size() + 2, "source debt pay has two entries")
		t.eq(s.ledger.balances.cash, old.ledger.balances.cash - 100, "source debt payment cash minus100")
		t.eq(s.ledger.balances.debt, old.ledger.balances.debt - 100, "source debt payment principal minus100")
		t.eq(s.ledger.entries[-2].counter, "debt", "source payment cash counter")
		t.eq(s.ledger.entries[-1].counter, "cash", "source payment debt counter")
	if name.begins_with("workqueue：材料不足") and method == "workqueueDaily5":
		t.eq(s.jobs[0].paid, false, "source insufficient materials never pay")
		t.eq(s.jobs[0].doneHours, 0, "source insufficient materials never progress")
		t.eq(s.ledger, old.ledger, "source insufficient materials preserve ledger")
	if name.begins_with("workqueue：每日工時") and method == "workqueueDaily5":
		var research: Dictionary = s.jobs.filter(func(j: Dictionary) -> bool: return j.kind == "research")[0]
		t.eq(research.doneHours, 8 if old.jobs.size() == s.jobs.size() else 11, "source reordered research receives correct remainder")
		if s.jobs.size() == 1:
			var repair: Dictionary = old.jobs.filter(func(j: Dictionary) -> bool: return j.kind == "repair")[0]
			t.eq(s.mechs[repair.target].parts.torso.layers[0].hp, 60, "source priority repair restores torso")
	if name.begins_with("workqueue：structure") and method == "workqueueDaily5" and s.jobs.is_empty():
		t.eq(s.mechs["mech-9"].parts["right-arm"].layers[1].hp, 35, "source structural rebuild restores35")
		t.eq(s.mechs["mech-9"].parts["right-arm"].broken, false, "source structural rebuild clears broken")
		t.eq(s.ledger.balances["stock:scrap"], 0, "source rebuild exact scrap cost")
	if name.begins_with("workqueue：結構歸零") and method == "cmdQueue":
		var input: Dictionary = args[2].job
		var template: Dictionary = Workqueue.part_template(s, args[1], input.target, input.part)
		if template.ok:
			var def: Dictionary = template.value.layers[int(input.layer)]
			for coefficient: Dictionary in args[1].world.all("job"):
				if coefficient.get("hoursPerHp", {}).has(def.type):
					t.eq(s.jobs[0].needHours, def.hp * coefficient.hoursPerHp[def.type] * 3, "source structural rebuild hours triple")
					t.eq(s.jobs[0].materials[coefficient.material[def.type]], def.hp * coefficient.perHp[def.type] * 2, "source structural rebuild material double")
					break
	if name.begins_with("soul：科研") and method == "openSoulNode" and actual.get("ok", false):
		var soul: String = args[2]
		t.eq(s.roster.mastery[soul]["heart-1"], 0, "source opened soul node starts zero mastery")
		t.ok(s.roster.persons[soul].will.soulTree.nodes.has("heart-1"), "source researched heart node is open")
		var research: Dictionary = args[1].world.require_def("research", "research/soul-heart")
		if research.ok:
			t.eq(s.research[research.value.id].done, true, "source soul research completed")
			t.eq(s.ledger.balances.cash, 1200 - research.value.cost.coin, "source soul research coin paid exactly once")
	if name.begins_with("soul：每天限") and method == "soulDaily5":
		var pair_id: String = old.crew.companions.keys()[0]
		var pair: Dictionary = old.crew.companions[pair_id]
		t.ok(s.roster.mastery[pair_id]["calc-1"] <= 1, "source companionship mastery never above1")
		if s.clock.day == 30:
			t.eq(s.roster.mastery[pair_id]["calc-1"], 1, "source day30 mastery complete")
			t.eq(s.roster.trust[pair_id][pair.by], 30, "source30 companionship trust")
			t.eq(s.roster.persons[pair_id].will.soulTree.companionship, 30, "source30 companionship sessions")
	if name.begins_with("names：喚成功"):
		if method == "cmdWake":
			t.eq(s.pendingChoices.size(), 1, "source wake creates one prompt")
			t.eq(s.pendingChoices[0].choices.size(), 4, "source wake three candidates plus custom")
			var candidates: Dictionary = {}
			for c: Dictionary in s.pendingChoices[0].choices.slice(0, 3): candidates[c.text] = true
			t.eq(candidates.size(), 3, "source wake candidate uniqueness")
			t.eq(s.crew.bonds[args[2].shell].person, args[2].by, "source wake binds pilot")
		if method == "applyName":
			t.eq(s.roster.names[args[2]], [{"name": "守望者", "by": args[3], "day": s.clock.day, "kind": "title"}], "source custom ancient title")
			t.eq(s.pendingChoices.size(), 0, "source naming consumes prompt")
			t.eq(s.log[-1].type, "Named", "source naming event")
			t.eq(s.log[-1].payload, {"mech": args[2], "by": args[3], "index": 0}, "source naming event payload")
	if name.begins_with("recruit："):
		if method == "cmdHire" and actual.get("ok", false):
			var candidate: Dictionary = old.crew.candidates[args[2].candidate]
			t.eq(s.roster.persons.size(), old.roster.persons.size() + 1, "source hire adds one person")
			t.eq(s.ledger.balances.cash, old.ledger.balances.cash - candidate.fee, "source hire fee exact")
			if name.contains("候選決定性"): _compare_runs(t, name, s)
		if method == "recruitsDaily7" and name.contains("定義不重複"):
			var seen: Dictionary = {}
			for p: Dictionary in s.roster.persons.values(): seen[p.def] = true
			var dhaka: Dictionary = args[1].world.require_def("recruit", "recruit/dhaka")
			var dhaka_count: int = 0
			for c: Dictionary in s.crew.candidates.values():
				t.eq(seen.has(c.person.def), false, "source roster and candidate definitions unique")
				seen[c.person.def] = true
				if dhaka.ok and c.pool == dhaka.value.id: dhaka_count += 1
			t.eq(dhaka_count, 0, "source exhausted Dhaka recruit pool remains empty")
	if name.begins_with("debt："):
		if load("res://tests/godot/ops/crew/debt_assertions.gd").check(t, record, args, before, actual) != true: t.ok(false, "source debt assertions completed")
	if name.contains("拘束") or name.contains("磨損") or name.contains("flesh") or name.contains("Stiffened") or name.contains("mount ") or name.contains("tide-soak") or name.contains("菌房") or name.begins_with("restrain job"):
		if load("res://tests/godot/ops/crew/beast_assertions.gd").check(t, record, args, before, actual) != true: t.ok(false, "source beast assertions completed")
	if method == "cockpitGrowth":
		if load("res://tests/godot/ops/crew/cockpit_assertions.gd").check(t, record, args, before, actual) != true: t.ok(false, "source cockpit assertions completed")
	if method in ["cmdPay", "ledgerDaily6", "workqueueDaily5", "cmdHire", "debtMonth", "cmdPayDebt", "cmdBorrow", "cmdDevour"]:
		t.eq(Ledger.check_ledger(s), [], "source crew ledger reconciles")
	return true

static func _compare_runs(t: RefCounted, name: String, s: Dictionary) -> void:
	if not _determinism.has(name): _determinism[name] = s.duplicate(true)
	else: t.eq(s, _determinism[name], "source full-state repeat/order determinism " + name)
