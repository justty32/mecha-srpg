extends RefCounted
const Files = preload("res://game/platform/content_files.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Undefined = preload("res://game/core/undefined.gd")
const JsJson = preload("res://game/core/js_json.gd")

static func run(t: RefCounted) -> bool:
	var fixture := Files.read_json("res://tests/godot/oracles/ops/foundation/value-codec.json")
	t.ok(fixture.ok, "shared codec source fixture exists")
	if not fixture.ok: return false
	t.eq(fixture.value.codec, Codec.VALUE_CODEC_VERSION, "shared codec version")
	t.eq(fixture.value.rejected.size(), 16, "source codec unsupported negatives exercised")
	var decoded := Codec.decode(fixture.value.encoded)
	t.ok(decoded.ok, "shared codec decodes source tree")
	if not decoded.ok: return false
	var value: Dictionary = decoded.value
	t.ok(value.has("own") and Undefined.is_undefined(value.own), "own undefined retained")
	t.ok(value.has("nil") and value.nil == null, "null retained")
	t.eq(value.has("missing"), false, "missing stays missing")
	var bytes := PackedByteArray(); bytes.resize(8); bytes.encode_double(0, value.minusZero)
	t.eq(bytes.decode_u32(4), 0x80000000, "native snapshot negative zero sign retained")
	t.ok(is_nan(value.numbers[0]) and is_inf(value.numbers[1]) and value.numbers[1] > 0 and is_inf(value.numbers[2]) and value.numbers[2] < 0, "nonfinite values retained")
	t.ok(Undefined.is_undefined(value.numbers[3]), "array undefined retained")
	t.ok(is_same(value.left, value.right), "noncyclic alias identity retained")
	t.ok(Undefined.is_undefined(value.left.value), "alias own undefined retained")
	value.left["changed"] = 7
	t.eq(value.right.get("changed"), 7, "alias mutation propagates through repeated reference")
	for key: String in fixture.value.finiteBits:
		bytes.encode_double(0, value.finite[key])
		t.eq(bytes.hex_encode(), fixture.value.finiteBits[key], "snapshot codec binary64 roundtrip " + key)
	# 獨立驗產品decimal parser，不讓上段bits快照掩蓋JSON數字解析差異。
	for key: String in fixture.value.decimalTexts:
		var parsed := Files.parse_json(fixture.value.decimalTexts[key])
		t.ok(parsed.ok, "product JSON decimal parses " + key)
		if not parsed.ok: continue
		bytes.encode_double(0, parsed.value)
		t.eq(bytes.hex_encode(), fixture.value.finiteBits[key], "product JSON decimal exact bits " + key)
	# wire/save 是原 JSON.stringify 語義：-0 寫成 0；不是原生快照 codec 的marker。
	t.eq(JsJson.stringify({"n": value.minusZero}).value, "{\"n\":0}", "wire JSON negative zero stays original zero")
	for bad: Variant in [{"$opsValue": "unknown"}, {"$opsValue": "undefined", "extra": 1}, {"$opsValue": "number", "value": "bad"}, {"$opsValue": "reference", "path": "/missing"}, {"child": {"$opsValue": "reference", "path": ""}}, INF, Vector2.ZERO]:
		t.eq(Codec.decode(bad).ok, false, "native codec malformed transport rejected")
	var cycle: Dictionary = {}; cycle["self"] = cycle
	t.eq(Codec.decode(cycle).ok, false, "native codec actual cycle rejected")
	cycle.erase("self")
	var deep: Dictionary = {}
	for i in 129: deep = {"child": deep}
	t.eq(Codec.decode(deep).ok, false, "native codec depth limit rejected")
	return true
