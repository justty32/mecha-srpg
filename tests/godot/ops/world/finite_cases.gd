extends RefCounted
const Grid = preload("res://game/ops/world/grid.gd")
const Fog = preload("res://game/ops/world/fog.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Events = preload("res://game/ops/state/events.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Ctx = preload("res://game/ops/content/check_context.gd")
const Generator = preload("res://game/ops/content/worldgen.gd")
const Clone = preload("res://game/core/clone_state.gd")
const NumberText = preload("res://game/core/number_text.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Result = preload("res://game/core/result.gd")
const Files = preload("res://game/platform/content_files.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const MAP := "probe:map/finite"

static func run(t: RefCounted) -> bool:
	var loaded := Files.read_json("res://tests/godot/oracles/ops/foundation/finite.json")
	t.ok(loaded.ok, "finite source vectors exist")
	if not loaded.ok: return false
	t.eq(loaded.value.codec, Codec.VALUE_CODEC_VERSION, "finite source codec")
	var fixture := Codec.decode(loaded.value.fixture); var expected := Codec.decode(loaded.value.rows)
	if not fixture.ok or not expected.ok: t.ok(false, "finite source graphs decode"); return false
	var world := WorldDB.create_world_db(fixture.value.packs, fixture.value.tables)
	if not world.ok: t.ok(false, "finite real WorldDB factory"); return false
	var rows: Array = []
	for row: Dictionary in expected.value:
		var input := Clone.clone_value(row.input)
		if not input.ok: t.ok(false, "finite input clone " + row.label); return false
		var actual := _reveal(input.value, world.value) if row.family == "reveal" else _grid(row.family, input.value, fixture.value)
		t.ok(actual.ok, "finite trace completes " + row.label)
		if not actual.ok: return false
		var value: Dictionary = actual.value; value["family"] = row.family; value["label"] = row.label; value["input"] = input.value
		t.eq(Compare.first_difference(value, row), "", "finite source type/own-key/state parity " + row.label)
		rows.append(value)
	t.eq(rows.size(), 57, "finite original source 57 vectors")
	t.eq(Compare.first_difference(rows, expected.value), "", "finite complete bidirectional graph parity")
	return _safe_integer_cases(t)

static func _grid(family: String, input: Dictionary, fixture: Dictionary) -> Dictionary:
	var def := Clone.clone_value(fixture.tables.map[MAP]); var terrain := Clone.clone_value(fixture.tables.wterrain["probe:wterrain/plain"])
	if not def.ok: return def
	if not terrain.ok: return terrain
	if input.get("road", false): def.value["road"] = [[1, 0]]
	if family == "terrain": terrain.value["airCost"] = input.value; terrain.value["groundCost"] = input.value
	var built := Grid.build_grid_map(def.value, [terrain.value])
	if not built.ok: return built
	var before := _snapshot_map(built.value); var mover_before := Clone.clone_value(input.mover)
	if not before.ok: return before
	if not mover_before.ok: return mover_before
	var query: Dictionary
	if family == "mp": query = Grid.find_path(built.value, {"x": 0, "y": 0}, {"x": 1, "y": 0}, input.mover)
	elif family == "callback":
		var returned: Variant = input.value
		query = Grid.step_cost(built.value, input.mover, {"x": 0, "y": 0}, {"x": 1, "y": 0}, func(_cell: Dictionary, _cost: Variant) -> Variant: return returned)
	else: query = Grid.step_cost(built.value, input.mover, {"x": 0, "y": 0}, {"x": 1, "y": 0})
	var after := _snapshot_map(built.value); var mover_after := Clone.clone_value(input.mover)
	if not after.ok: return after
	if not mover_after.ok: return mover_after
	return Result.success({"before": {"map": before.value, "mover": mover_before.value}, "after": {"map": after.value, "mover": mover_after.value}, "result": _outcome(query, true)})

static func _snapshot_map(map: Dictionary) -> Dictionary:
	return Clone.clone_value({"id": map.id, "width": map.width, "height": map.height, "base": map.base, "terrains": map.terrains,
		"region": map.region, "regionKeys": map.regionKeys, "road": map.road.keys(), "dark": map.dark, "land": map.land})

static func _reveal(input: Dictionary, world: RefCounted) -> Dictionary:
	var state := {"clock": {"day": 0}, "maps": {MAP: {"known": {}, "blight": {}}}, "patches": {}, "rifts": {}, "actors": {}, "places": {}, "factions": {},
		"ship": {"pos": {"map": MAP, "region": "", "cell": {"x": 0, "y": 0}}}}
	var before := Clone.clone_value(state)
	if not before.ok: return before
	var query := Fog.reveal(state, {"world": world}, input)
	var after := Clone.clone_value(state)
	if not after.ok: return after
	return Result.success({"before": before.value, "after": after.value, "result": _outcome(query, false)})

static func _outcome(query: Dictionary, nullable: bool) -> Dictionary:
	# RangeError是這兩個source Grid入口的固定錯誤類別；產品仍用core Result。
	if not query.ok: return {"ok": false, "error": query.error, "type": "RangeError"}
	return {"ok": true, "value": Undefined.value() if nullable and query.value == null else query.value}

static func _safe_integer_cases(t: RefCounted) -> bool:
	for value: Variant in [NumberText.MAX_SAFE_INTEGER, NumberText.number("9007199254740991"), -NumberText.MAX_SAFE_INTEGER]:
		t.ok(Ctx.integer(value, true), "safe integer source boundary accepted")
		var event := Events.emit({"clock": {"day": 0}, "log": []}, "Cell", {"cell": {"x": value, "y": 0}})
		t.ok(event.ok, "event coordinate safe integer boundary accepted")
	for value: Variant in [NumberText.MAX_SAFE_INTEGER + 1, NumberText.number("9007199254740992"), true, "1", null, INF]:
		t.eq(Ctx.integer(value, true), false, "safe integer nonnumber/overflow rejected")
		t.eq(Events.emit({"clock": {"day": 0}, "log": []}, "Cell", {"cell": {"x": value, "y": 0}}).ok, false, "event coordinate unsafe type rejected")
		t.eq(Grid.decode_row("a", value).error, "invalid row width", "grid safe width input rejected")
		t.eq(Generator.decode_row("a", value).error, "invalid row width", "worldgen safe width input rejected")
	var counter := {"idCounter": NumberText.MAX_SAFE_INTEGER - 1}
	t.eq(Ids.next_id(counter, "person").value, "person-9007199254740991", "ids last safe counter increment accepted")
	t.eq(Ids.next_id(counter, "person").error, "idCounter 超界", "ids max counter refuses next increment")
	t.eq(counter.idCounter, NumberText.MAX_SAFE_INTEGER, "ids unsafe increment leaves counter unchanged")
	var minimal := Grid.build_grid_map({"id": MAP, "width": 2, "height": 1, "legend": {".": "wterrain/plain"}, "base": {"rows": [".2"]}}, [{"id": "wterrain/plain", "airCost": 10, "groundCost": 10}])
	if not minimal.ok: t.ok(false, "finite blocked callback fixture"); return false
	var from := {"x": 0, "y": 0}; var to := {"x": 1, "y": 0}; var mover := {"layer": "air", "mp": 10}
	t.eq(Grid.step_cost(minimal.value, mover, from, to, func(_c: Dictionary, _n: float) -> Dictionary: return Result.success(null)).value, null, "Result nullable callback explicitly blocked")
	t.eq(Grid.step_cost(minimal.value, mover, from, to, func(_c: Dictionary, _n: float) -> Variant: return Undefined.value()).value, null, "raw Undefined callback explicitly blocked")
	t.eq(Grid.step_cost(minimal.value, mover, from, to, func(_c: Dictionary, _n: float) -> Variant: return null).error, "entry cost must be finite and nonnegative", "raw null callback source rejects")
	t.eq(Grid.step_cost(minimal.value, mover, from, to, func(_c: Dictionary, _n: float) -> Dictionary: return {"ok": true}).error, "entry cost must be finite and nonnegative", "callback malformed Result never swallowed")
	t.eq(Grid.step_cost(minimal.value, mover, from, to, func(_c: Dictionary, _n: float) -> Dictionary: return Result.failure("cost-source-error")).error, "cost-source-error", "callback explicit Result failure preserved")
	return true
