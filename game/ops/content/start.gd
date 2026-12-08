extends RefCounted
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Clock = preload("res://game/ops/state/clock.gd")
const Omens = preload("res://game/ops/state/omens.gd")
const Events = preload("res://game/ops/state/events.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Instantiate = preload("res://game/ops/content/instantiate.gd")
const Places = preload("res://game/ops/world/places.gd")

static func _discard_failed(result: Dictionary, state: Dictionary, world: RefCounted) -> Dictionary:
	# 建立失敗不會回傳此根狀態；建立者仍持有其所有權。
	if not Result.is_ok(result):
		load("res://game/ops/world/actors.gd").forget_state_cache(state, world)
	return result

static func create_ops_ctx(s: Dictionary, db: RefCounted, world: RefCounted) -> Dictionary:
	load("res://game/ops/text/names.gd").register_text_db(world, db)
	return {"db": db, "world": world, "emit": func(type: String, payload: Dictionary = {}) -> Dictionary: return Events.emit(s, type, payload)}

static func _ship_pool(id: String, def: Dictionary) -> Dictionary:
	return {"id": id, "name": id, "min": def.get("min", 0), "max": def.max, "initial": def.initial, "regen": def.get("regen", 0), "capKind": def.get("capKind", "hard"), "inverted": false, "bands": []}

static func new_campaign(db: RefCounted, world: RefCounted, start_id: String, seed: Variant) -> Dictionary:
	var required: Dictionary = world.require_def("start", start_id)
	if not Result.is_ok(required):
		return required
	var start: Dictionary = required.value
	var sh: Dictionary = world.require_def("ship", start.ship)
	if not Result.is_ok(sh):
		return sh
	var ship: Dictionary = sh.value; var calendar: Variant = null
	if start.get("calendar"):
		var c: Dictionary = world.require_def("calendar", start.calendar)
		if not Result.is_ok(c):
			return c
		calendar = c.value
	else:
		var list: Array = world.all("calendar")
		if not list.is_empty():
			calendar = list[0]
	if calendar == null:
		return Result.failure("缺少開局曆")
	var nd := Places.require_place({"places": {}}, {"world": world}, start.place)
	if not Result.is_ok(nd):
		return nd
	var node: Dictionary = nd.value
	var sky := Clock.sky_at(start.day, calendar, world.all("omen"))
	if not Result.is_ok(sky):
		return sky
	var pools := Instantiate.instantiate_pools([_ship_pool("fuel", ship.fuel), _ship_pool("hull", ship.hull)], {})
	if not Result.is_ok(pools):
		return pools
	if start.persons.size() > ship.capacity.berths or start.mechs.size() > ship.capacity.mechBays:
		return Result.failure("開局超出船容量")
	var rng := Rng.create_rng(seed)
	if not Result.is_ok(rng):
		return rng
	var loc: Dictionary = load("res://game/ops/war/loc.gd").loc_at({"world": world}, node.map, node.at)
	if not Result.is_ok(loc):
		return loc
	var maps: Dictionary = {}; var rooms: Dictionary = {}; var flags: Dictionary = {}
	for m in world.all("map"):
		maps[m.id] = {"blight": {}, "known": {}}
	for room in ship.rooms:
		rooms[room] = {"persons": [], "items": []}
	for flag in start.flags:
		flags[flag] = 1
	var bays: Array = []; bays.resize(int(ship.capacity.mechBays)); bays.fill(null)
	var slots: Array = []; slots.resize(int(ship.capacity.restraintSlots)); slots.fill(null)
	var s := {"version": 2, "clock": sky.value.clock, "rng": rng.value, "pressure": start.get("pressure", 0), "places": {}, "maps": maps, "patches": {}, "actors": {}, "rifts": {}, "factions": {}, "ship": {"frame": ship.id, "pos": loc.value, "mpCarry": 0, "drifting": false, "rooms": rooms, "capacity": ship.capacity.duplicate(), "fuel": pools.value.fuel, "hull": pools.value.hull, "upgrades": []}, "roster": {"persons": {}, "employment": {}, "trust": {}, "mastery": {}, "names": {}, "dead": []}, "hangar": {"bays": bays, "dormant": []}, "restraint": {"slots": slots, "beasts": {}, "carcasses": []}, "mechs": {}, "inventory": {"components": [], "mechs": [], "relics": [], "tickets": {"airstrike": start.tickets.get("airstrike", 0), "restraint": start.tickets.get("restraint", 0)}}, "ledger": {"entries": [], "balances": {"cash": 0, "debt": 0}}, "research": {}, "jobs": [], "contracts": {}, "pendingChoices": [], "pendingTicks": 0, "lore": [], "flags": flags, "log": [], "idCounter": 0, "effectCounter": 0, "calendar": calendar.id, "techHours": 0, "pendingContracts": [], "pendingEvents": []}
	Omens.sync_omen_flags(s.flags, sky.value.omens)
	for def in Places.all_places(s, {"world": world}):
		s.places[def.id] = {"def": def.id, "wreckage": [], "flags": []}
		if def.id == node.id:
			s.places[def.id]["lastVisit"] = start.day
	for def in world.all("faction-ops"):
		s.factions[def.id] = {"def": def.id, "rep": 0, "scaleNow": def.scale, "territoryNow": def.territory.duplicate(), "alive": true, "memory": []}
	for def in world.all("research"):
		s.research[def.id] = {"def": def.id, "hoursDone": 0, "coinPaid": false, "done": false}
	for entry in start.persons:
		var def: String = entry if entry is String else entry.def
		var id := Ids.next_id(s, "person")
		if not Result.is_ok(id):
			return id
		var person := Instantiate.instantiate_person(db, id.value, def)
		if not Result.is_ok(person):
			return person
		s.roster.persons[id.value] = person.value
		var named: Dictionary = load("res://game/ops/crew/names.gd").register_person_name(s, {"db": db, "world": world}, id.value)
		if not Result.is_ok(named):
			return named
		var terms: Variant = start.get("employment") if entry is String else entry
		if terms == null:
			return Result.failure("開局人物缺少僱用條件：%s" % def)
		s.roster.employment[id.value] = {"since": start.day, "wage": terms.wage, "owed": 0, "mood": 0, "role": terms.role}
		if person.value.will.get("soulTree"):
			var d: Dictionary = db.require_def("person", def)
			if not Result.is_ok(d):
				return d
			var tree: Variant = null
			if d.value.growth.has("tree"):
				var tr: Dictionary = db.require_def("soultree", d.value.growth.tree)
				if not Result.is_ok(tr):
					return tr
				tree = tr.value
			var nodes: Array = entry.soulNodes.duplicate() if entry is Dictionary and entry.has("soulNodes") else []
			if not (entry is Dictionary and entry.has("soulNodes")) and tree != null:
				for n in tree.nodes:
					if n.perk in d.value.perks:
						nodes.append(n.id)
			person.value.will.soulTree["nodes"] = nodes; s.roster.trust[id.value] = {}; s.roster.mastery[id.value] = {}
			for n in nodes:
				s.roster.mastery[id.value][n] = 0
		var room: String = "hangar" if terms.role == "technician" else "galley"
		if s.ship.rooms.has(room):
			s.ship.rooms[room].persons.append(id.value)
	for index in start.mechs.size():
		var entry: Variant = start.mechs[index]; var frame: String = entry if entry is String else entry.frame
		var id := Ids.next_id(s, "mech")
		if not Result.is_ok(id):
			return id
		var mech := Instantiate.instantiate_mech(db, id.value, frame, {} if entry is String else entry.get("components", {}))
		if not Result.is_ok(mech):
			return mech
		s.mechs[id.value] = mech.value; s.hangar.bays[index] = id.value; s.inventory.mechs.append(id.value)
		if s.ship.rooms.has("hangar"):
			s.ship.rooms.hangar.items.append(id.value)
		var f: Dictionary = db.require_def("frame", frame)
		if not Result.is_ok(f):
			return f
		if f.value.cls == "ancient":
			s.hangar.dormant.append(id.value)
	var ctx := create_ops_ctx(s, db, world)
	var event: Dictionary = ctx.emit.call("CampaignStarted", {"start": start.id, "seed": seed})
	if not Result.is_ok(event):
		return event
	var ref := Events.event_ref(event.value)
	for account in ["cash", "debt"]:
		var posted := Ledger.post(s, ctx, {"account": account, "delta": start[account], "reason": "opening", "ref": ref})
		if not Result.is_ok(posted):
			return posted
	var stocks: Array = start.stocks.keys(); stocks.sort()
	for account in stocks:
		if not account.begins_with("stock:"):
			return Result.failure("開局 stocks 非存量帳：%s" % account)
		var posted := Ledger.post(s, ctx, {"account": account, "delta": start.stocks[account], "reason": "opening", "ref": ref})
		if not Result.is_ok(posted):
			return posted
		if not posted.value:
			return Result.failure("開局存量不可負：%s" % account)
	var initialized := _init_world(s, ctx, start, seed)
	return Result.success(s) if Result.is_ok(initialized) else _discard_failed(initialized, s, world)

static func _init_world(s: Dictionary, ctx: Dictionary, start: Dictionary, seed: Variant) -> Dictionary:
	var patches: GDScript = load("res://game/ops/world/patches.gd"); var rifts: GDScript = load("res://game/ops/world/rifts.gd")
	for input in start.get("rifts", []):
		var site := Places.require_place(s, ctx, input.site)
		if not Result.is_ok(site):
			return site
		var id: Dictionary = Result.success(input.id) if input.has("id") else Ids.next_id(s, "rift")
		if not Result.is_ok(id):
			return id
		var loc: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, site.value.map, site.value.at)
		if not Result.is_ok(loc):
			return loc
		var next: Dictionary = Result.success(input.nextCheck) if input.has("nextCheck") else rifts.next_spring(s, ctx)
		if not Result.is_ok(next):
			return next
		var rift := {"id": id.value, "site": site.value.id, "at": loc.value, "family": input.family, "width": input.width, "phase": input.phase, "openedDay": input.get("openedDay", s.clock.day), "anchorAge": input.anchorAge, "patches": [], "fedCount": input.get("fedCount", 0), "nextCheck": next.value}
		s.rifts[id.value] = rift
		var def: Dictionary = rifts.rift_definition(ctx, rift)
		if not Result.is_ok(def):
			return def
		if rift.phase == "anchored" and def.value.get("anchor"):
			rift["anchor"] = def.value.anchor
		if rift.phase != "closed":
			var core: Dictionary = patches.ensure_core(s, ctx, rift, 2 if "core-city" in site.value.tags else 1 if rift.phase == "anchored" else 0)
			if not Result.is_ok(core):
				return core
			for n in int(input.get("prePatches", 0)):
				var grown: Dictionary = patches.grow_patch(s, ctx, rift)
				if not Result.is_ok(grown):
					return grown
				if grown.value == null:
					break
	for task in [["world/lords", "init_named_lords", [s, ctx, start.id, seed]], ["world/blight", "rebuild_blight_index", [s]], ["war/state", "init_war", [s, ctx, seed]], ["world/actors", "init_actors", [s, ctx]], ["world/fog", "refresh_fog", [s, ctx]]]:
		var script: GDScript = load("res://game/ops/%s.gd" % task[0])
		var result: Dictionary = Callable(script, task[1]).callv(task[2])
		if not Result.is_ok(result):
			return result
	return Result.success(null)

static func begin_campaign(db: RefCounted, world: RefCounted, start_id: String, seed: Variant) -> Dictionary:
	var result := new_campaign(db, world, start_id, seed)
	if not Result.is_ok(result):
		return result
	var start: Dictionary = world.require_def("start", start_id)
	if not Result.is_ok(start):
		return _discard_failed(start, result.value, world)
	for id in start.value.get("events", []):
		var e: Dictionary = world.require_def("event", id)
		if not Result.is_ok(e):
			return _discard_failed(e, result.value, world)
		result.value.pendingEvents.append(e.value.id)
	var offered: Dictionary = load("res://game/ops/time/tick.gd").queued_events(result.value, create_ops_ctx(result.value, db, world))
	return result if Result.is_ok(offered) else _discard_failed(offered, result.value, world)
