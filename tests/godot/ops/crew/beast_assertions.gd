extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, actual: Variant) -> bool:
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	var name: String = record.test
	var method: String = record.name
	if method == "admitBeast" and actual == true:
		var id: String = args[2].id
		t.eq(s.restraint.beasts[id].kind, "live", "source admitted beast live")
		t.eq(s.restraint.beasts[id].wear, 0, "source admitted beast no wear")
		t.eq(s.restraint.beasts[id].vitality, 100, "source admitted beast vitality100")
		t.eq(s.hangar.bays.has(id), false, "source captured beast excluded from hangar bays")
		t.eq(s.roster.names[id][0].kind, "registry", "source captured registry name")
		if name.begins_with("捕獲"):
			t.ok(s.roster.names[id][0].name.begins_with("蟲-"), "source insect registry prefix")
			var epithet: Variant = args[3] if args.size() > 3 else null
			if epithet != null and not Undefined.is_undefined(epithet):
				var found: Array = s.roster.names[id].filter(func(n: Dictionary) -> bool: return n.kind == "epithet")
				t.eq(found.size(), 1, "source A beast wild epithet retained")
				if not found.is_empty(): t.eq(found[0].name, epithet, "source epithet text"); t.eq(found[0].by, "wild", "source epithet author")
	if name.begins_with("每日磨損") and method == "restraintDaily5":
		if s.clock.day == 1:
			t.eq(s.restraint.beasts["beast-test"].wear, 3, "source D wear3")
			t.eq(s.restraint.beasts["beast-a"].wear, 15, "source A wear15")
		if s.clock.day == 2: t.eq(s.restraint.beasts["beast-test"].wear, 7.5, "source injury multiplies wear")
		if s.clock.day == 3: t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "WearWarning" and e.payload.get("mech") == "beast-test"), "source wear threshold warning")
		if s.clock.day == 4:
			t.eq(s.pendingChoices[0].choices.size(), 3, "source loose beast three choices")
			t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "BrokeLoose"), "source beast breaks loose event")
	if name.begins_with("restrain job") and method == "workqueueDaily5":
		t.eq(s.restraint.beasts["beast-test"].wear, 0, "source restrain job removes wear")
		t.eq(s.ledger.balances["stock:scrap"], 18, "source restrain costs2 scrap once")
		t.eq(s.jobs.size(), 0, "source completed restraint job removed")
	if name.begins_with("投屍"):
		if method == "cmdDevour": t.eq(s.ledger.balances["stock:flesh"], 3, "source devour costs one flesh")
		if method == "restraintDaily5": t.eq(s.restraint.beasts["beast-test"].vitality, 100 if s.clock.day == 28 else 75, "source first spring loss once per month")
	if name.begins_with("活性歸零") and method == "restraintDaily5":
		var id: String = old.restraint.beasts.keys()[0]
		var slot: int = old.restraint.slots.find(id)
		t.eq(s.restraint.slots[slot], id, "source stiffened beast retains slot")
		t.eq(s.restraint.beasts.has(id), false, "source stiffened live entry removed")
		t.eq(s.restraint.carcasses[0].slot, slot, "source carcass original slot")
		t.eq(s.restraint.carcasses[0].id, id, "source carcass original identity")
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "Stiffened"), "source stiffened event")
	if name.begins_with("mount 無核") and method == "workqueueDaily5":
		if old.ledger.balances["stock:core-D"] == 0 and not old.jobs[0].paid:
			t.eq(s.jobs[0].paid, false, "source no core mount waits unpaid")
			t.eq(s.ledger, old.ledger, "source no core mount preserves ledger")
		elif not old.jobs[0].paid:
			t.eq(s.jobs[0].paid, true, "source mount consumes material once")
			t.eq(s.ledger.balances["stock:core-D"], 0, "source mount consumes core")
			t.eq(s.ledger.balances["stock:scrap"], 10, "source mount consumes20 scrap")
		if s.jobs.is_empty():
			var id: String = s.restraint.slots[0]
			t.eq(s.restraint.beasts[id].kind, "corpse", "source mounted corpse entry")
			t.ok(s.mechs[id].frame.ends_with("frame/corpse-mite"), "source corpse mite frame")
			t.eq(s.mechs[id].pools.has("instinct"), false, "source corpse has no instinct pool")
			t.ok(s.mechs[id].seats.has("pilot"), "source corpse has pilot seat")
			var frame: Dictionary = args[1].db.require_def("frame", s.mechs[id].frame)
			if frame.ok: t.eq(frame.value.burden, 0, "source corpse burden zero")
			t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "Mounted"), "source mounted event")
	if name.begins_with("異形 tide-soak") and method == "restraintDaily5":
		t.eq(s.restraint.beasts["beast-test"].vitality, 80 if s.clock.day == 56 else 100, "source tide soak on blight or anchored node")
	if name.begins_with("菌房"):
		if method == "restraintDaily5":
			t.eq(s.jobs.filter(func(j: Dictionary) -> bool: return j.kind == "prune").size(), 1, "source one monthly pruning job")
			if s.clock.day == 56:
				t.eq(s.restraint.myceliumRoom.layers, 1, "source missed pruning grows one layer once")
				t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "MyceliumOvergrown"), "source mycelium overgrown event")
		if method == "workqueueDaily5": t.eq(s.restraint.myceliumRoom.layers, 0, "source completed prune removes layers")
	return true
