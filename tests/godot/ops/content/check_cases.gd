extends RefCounted
const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/ops/content/load.gd")
const Check = preload("res://game/ops/content/check.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Omens = preload("res://game/ops/state/omens.gd")
const Clock = preload("res://game/ops/state/clock.gd")
const Ids = preload("res://game/core/ids.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")

static func run(t: RefCounted, db: RefCounted, world: RefCounted) -> bool:
	var group := "all"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ops-checker-group="): group = arg.trim_prefix("--ops-checker-group=")
	if group not in ["all", "validator", "loader"]: t.ok(false, "known checker group"); return false
	if group == "loader": return _loader_cases(t, db, world)
	print("OPS_CHECK validators begin")
	t.eq(Check.check_world(db, world), {"errors": [], "warnings": []}, "complete base checker exact")
	var original: Variant = world.get_def("place", "place/dhaka")
	var place_list: Array = world.all("place"); place_list.clear()
	t.eq(world.all("place").size(), 10, "all array cannot pollute DB")
	t.ok(original.is_read_only(), "definition immutable")
	var pack_copy := _world_pack(world)
	if not pack_copy.ok: t.ok(false, "checker world pack clone"); return false
	var pack: Dictionary = pack_copy.value
	var base_patterns := {"lane": "missing reference base:place/missing", "event": "missing reference base:event/missing", "account": "invalid account gold", "obsolete": "obsolete"}
	for kind in ["lane", "event", "account", "obsolete"]:
		var copied := Clone.clone_value(pack)
		if not copied.ok: t.ok(false, "checker mutation clone"); return false
		var bad: Dictionary = copied.value
		match kind:
			"lane": bad.files["world/lanes/selene.json"]["b"] = "place/missing"
			"event": bad.files["world/events/ruin-entry.json"].choices[0]["next"] = "event/missing"
			"account": bad.files["world/actions/post-clear.json"]["effects"] = [{"ledger": {"account": "gold", "delta": 1, "reason": "bad"}}]
			"obsolete": bad.files["world/campaign-start/default.json"].erase("place"); bad.files["world/campaign-start/default.json"]["node"] = "node/dhaka"
		print("OPS_CHECK case ", kind)
		var loaded := _fast_world(db, world, bad); var checked := Check.check_world(loaded.db, loaded.world)
		t.ok(RegEx.create_from_string(base_patterns[kind]).search("\n".join(checked.errors)) != null, "checker original error pattern " + kind)
		t.eq(Check.check_world(db, world).errors, [], "checker repaired " + kind)
	var fixture := Files.read_pack_dir("res://tests/godot/ops/fixtures/grid40")
	var good := Loader.load_world_packs([fixture]); t.eq(good.errors, [], "grid40 source fixture loader valid")
	if good.db == null or good.world == null: return false
	t.eq(Check.check_world(good.db, good.world).errors, [], "grid40 fixture valid")
	var patterns := {"base_length": "row length", "base_count": "base row count", "base_glyph": "base unknown glyph",
		"region_length": "row length", "region_count": "region row count", "region_glyph": "region unknown glyph",
		"terrain": "missing (reference|wterrain).*missing", "at": "outside map", "footprint": "outside map",
		"cloudwall": "forbidden terrain.*cloudwall", "tidesea": "forbidden terrain.*tidesea", "footprint_cloudwall": "forbidden terrain.*cloudwall",
		"both_blocked": "forbidden terrain.*plain", "lane_a": "missing reference.*place/missing", "lane_b": "missing reference.*place/missing",
		"dark": "requires a place on a charted cell", "rect": "requires a place on a charted cell", "overlap": "footprint overlaps"}
	for name: String in patterns:
		print("OPS_CHECK grid ", name)
		var copied := Clone.clone_value(fixture)
		if not copied.ok: t.ok(false, "checker grid fixture clone"); return false
		var bad: Dictionary = copied.value; var map: Dictionary = bad.files["world/maps/test40.json"]; var city: Dictionary = bad.files["world/places/city.json"]; var moon: Dictionary = bad.files["world/maps/test-moon.json"]
		match name:
			"base_length": map.base.rows[0] = ".39"
			"base_count": map.base.rows.pop_back()
			"base_glyph": map.base.rows[0] = "?40"
			"region_length": map.region.rows[0] = "a39"
			"region_count": map.region.rows.pop_back()
			"region_glyph": map.region.rows[0] = "?40"
			"terrain": map.legend["."] = "wterrain/missing"
			"at": city.at["x"] = -1; city["footprint"] = [{"x": 3, "y": 3}]
			"footprint": city["footprint"] = [{"x": 40, "y": 3}]
			"cloudwall": city["at"] = {"x": 17, "y": 9}; city["size"] = 1
			"tidesea": city["at"] = {"x": 28, "y": 3}; city["size"] = 1
			"footprint_cloudwall": city["footprint"] = [{"x": 17, "y": 9}]
			"both_blocked": bad.files["world/wterrains/plain.json"]["airCost"] = null; bad.files["world/wterrains/plain.json"]["groundCost"] = null
			"lane_a": bad.files["world/lanes/moon.json"]["a"] = "place/missing"
			"lane_b": bad.files["world/lanes/moon.json"]["b"] = "place/missing"
			"dark": moon["darkRects"] = []
			"rect": moon["fog"] = "charted"; moon["darkRects"] = [{"x": 0, "y": 0, "w": 12, "h": 12}]
			"overlap": bad.files["world/places/ruin.json"]["at"] = {"x": 4, "y": 4}
		var loaded := Loader.load_world_packs([bad]); t.eq(loaded.errors, [], "grid mutation passes original loader " + name)
		if loaded.db == null or loaded.world == null: return false
		var checked := Check.check_world(loaded.db, loaded.world)
		t.ok(RegEx.create_from_string(patterns[name]).search("\n".join(checked.errors)) != null, "grid checker exact source error pattern " + name)
		t.eq(Check.check_world(good.db, good.world).errors, [], "grid checker repaired " + name)
	var port_copy := Clone.clone_value(fixture)
	if not port_copy.ok: t.ok(false, "port and cross-map positive clone"); return false
	port_copy.value.files["world/places/port.json"]["at"] = {"x": 28, "y": 3}
	port_copy.value.files["world/places/moon.json"]["at"] = port_copy.value.files["world/places/city.json"].at.duplicate()
	var allowed := Loader.load_world_packs([port_copy.value])
	t.eq(allowed.errors, [], "port on tidal sea and cross-map footprint loader")
	if allowed.db == null or allowed.world == null: return false
	t.eq(Check.check_world(allowed.db, allowed.world).errors, [], "port may occupy sea and different maps may share footprint coordinates")
	for field in ["kind", "mp"]:
		var copied := Clone.clone_value(pack)
		if not copied.ok: t.ok(false, "checker actor clone"); return false
		var bad: Dictionary = copied.value; bad.files["world/actors/patrol.json"][field] = "unknown" if field == "kind" else 0
		print("OPS_CHECK actor ", field)
		var loaded := _fast_world(db, world, bad); t.ok(not Check.check_world(loaded.db, loaded.world).errors.is_empty(), "actor validator rejects " + field)
		t.eq(Check.check_world(db, world).errors, [], "actor validator repairs " + field)
	var encounter_copy := Clone.clone_value(world.get_def("encounter", "encounter/league-blight-checkpoint"))
	if not encounter_copy.ok: t.ok(false, "checker encounter clone"); return false
	var encounter: Dictionary = encounter_copy.value
	encounter["units"] = [{"frame": "frame/union-fr7", "pilots": ["person/adewale-balogun"], "components": {"left-weapon": "component/mx-iron-repeater"}}]
	for label in ["core", "crew", "frame", "frame_kind", "pilot", "pilot_kind", "component", "slot", "slot_type", "faction", "faction_kind"]:
		var copied := Clone.clone_value(encounter)
		if not copied.ok: t.ok(false, "checker bad encounter clone"); return false
		var bad: Dictionary = copied.value
		match label:
			"core": bad.units[0]["core"] = "false"
			"crew": bad.units[0]["crew"] = "soul"
			"frame": bad.units[0]["frame"] = "frame/missing"
			"frame_kind": bad.units[0]["frame"] = "person/adewale-balogun"
			"pilot": bad.units[0]["pilots"] = ["person/missing"]
			"pilot_kind": bad.units[0]["pilots"] = ["frame/union-fr7"]
			"component": bad.units[0]["components"] = {"left-weapon": "component/missing"}
			"slot": bad.units[0]["components"] = {"nowhere": "component/mx-iron-repeater"}
			"slot_type": bad.units[0]["components"] = {"cockpit": "component/mx-iron-repeater"}
			"faction": bad["faction"] = "faction/missing"
			"faction_kind": bad["faction"] = "person/adewale-balogun"
		var bad_world := WorldDB.create_world_db(world.packs, {"encounter": {bad.id: bad}})
		var good_world := WorldDB.create_world_db(world.packs, {"encounter": {encounter.id: encounter}})
		if not bad_world.ok or not good_world.ok: t.ok(false, "encounter fixture factory"); return false
		t.ok(not Check.check_world(db, bad_world.value).errors.is_empty(), "encounter validator negative " + label)
		t.eq(Check.check_world(db, good_world.value).errors, [], "encounter validator repaired " + label)
	for id in ["encounter/missing", "frame/union-fr7"]:
		var copied := Clone.clone_value(world.get_def("contract", "contract/clear"))
		if not copied.ok: t.ok(false, "checker contract clone"); return false
		var contract: Dictionary = copied.value; contract["encounter"] = [id]
		var factions: Dictionary = {}
		for f in world.all("faction-ops"): factions[f.id] = f
		var bad_world := WorldDB.create_world_db(world.packs, {"contract": {contract.id: contract}, "encounter": {encounter.id: encounter}, "faction-ops": factions})
		if not bad_world.ok: t.ok(false, "contract bad fixture factory"); return false
		t.ok(Check.check_world(db, bad_world.value).errors.any(func(e: String) -> bool: return e.begins_with(contract.id)), "contract encounter reference rejected " + id)
		contract["encounter"] = [encounter.id]
		var good_world := WorldDB.create_world_db(world.packs, {"contract": {contract.id: contract}, "encounter": {encounter.id: encounter}, "faction-ops": factions})
		if not good_world.ok: t.ok(false, "contract good fixture factory"); return false
		t.eq(Check.check_world(db, good_world.value).errors.filter(func(e: String) -> bool: return e.begins_with(contract.id)), [], "contract encounter reference repaired " + id)
	var cal: Dictionary = world.get_def("calendar", "calendar/tide"); var defs: Array = world.all("omen")
	var grand: Array = []; var greats := 0
	for day in 10 * 13 * 28:
		var sky := Clock.clock(day, cal, defs)
		if not sky.ok: t.ok(false, "base sky valid"); return false
		if sky.value.tide >= 3: greats += 1
		if sky.value.tide == 4: grand.append("%s/%s" % [int(sky.value.month), int(sky.value.dom)])
	t.eq(grand, ["40/1"], "grand syzygy only scheduled month40 day1")
	t.ok(greats >= 20 and greats <= 30, "two or three great tides per year")
	var doms: Dictionary = {}
	for day in 40 * 13 * 28:
		if Omens.omens(day, cal, defs).any(func(id: String) -> bool: return id.ends_with("omen/perigee")) and Omens.stage(day % int(cal.daysPerMonth) + 1, cal) == "spring": doms[day % int(cal.daysPerMonth) + 1] = true
	var sorted: Array = doms.keys(); sorted.sort(); t.eq(sorted, [1, 15], "perigee alternates new and full moon")
	for kind in ["frame", "cycle", "holder", "filter"]:
		var copied := Clone.clone_value(pack)
		if not copied.ok: t.ok(false, "checker war clone"); return false
		var bad: Dictionary = copied.value
		match kind:
			"frame":
				for frame in db.all("frame"):
					if frame.cls == "ancient": bad.files["world/models/union-fr7.json"]["frame"] = frame.id; break
			"cycle": bad.files["world/models/union-fr7.json"]["requires"] = ["model/union-fr7"]
			"holder":
				for path in bad.files:
					if path.begins_with("world/lineages/") and bad.files[path].source != "generic": bad.files[path]["holder"] = "faction-ops/dead-holder"; break
			"filter":
				for list in bad.files["world/markets/war-armory.json"].lists:
					if list.get("filters", []).size() > 0: list.filters[0].filter["lineage"] = "lineage/missing"; break
		print("OPS_CHECK war ", kind)
		var loaded := _fast_world(db, world, bad)
		t.ok(not Check.check_world(loaded.db, loaded.world).errors.is_empty(), "war content validator rejects " + kind)
		t.eq(Check.check_world(db, world).errors, [], "war content validator repairs " + kind)
	var bad_omens: Dictionary = {}
	for name in ["frac", "never", "dom", "ref", "kind"]:
		var d := {"id": "base:omen/" + name, "layer": "moon", "effects": [], "tags": []}
		match name:
			"frac": d["cycle"] = {"periodMonths": 1.01, "offsetDays": 0, "durationDays": 1}
			"never": d["layer"] = "distance"; d["cycle"] = {"periodMonths": 1, "offsetDays": 3, "durationDays": 1}; d["tideDelta"] = 1
			"dom": d["layer"] = "scripted"; d["at"] = [{"month": 1, "dom": 29}]
			"ref": d["layer"] = "scripted"; d["at"] = [{"month": 1, "dom": 1}]; d["emerge"] = {"requires": ["omen/missing"], "layer": "sky", "min": 3}
			"kind": d["cycle"] = {"periodMonths": 1, "offsetDays": 0, "durationDays": 1}; d["effects"] = [{"kind": "nope"}]
		bad_omens[d.id] = d
	var omen_world := WorldDB.create_world_db(world.packs, {"calendar": {cal.id: cal}, "omen": bad_omens})
	if not omen_world.ok: t.ok(false, "omen fixture factory"); return false
	var omen_errors := Check.omen_errors(omen_world.value)
	for name in ["frac", "never", "dom", "ref", "kind"]:
		t.ok(omen_errors.any(func(e: String) -> bool: return e.begins_with("base:omen/" + name)), "omen invalid cycle detected " + name)
	t.eq(Check.omen_errors(world), [], "omen invalid cycles repaired")
	if group == "all": t.eq(_loader_cases(t, db, world), true, "real world loader cases complete")
	return true


static func _path(kind: String, name: String) -> String:
	if kind == "keymap": return "world/keymap-ops.json"
	if kind in ["calendar", "ship", "affinity"]: return "world/" + kind + ".json"
	for folder in Loader.WORLD_FOLDERS:
		if Loader.WORLD_FOLDERS[folder] == kind: return "world/" + folder + "/" + name + ".json"
	return ""

static func _world_pack(world: RefCounted) -> Dictionary:
	var files: Dictionary = {}
	for kind in Loader.WORLD_KINDS:
		for def in world.all(kind):
			var parsed: Variant = Ids.parse_id(def.id)
			var copied := Clone.clone_value(def)
			if not copied.ok: return copied
			files[_path(kind, parsed.name)] = copied.value
	return Result.success({"root": "validator-only-normalized-world", "files": files})

static func _fast_world(db: RefCounted, world: RefCounted, pack: Dictionary) -> Dictionary:
	# 僅替換世界定義：core DB 已由真 loader 驗過且未變，normalization 仍走產品函式。
	var tables: Dictionary = {}
	for kind in Loader.WORLD_KINDS:
		tables[kind] = {}
		for def in world.all(kind):
			var parsed: Variant = Ids.parse_id(def.id)
			var raw: Dictionary = pack.files[_path(kind, parsed.name)]
			var normalized: Dictionary = Loader._normalize(raw, parsed.pack)
			tables[kind][normalized.id] = normalized
	var created := WorldDB.create_world_db(world.packs, tables)
	return {"db": db, "world": created.value if created.ok else null, "errors": [] if created.ok else [created.error]}

static func _all_world(world: RefCounted) -> Dictionary:
	var result: Dictionary = {}
	for kind in Loader.WORLD_KINDS: result[kind] = world.all(kind)
	return result

static func _loader_cases(t: RefCounted, db: RefCounted, world: RefCounted) -> bool:
	var started := Time.get_ticks_msec(); print("OPS_CHECK real loader read begin")
	var pack := Files.read_pack_dir("res://content/base"); pack["root"] = "content/base"
	print("OPS_CHECK real loader read end ms=", Time.get_ticks_msec() - started)
	var original: Dictionary = world.get_def("place", "place/dhaka")
	var override_copy := Clone.clone_value(original)
	if not override_copy.ok: t.ok(false, "loader override clone"); return false
	var override: Dictionary = override_copy.value; override["name"] = "覆寫達卡"
	var mod := {"root": "mod", "files": {"pack.json": {"id": "mod", "version": "1", "depends": ["base"]}, "world/places/dhaka.json": override}}
	started = Time.get_ticks_msec(); print("OPS_CHECK override full load begin")
	var merged := Loader.load_world_packs([mod, pack]); print("OPS_CHECK override full load end ms=", Time.get_ticks_msec() - started)
	t.eq(merged.errors, [], "pack sort and world override")
	t.eq(merged.world.get_def("place", "base:place/dhaka").name, "覆寫達卡", "override wins")
	t.eq(original.name, "達卡", "original data unchanged")
	var mutation_copy := Clone.clone_value(pack)
	if not mutation_copy.ok: t.ok(false, "loader mutation clone"); return false
	var mutation: Dictionary = mutation_copy.value; mutation.files["world/lanes/selene.json"]["b"] = "place/missing"
	started = Time.get_ticks_msec(); print("OPS_CHECK mutation full load begin")
	var full := Loader.load_world_packs([mutation]); print("OPS_CHECK mutation full load end ms=", Time.get_ticks_msec() - started)
	var fast_copy := _world_pack(world)
	if not fast_copy.ok: t.ok(false, "loader fast fixture clone"); return false
	var fast_pack: Dictionary = fast_copy.value; fast_pack.files["world/lanes/selene.json"]["b"] = "place/missing"
	var fast := _fast_world(db, world, fast_pack)
	t.eq(full.errors, [], "full mutation loader errors")
	t.eq(Compare.first_difference(_all_world(fast.world), _all_world(full.world)), "", "fast fixture every world definition equals full loader")
	t.eq(Check.check_world(db, fast.world), Check.check_world(full.db, full.world), "fast fixture checker errors equal full loader")
	var keymap_copy := Clone.clone_value(pack)
	if not keymap_copy.ok: t.ok(false, "loader keymap fixture clone"); return false
	var bad_keys: Dictionary = keymap_copy.value
	var binding_copy := Clone.clone_value(bad_keys.files["world/keymap-ops.json"].bindings[0])
	if not binding_copy.ok: t.ok(false, "loader binding clone"); return false
	bad_keys.files["world/keymap-ops.json"].bindings.append(binding_copy.value)
	started = Time.get_ticks_msec(); print("OPS_CHECK keymap full load begin")
	t.ok(not Loader.load_world_packs([bad_keys]).errors.is_empty(), "keymap duplicate binding load rejected")
	print("OPS_CHECK keymap full load end ms=", Time.get_ticks_msec() - started)
	t.eq(full.errors, [], "keymap duplicate binding repaired by known-valid full load")
	return true
