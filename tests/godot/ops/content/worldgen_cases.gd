extends RefCounted
const Files = preload("res://game/platform/content_files.gd")
const Generator = preload("res://game/ops/content/worldgen.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func run(t: RefCounted) -> bool:
	for text in ["~".repeat(250), "~,,..^", "   aaab ", "-oooMM", "#".repeat(37500)]:
		var chars: Array = []
		for c in text: chars.append(c)
		var encoded := Generator.encode_row(chars)
		t.ok(encoded.ok, "worldgen encode")
		t.eq(Generator.decode_row(encoded.value, chars.size()).value, chars, "worldgen RLE roundtrip")
	t.eq(Generator.encode_row(["~", ".", ".", "^"]).value, "~.2^", "single run omitted")
	t.eq(Generator.encode_row(["1"]).ok, false, "digit glyph rejected")
	for row in ["3~", "~0", "~251", "~249", "~9999999999999999999999"]:
		t.eq(Generator.decode_row(row, 250).ok, false, "invalid worldgen RLE")
	for name in ["longland", "lunar"]:
		var root := "res://tests/godot/ops/fixtures/worldgen/"
		var config := Files.read_json(root + name + ".json")
		t.ok(config.ok, "generator config")
		if not config.ok: return false
		var terrain := FileAccess.get_file_as_string(root + config.value.sketch)
		var region := FileAccess.get_file_as_string(root + config.value.regionSketch)
		var a := Generator.generate_map(config.value, terrain, region)
		var b := Generator.generate_map(config.value, terrain, region)
		t.ok(a.ok and b.ok, "map generated")
		if not a.ok or not b.ok: return false
		t.eq(JsJson.stringify(a.value).value, JsJson.stringify(b.value).value, "same seed map bytes")
		var encoded := JsJson.stringify(a.value, 2)
		t.ok(encoded.ok, "map pretty encoding")
		t.eq(encoded.value + "\n", FileAccess.get_file_as_string("res://content/base/world/maps/" + name + ".json"), "source generated map exact bytes " + name)
		var config_copy := Clone.clone_value(config.value)
		if not config_copy.ok: t.ok(false, "worldgen config clone"); return false
		var clean_config: Dictionary = config_copy.value; clean_config["noiseRate"] = 0
		var original := Generator.generate_map(clean_config, terrain, region)
		t.ok(original.ok, "clean map generated")
		if not original.ok: return false
		var changed := 0; var source: Array = []; var noisy: Array = []
		for row in original.value.base.rows: source.append(Generator.decode_row(row, a.value.width).value)
		for row in a.value.base.rows: noisy.append(Generator.decode_row(row, a.value.width).value)
		for y in int(a.value.height):
			for x in int(a.value.width):
				if source[y][x] == noisy[y][x]: continue
				changed += 1; var match_neighbor := false
				for pos in [[x - 1, y], [x + 1, y], [x, y - 1], [x, y + 1]]:
					if pos[0] >= 0 and pos[0] < a.value.width and pos[1] >= 0 and pos[1] < a.value.height and source[pos[1]][pos[0]] == noisy[y][x]: match_neighbor = true
				t.ok(match_neighbor, "noise uses original neighbor")
		t.ok(changed > 0, "noise changes boundary")
		for site in config.value.sites:
			for cell in Generator.footprint_of(site).value: t.eq(noisy[int(cell.y)][int(cell.x)], site.glyph, "site footprint locked")
	t.eq(Generator.check_world("res://content/base/world"), [], "standalone world checker real base")
	return true
