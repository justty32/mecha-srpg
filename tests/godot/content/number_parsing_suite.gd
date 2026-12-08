extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const Rounding = preload("res://game/content/json_number_rounding.gd")

const ORIGINAL := "res://tests/godot/core/canonical/vectors.json"
const ADDITIONAL := "res://tests/godot/oracles/content/number_parsing_vectors.json"


static func run(t: Variant) -> bool:
	var original := Files.read_json(ORIGINAL)
	if not Result.is_ok(original):
		t.eq(original.get("error"), null, "load canonical binary64 vectors")
		return false
	var additional := Files.read_json(ADDITIONAL)
	if not Result.is_ok(additional):
		t.eq(additional.get("error"), null, "load Node-derived decimal boundary vectors")
		return false
	var rows: Array = []
	var expected_by_id: Dictionary = {}
	for row in additional.value.rows:
		rows.append([row.id, row.text, row.bits])
		expected_by_id[row.id] = row.bits
	t.eq(original.value.numbers.size(), 580, "original binary64 sample count")
	for index in range(original.value.numbers.size()):
		var row: Array = original.value.numbers[index]
		var text: String = "-0" if row[0] == "0000000000000080" else row[1]
		rows.append(["canonical %d" % index, text, row[0]])

	# 同一 JSON 同時含數字與數字形狀字串，確認替換只觸及真正的 number token。
	var literals := PackedStringArray()
	for row in rows:
		literals.append(row[1])
	var payload := '{"numbers":[' + ",".join(literals) + '],"text":["60.711465240456164","-0","1e+9999999999","5e-324"],"60.711465240456164":"key"}'
	var parsed := Files.parse_json(payload)
	if not Result.is_ok(parsed):
		t.eq(parsed.get("error"), null, "parse binary64 data document")
		return false
	t.eq(parsed.value.numbers.size(), rows.size(), "all number tokens retained")
	if parsed.value.numbers.size() != rows.size():
		return false
	for index in range(rows.size()):
		var text: String = rows[index][1]
		t.eq(_bits(parsed.value.numbers[index]), rows[index][2], "%s %s" % [rows[index][0], text.left(80)])
	t.eq(parsed.value.text, ["60.711465240456164", "-0", "1e+9999999999", "5e-324"], "numeric-looking strings unchanged")
	t.eq(parsed.value["60.711465240456164"], "key", "numeric-looking key unchanged")
	var normalized_zero := Files.parse_json("0")
	if not Result.is_ok(normalized_zero):
		t.eq(normalized_zero.get("error"), null, "read zero JSON literal")
		return false
	t.eq(_bits(normalized_zero.value), "0000000000000000", "JSON.stringify negative zero wire normalizes to positive zero")

	# 故意餵遠離答案的近似值，涵蓋有界二分回退與特殊浮點範圍。
	var fallback: Array = [
		["60.711465240456164", NAN, "0000024b115b4e40"],
		["1e308", 0.0, expected_by_id["large-normal"]],
		["5e-324", INF, expected_by_id["minimum-positive"]],
		["-1.7976931348623157e308", 1.0, _reverse_sign(expected_by_id["maximum-finite"])],
		["9007199254740993", 1.0, expected_by_id["large-integer-tie"]],
	]
	for row in fallback:
		var checked := Rounding.correct(row[0], row[1])
		if not Result.is_ok(checked):
			t.eq(checked.get("error"), null, "fallback returned Result")
			return false
		t.eq(_bits(checked.value), row[2], "binary search fallback " + row[0])
	for invalid in ["NaN", "Infinity", "+1", "00", "1.", "1e", "1e-", "[1,]"]:
		t.ok(not Result.is_ok(Files.parse_json(invalid)), "invalid numeric grammar rejected " + invalid)
	return true


static func _reverse_sign(expected: String) -> String:
	var bytes := expected.hex_decode()
	bytes[7] ^= 0x80
	return bytes.hex_encode()


static func _bits(value: float) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, value)
	return bytes.hex_encode()
