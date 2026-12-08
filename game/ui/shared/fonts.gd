extends RefCounted

const DIRECTORY := "res://assets/ui/fonts/"
const WEIGHT_TAG: int = 0x77676874 # OpenType wght，不依TextServer別名表。
static var _cached: Font

static func portable_font() -> Font:
	if _cached != null:
		return _cached
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY + "manifest.json"))
	if not manifest is Dictionary or not manifest.get("rows") is Array or manifest.rows.size() != 109:
		push_error("缺少可攜Noto Sans TC字型manifest")
		return FontFile.new()
	var all_fonts: Array[Font] = []
	for row: Dictionary in manifest.rows:
		var path: String = DIRECTORY + str(row.file)
		var font: FontFile
		# 匯出時遵循Godot的import remap；未import的headless來源直接讀合法WOFF2。
		if FileAccess.file_exists(path + ".import"):
			font = load(path) as FontFile
		else:
			font = FontFile.new()
			font.data = FileAccess.get_file_as_bytes(path)
		if font == null:
			push_error("無法載入字型分片：" + str(row.file))
			return FontFile.new()
		font.allow_system_fallback = false
		if font.data.is_empty():
			push_error("缺少字型分片：" + str(row.file))
		var weighted := FontVariation.new()
		weighted.base_font = font
		var coordinates: Dictionary = {}
		coordinates[WEIGHT_TAG] = 400.0
		weighted.variation_opentype = coordinates
		all_fonts.append(weighted)
	# TC官方CSS第107片是Latin；其餘分片及凪的JP微子集作顯式fallback。
	var primary: Font = all_fonts[107]
	all_fonts.remove_at(107)
	primary.fallbacks = all_fonts
	_cached = primary
	return _cached
