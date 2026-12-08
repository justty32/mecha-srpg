extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Start = preload("res://game/ops/content/start.gd")
const Lords = preload("res://game/ops/world/lords.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Clock = preload("res://game/ops/state/clock.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Undefined = preload("res://game/core/undefined.gd")
const LORD := "base:monster/tidespine-chittagong"

# 原 JS property === undefined：缺鍵與自有 undefined 均可，null 不可。
static func undefined_field(value: Dictionary, key: String) -> bool:
	return Undefined.is_undefined(value.get(key, Undefined.value()))

# 僅供來源使用 !!value／!value 的斷言；不替代完整圖比較。
static func truthy(value: Variant) -> bool:
	if value == null or Undefined.is_undefined(value): return false
	match typeof(value):
		TYPE_BOOL: return value
		TYPE_INT, TYPE_FLOAT: return value != 0 and not is_nan(float(value))
		TYPE_STRING: return not value.is_empty()
	return true

static func create(loaded: Dictionary, seed: int = 1) -> Dictionary:
	var created := Start.new_campaign(loaded.db, loaded.world, "start/default", seed)
	if not created.ok: return created
	var ctx := Start.create_ops_ctx(created.value, loaded.db, loaded.world)
	var scripts := Lords.lord_scripts(ctx)
	if scripts.is_empty() or not created.value.get("namedLords", {}).has(LORD): return Result.failure("original named lord fixture missing")
	return Result.success({"s": created.value, "ctx": ctx, "script": scripts[0], "lord": created.value.namedLords[LORD]})

static func clear_coast(f: Dictionary) -> Dictionary:
	var keys: Array = f.script.blight.cells.map(func(cell: Dictionary) -> String: return Grid.cell_key(cell))
	for patch: Dictionary in f.s.patches.values():
		if patch.map != f.script.blight.map or not patch.cells.any(func(cell: Dictionary) -> bool: return Grid.cell_key(cell) in keys): continue
		for rift: Dictionary in f.s.rifts.values(): rift["patches"] = rift.patches.filter(func(id: String) -> bool: return id != patch.id)
		f.s.patches.erase(patch.id)
	return Blight.rebuild_blight_index(f.s)

static func at_day(f: Dictionary, day: int) -> Dictionary:
	var calendar: Dictionary = f.ctx.world.require_def("calendar", f.s.calendar)
	if not calendar.ok: return calendar
	var sky := Clock.sky_at(day, calendar.value, f.ctx.world.all("omen"))
	if sky.ok: f.s["clock"] = sky.value.clock
	return Result.success(null) if sky.ok else sky

static func coast_depths(f: Dictionary) -> Dictionary:
	var result: Array = []
	for cell: Dictionary in f.script.blight.cells:
		var ref: Variant = f.s.maps[f.script.blight.map].blight.get(Grid.cell_key(cell))
		var depth: Variant = "clear"
		if ref != null:
			var found := Blight.patch_depth(f.s, f.ctx, f.s.patches[ref.patch])
			if not found.ok: return found
			depth = found.value
		result.append({"cell": Grid.cell_key(cell), "depth": depth})
	return Result.success(result)

static func depth_counts(cells: Array) -> Dictionary:
	var counts: Dictionary = {}
	for depth: String in ["clear", "shallow", "deep", "core"]:
		counts[depth] = cells.filter(func(cell: Dictionary) -> bool: return cell.depth == depth).size()
	return counts

static func ok(t: RefCounted, result: Dictionary, label: String) -> bool:
	t.ok(result.ok, label)
	if not result.ok: printerr("LORD_CASE_ERROR ", label, " ", result.error)
	return result.ok

static func same(t: RefCounted, actual: Variant, expected: Variant, label: String) -> void:
	t.eq(Compare.first_difference(actual, expected), "", label)

static func excluded_pressure(t: RefCounted, f: Dictionary, event_id: String) -> bool:
	var without := Clone.clone_value(f.s)
	if not ok(t, without, "lord pressure comparison clone"): return false
	without.value.patches.erase(event_id)
	if not ok(t, Blight.rebuild_blight_index(without.value), "lord pressure comparison index"): return false
	var pressure: GDScript = load("res://game/ops/world/pressure.gd")
	if not ok(t, pressure.pressure_daily2(f.s, f.ctx), "lord pressure with event") or not ok(t, pressure.pressure_daily2(without.value, Start.create_ops_ctx(without.value, f.ctx.db, f.ctx.world)), "lord pressure without event"): return false
	t.eq(f.s.pressure, without.value.pressure, "event-origin patch excluded from pressure")
	return true
