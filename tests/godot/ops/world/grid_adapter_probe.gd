extends SceneTree
const Files=preload("res://game/platform/content_files.gd")
const Codec=preload("res://tests/godot/value_codec.gd")
const Replay=preload("res://tests/godot/oracles/ops/services/replay.gd")
const Support=preload("res://tests/godot/test_support.gd")

func _initialize() -> void:
	var t: RefCounted=Support.new()
	var loaded: Dictionary=Files.read_json("res://tests/godot/oracles/ops/services/grid-probe.json")
	t.ok(loaded.ok,"GridMap source fixture exists")
	if loaded.ok:
		var fixture: Dictionary=Codec.decode(loaded.value)
		t.ok(fixture.ok,"GridMap source codec")
		if fixture.ok: _run(t,fixture.value)
	print("RESULT GridMap adapter passed=",t.passed," failed=",t.failed)
	quit(1 if t.failed else 0)

func _run(t: RefCounted,fixture: Dictionary) -> void:
	t.eq(fixture.schema,"ops-grid-map-probe/1","GridMap probe schema")
	t.eq(fixture.sourceChecks,11,"GridMap explicit source rejection evidence")
	var expected: Dictionary=fixture.expected
	for mutation: String in ["none","cell","road-order","alias","merged","return-alias","range","road-value"]:
		var decoded: Dictionary=Replay._decode(expected,{})
		t.ok(decoded.ok,"GridMap full decode "+mutation)
		if not decoded.ok: continue
		var actual: Dictionary=decoded.value
		match mutation:
			"cell": actual.first.base[1]=7
			"road-order":
				var roads: Dictionary={0:true,3:true}
				actual.first.road=roads; actual.returnedRoads=roads
			"alias": actual.first.dark=actual.first.base.duplicate()
			"merged": actual.second=actual.first
			"return-alias": actual.returned=actual.first.base.duplicate()
			"range": actual.first.base[0]=256
			"road-value": actual.first.road[3]=false
		var difference: String=Replay._difference_encoded(actual,expected)
		t.ok(difference=="" if mutation=="none" else difference!="","GridMap "+mutation+" full graph/order/range comparison "+difference)
		if mutation=="none":
			t.ok(is_same(actual.first.base,actual.first.dark) and is_same(actual.returned,actual.first.base),"GridMap cross-field/return array alias")
			t.ok(is_same(actual.first.road,actual.returnedRoads) and is_same(actual.first,actual.again),"GridMap Set/map return alias")
			t.ok(not is_same(actual.first,actual.second) and not is_same(actual.first.base,actual.second.base),"GridMap equal independent containers remain distinct")
