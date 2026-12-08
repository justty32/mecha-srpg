extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const Files = preload("res://game/platform/content_files.gd")
const Codec = preload("res://tests/godot/value_codec.gd")

static func run(t) -> bool:
	var path := ""
	var baseline_path := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--clone-fixture="):
			path = argument.trim_prefix("--clone-fixture=")
		if argument.begins_with("--clone-baseline="):
			baseline_path = argument.trim_prefix("--clone-baseline=")
	var loaded := Files.read_json(path)
	t.ok(loaded.ok, "clone benchmark fixture loads")
	if not loaded.ok:
		return false
	var decoded := Codec.decode(loaded.value.state)
	t.ok(decoded.ok, "clone benchmark fixture decodes")
	if not decoded.ok:
		return false
	var source: Dictionary = decoded.value
	if not baseline_path.is_empty():
		var baseline: Variant = load(baseline_path)
		var before := Time.get_ticks_usec()
		var previous: Dictionary = baseline.clone_value(source)
		var before_elapsed := Time.get_ticks_usec() - before
		t.ok(previous.ok, "clone baseline accepts representative state")
		t.eq(previous.value, source, "clone baseline full data equality")
		print("CLONE_VALUE_BASELINE elapsed_us=", before_elapsed)
	var started := Time.get_ticks_usec()
	var result := Clone.clone_value(source)
	var elapsed := Time.get_ticks_usec() - started
	t.ok(result.ok, "clone representative state")
	if not result.ok:
		return false
	t.eq(result.value, source, "clone representative full data equality")
	t.ok(not is_same(result.value, source), "clone representative root detached")
	print("CLONE_VALUE_BENCH fixture=", path, " containers=", _containers(source), " elapsed_us=", elapsed)
	_distribution(source)
	return true

static func _distribution(source: Dictionary) -> void:
	var pending: Array = [source]
	var originals: Array = []
	var buckets: Dictionary = {}
	while not pending.is_empty():
		var value: Variant = pending.pop_back()
		if not (value is Array or value is Dictionary):
			continue
		var previous := originals.size()
		if Clone._identity_index(value, originals, buckets) < previous:
			continue
		pending.append_array(value if value is Array else value.values())
	var maximum := 0
	var candidates := 0
	for bucket: Array in buckets.values():
		maximum = maxi(maximum, bucket.size())
		candidates += bucket.size() * (bucket.size() - 1)
	print("CLONE_VALUE_BUCKETS unique=", originals.size(), " buckets=", buckets.size(),
		" largest=", maximum, " candidate_pairs_twice=", candidates)

static func _containers(value: Variant) -> int:
	if not (value is Array or value is Dictionary):
		return 0
	var count := 1
	for child: Variant in (value if value is Array else value.values()):
		count += _containers(child)
	return count
