extends RefCounted

const Codec = preload("res://tests/godot/value_codec.gd")


static func run(t: Variant) -> bool:
	var limit: int = 9007199254740991
	for value: Variant in [limit, -limit, float(limit), -float(limit)]:
		t.ok(Codec.decode(value).ok, "codec accepts exact safe integer boundary")
	for value: Variant in [limit + 1, -limit - 1, float(limit + 1), 9007199254740993, INF, NAN]:
		t.ok(not Codec.decode(value).ok, "codec requires marker outside safe integer domain")
	return true
