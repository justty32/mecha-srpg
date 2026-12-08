extends SceneTree

const Fonts = preload("res://game/ui/shared/fonts.gd")
const Support = preload("res://tests/godot/test_support.gd")

func _initialize() -> void:
	var t := Support.new()
	var font: Font = Fonts.portable_font()
	t.ok(font is FontVariation and font.base_font is FontFile, "portable font uses bundled FontFile with explicit weight")
	var files: Array[Font] = [font]
	files.append_array(font.fallbacks)
	t.eq(files.size(), 109, "all official Unicode shards and Japanese name supplement loaded")
	var allowed: Array = []
	var server: TextServer = TextServerManager.get_primary_interface()
	var weight_tag: int = 0x77676874
	var verified_weight_rids: int = 0
	var verified_static_weights: int = 0
	for file: Font in files:
		var font_file: FontFile = file.base_font if file is FontVariation else file
		t.ok(font_file != null and not font_file.allow_system_fallback, "system fallback explicitly disabled")
		t.eq(file.variation_opentype.get(weight_tag), 400.0, "official CSS weight 400 applied")
		allowed.append_array(file.get_rids())
	var corpus: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/godot/oracles/ui/font-characters.json"))
	var missing: String = ""
	for character: String in str(corpus.characters):
		if not font.has_char(character.unicode_at(0)):
			missing += character
	print("PORTABLE_FONT name=", font.get_font_name(), " corpus=", str(corpus.characters).length(), " missing=", missing)
	t.eq(missing, "", "actual CJK corpus fully supported without system fonts")
	var missing_visible: String = ""
	for character: String in str(corpus.visible_characters):
		if not font.has_char(character.unicode_at(0)):
			missing_visible += character
	print("PORTABLE_VISIBLE count=", str(corpus.visible_characters).length(), " missing=", missing_visible)
	t.eq(missing_visible, "", "actual nonblank punctuation and symbols supported")
	var line := TextLine.new()
	line.add_string("2108 地月機甲戰爭艦隊營運百科 確認取消損毀", font, 18)
	var glyphs: Array = TextServerManager.get_primary_interface().shaped_text_get_glyphs(line.get_rid())
	t.ok(not glyphs.is_empty(), "portable text shaped")
	for glyph: Dictionary in glyphs:
		t.ok(int(glyph.get("index", 0)) != 0, "portable nonzero glyph index")
		t.ok(glyph.get("font_rid") in allowed, "shaping uses only bundled font RIDs")
	# 先真實shape/查字，確保FreeType的lazy face已初始化，再讀native軸。
	for file: Font in files:
		var base: FontFile = file.base_font
		var supported: Dictionary = base.get_supported_variation_list()
		if file == font:
			print("PORTABLE_AXES supported=", supported, " raw_weight=", base.get_font_weight(), " name_weight=", server.name_to_tag("weight"), " name_wght=", server.name_to_tag("wght"))
		if supported.has(weight_tag) or supported.has("weight") or supported.has("wght"):
			var coordinates: Dictionary = server.font_get_variation_coordinates(file.get_rids()[0])
			t.eq(coordinates.get(weight_tag, coordinates.get("weight", coordinates.get("wght"))), 400.0, "native variation RID uses weight 400")
			verified_weight_rids += 1
		else:
			t.eq(base.get_font_weight(), 400, "native static font weight is 400")
			verified_static_weights += 1
	t.eq(verified_weight_rids + verified_static_weights, 109, "every bundled face has actual weight 400 evidence")
	print("PORTABLE_WEIGHT native_variable_rids=", verified_weight_rids, " static_faces=", verified_static_weights)
	print("PORTABLE_SHAPING glyphs=", glyphs.size())
	print("RESULT %s passed %s failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)
