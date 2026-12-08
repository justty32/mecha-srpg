extends RefCounted

const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")


static func run(t: RefCounted, vectors: Dictionary) -> bool:
	var rng: Dictionary = Rng.create_rng(42, 54).value
	var values: Array[int] = []
	for i: int in range(6):
		values.append(Rng.next_u32(rng))
	t.eq(values, [0xa15c02b7, 0x7b47f409, 0xba1d3330, 0x83d2f293, 0xbfa4784b, 0xcbed606e], "PCG32 reference")
	rng = Rng.create_rng(12345).value
	values.clear()
	for i: int in range(5):
		values.append(Rng.next_u32(rng))
	t.eq(values, [4127262169, 3468701408, 2272573525, 4086873097, 895617009], "PCG32 default stream reference")
	for row: Dictionary in vectors.get("rng", []):
		rng = Rng.create_rng(row.seed, row.stream).value
		t.eq(rng, row.start, "PCG32 oracle start %s %s" % [row.seed, row.stream])
		for draw: Array in row.draws:
			t.eq(Rng.next_u32(rng), int(draw[0]), "PCG32 oracle draw")
			t.eq(rng.state, draw[1], "PCG32 oracle state")
		var operations := [
			Rng.next_int(rng, (1 << 31) + 1).value, Rng.next_int(rng, (1 << 31) + 1).value,
			Rng.next_int(rng, 1).value, Rng.next_int(rng, 1 << 32).value,
			PackedFloat64Array([Rng.next_float(rng)]).to_byte_array().hex_encode(), Rng.chance(rng, 0.5), Rng.roll_int(rng, -6, 15).value, Rng.d100(rng),
			Rng.pick_weighted(rng, [0, 1, 3, 0], func(value: int) -> int: return value).value,
		]
		for i: int in range(operations.size()):
			t.eq(operations[i], row.operations[i], "mixed RNG operation %d" % i)
		t.eq(rng, row.end, "mixed RNG terminal state")
	_rejections(t)
	_sampling(t)
	return true


static func _rejections(t: RefCounted) -> void:
	for value: Variant in [-1, 0.5, NAN, INF, (1 << 53) + 2]:
		t.ok(not Result.is_ok(Rng.create_rng(value)), "invalid PCG seed")
		t.ok(not Result.is_ok(Rng.create_rng(0, value)), "invalid PCG stream")
	var rng: Dictionary = Rng.create_rng(42).value
	var before := Rng.clone_rng(rng)
	for bound: Variant in [0, -1, 1.5, NAN, INF, (1 << 32) + 1]:
		t.ok(not Result.is_ok(Rng.next_int(rng, bound)), "invalid PCG bound")
	t.ok(not Result.is_ok(Rng.roll_int(rng, 2, 1)), "interval reversed")
	t.ok(not Result.is_ok(Rng.roll_int(rng, 0.5, 2)), "interval fractional")
	t.ok(not Result.is_ok(Rng.roll_int(rng, 1 << 53, 1 << 53)), "interval unsafe endpoints")
	for callback: Variant in [Callable(), null, false]:
		t.ok(not Result.is_ok(Rng.pick_weighted(rng, [1], callback)), "invalid weight callback")
	for weights: Array in [[], [0, 0], [-1, 2], [INF], [NAN], [1.7e308, 1.7e308]]:
		t.ok(not Result.is_ok(Rng.pick_weighted(rng, weights, func(x: Variant) -> Variant: return x)), "invalid weights")
	t.eq(rng, before, "rejections do not consume PCG state")


static func _sampling(t: RefCounted) -> void:
	var rng: Dictionary = Rng.create_rng(9).value
	Rng.next_u32(rng)
	var restored: Dictionary = JSON.parse_string(JSON.stringify(rng))
	var copy := Rng.clone_rng(rng)
	t.ok(not is_same(rng, copy), "RNG clone is independent")
	for i: int in range(20):
		var draw := Rng.next_u32(rng)
		t.eq(Rng.next_u32(restored), draw, "RNG JSON continuation")
		t.eq(Rng.next_u32(copy), draw, "RNG clone continuation")
	var before: String = rng.state
	Rng.next_u32(copy)
	t.eq(rng.state, before, "RNG clone mutation isolation")

	rng = Rng.create_rng(42).value
	var reference := Rng.clone_rng(rng)
	var value := Rng.next_u32(reference) / 4294967296.0
	t.eq(Rng.next_float(rng), value, "float scaling")
	t.ok(value >= 0.0 and value < 1.0, "float bound")
	t.eq(Rng.chance(Rng.create_rng(42).value, value), false, "chance is strict comparison")
	t.eq(Rng.chance(Rng.create_rng(42).value, value + 0.0001), true, "chance accepts above draw")
	t.eq(Rng.chance(rng, 0.0), false, "chance p=0")
	t.eq(Rng.chance(rng, 1.0), true, "chance p=1")

	rng = Rng.create_rng(42).value
	reference = Rng.clone_rng(rng)
	var bound := (1 << 31) + 1
	var first := Rng.next_u32(reference)
	t.ok(Rng.next_u32(reference) < ((1 << 32) % bound), "second draw is rejected")
	var third := Rng.next_u32(reference)
	t.eq(Rng.next_int(rng, bound).value, first % bound, "first draw accepted")
	t.eq(Rng.next_int(rng, bound).value, third % bound, "third replaces second")
	t.eq(rng, reference, "reject sampling advances through all draws")
	t.eq(Rng.next_int(rng, 1).value, 0, "minimum bound")
	t.eq(Rng.next_int(Rng.create_rng(42).value, 1 << 32).value, 0xa15c02b7, "maximum bound")

	rng = Rng.create_rng(7).value
	var values: Array[int] = []
	for i: int in range(100):
		values.append(Rng.roll_int(rng, -2, 2).value)
	t.ok(values.all(func(x: int) -> bool: return x >= -2 and x <= 2), "inclusive interval draw bounds")
	t.ok(-2 in values and 2 in values, "both inclusive interval endpoints drawn")
	t.eq(Rng.roll_int(rng, 3, 3).value, 3, "singleton interval")

	rng = Rng.create_rng(13).value
	reference = Rng.clone_rng(rng)
	for i: int in range(1000):
		var draw := Rng.d100(rng)
		t.ok(draw >= 0 and draw <= 99, "d100 draw bounds")
		t.eq(draw, Rng.next_int(reference, 100).value, "d100 uses nextInt(100)")
	rng = Rng.create_rng(42).value
	t.eq(Rng.pick_weighted(rng, [0, 1, 3], func(x: int) -> int: return x).value, 3, "weighted cumulative selection")
	var only := func(x: String) -> int: return 1 if x == "only" else 0
	t.eq(Rng.pick_weighted(rng, ["zero", "only"], only).value, "only", "zero weight excluded")
	var max_draw := {"state": "07fffe0000000000", "inc": "000000000000006d"}
	var tiny := PackedByteArray([1, 0, 0, 0, 0, 0, 0, 0]).decode_double(0)
	t.eq(Rng.pick_weighted(max_draw, [tiny, 0.0], func(x: float) -> float: return x).value, tiny,
		"rounded draw at total falls back to last positive weight")
