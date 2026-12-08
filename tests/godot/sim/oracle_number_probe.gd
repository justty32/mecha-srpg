extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Cli = preload("res://game/sim/cli.gd")
const Bands = preload("res://game/sim/probe_bands.gd")
const Probe = preload("res://game/sim/probe.gd")
const Save = preload("res://game/sim/save.gd")

const SOURCE := "60.711465240456164"
const EXPECTED := "0000024b115b4e40"
const VECTORS := "res://tests/godot/oracles/sim/vectors/number-text.json"


static func run(t: Variant) -> bool:
	var rng := {"state": "f336eb76e83ca5c3", "inc": "000000000000006d"}
	var roll := Rng.next_float(rng) * 100.0
	t.eq(rng.state, "73f88ce64763e0b4", "trace-ai #11 RNG advance")
	t.eq(_bits(roll), EXPECTED, "trace-ai #11 native RNG roll bits")
	var parsed := Files.parse_json('{"roll":' + SOURCE + '}')
	if not Result.is_ok(parsed):
		t.eq(parsed.get("error"), null, "parse numeric trace literal")
		return false
	print("SIM_NUMBER trace-ai #11 raw=", SOURCE, " native_rng=", _bits(roll),
		" platform_parse=", _bits(parsed.value.roll), " String.to_float=", _bits(SOURCE.to_float()),
		" expected=", EXPECTED)
	t.eq(_bits(parsed.value.roll), EXPECTED, "platform decimal parse preserves trace-ai #11 roll")
	t.eq(_bits(Cli.number_argument("  +0" + SOURCE + "  ")), EXPECTED, "CLI decimal syntax and exact binary64")
	t.eq(_bits(Cli.number_argument("-.0e1")), "0000000000000080", "CLI negative zero decimal")
	t.eq(Cli.number_argument("+12.e1"), 120.0, "CLI accepts bare fractional dot")
	t.ok(is_nan(Cli.number_argument("1e+")), "CLI rejects invalid decimal exponent")
	var range_value: Variant = Bands._range(SOURCE + "–" + SOURCE)
	t.ok(range_value is Array, "numeric band decimal range")
	if not range_value is Array:
		return false
	t.eq(_bits(range_value[0]), EXPECTED, "band minimum rounds like JS Number")
	t.eq(_bits(range_value[1]), EXPECTED, "band maximum rounds like JS Number")
	var max_safe_source := "0009007199254740991"
	print("SIM_NUMBER max_safe literal=", _bits(9007199254740991.0),
		" exact_int_conversion=", _bits(float(9007199254740991)),
		" parsed=", _bits(Cli.number_argument(max_safe_source)),
		" digits_match=", RegEx.create_from_string(r"\A[0-9]+\z").search(max_safe_source) != null)
	t.eq(Cli._options(["--seed", "0009007199254740991", "--rounds", "01"]),
		Result.success({"--seed": 9007199254740991, "--rounds": 1}), "CLI accepts exact max-safe seed and leading zeros")
	var max_safe := 9007199254740991
	t.eq(Probe._integer(float(max_safe), "seed", 0), Result.success(max_safe), "probe accepts exact max-safe seed")
	t.ok(not Result.is_ok(Probe._integer(max_safe + 1, "seed", 0)), "probe rejects a seed beyond max-safe")
	var save_template := '{"version":1,"scenario":"scenario/test","seed":%s,"commands":[],"contentPacks":[]}'
	var saved := Save.parse_save(save_template % str(max_safe))
	t.ok(Result.is_ok(saved) and saved.value.seed == max_safe, "save accepts exact max-safe seed")
	t.ok(not Result.is_ok(Save.parse_save(save_template % str(max_safe + 1))), "save rejects a seed beyond max-safe")
	var vectors := Files.read_json(VECTORS)
	if not Result.is_ok(vectors):
		t.eq(vectors.get("error"), null, "read independent Node Number vectors")
		return false
	for row in vectors.value.rows:
		if not row.option.is_empty():
			var lines: Array = []
			var status := Cli.main([row.option, row.text], func(line: String) -> void: lines.append(line))
			t.eq(status, 1, "original CLI rejected %s" % row.text)
			t.eq("\n".join(lines), row.rejection, "original CLI rejection output")
	return true


static func _bits(value: float) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, value)
	return bytes.hex_encode()
