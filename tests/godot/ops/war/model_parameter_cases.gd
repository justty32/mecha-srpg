extends RefCounted

const Replay = preload("res://tests/godot/oracles/ops/services/replay.gd")
const RndEvents = preload("res://game/ops/war/rnd_events.gd")

static func run(t: RefCounted) -> bool:
	var path: String = "model_parameter.json"
	if not FileAccess.file_exists(Replay.BASE + path): t.ok(false, "model parameter source supplement exists"); return true
	var read: Dictionary = Replay._read(path)
	if not read.ok: t.ok(false, "model parameter source supplement decode " + read.error); return true
	t.eq(read.value.codecVersion, "ops-oracle-value/2", "model parameter source codec")
	t.eq(read.value.vectors.size(), 14, "model parameter complete source vector count")
	for vector: Dictionary in read.value.vectors:
		t.eq(RndEvents._model_parameter({"tags": vector.tags}, vector.key, vector.fallback), vector.value, "source Number parameter " + vector.name)
	return true
