extends RefCounted

const Fonts = preload("res://game/ui/shared/fonts.gd")

const INK := Color("e3edf3")
const MUTED := Color("91a7b6")
const BACKGROUND := Color("101b27")
const PANEL := Color("182939")
const BORDER := Color("304858")
const CYAN := Color("66d6db")
const AMBER := Color("edbd68")

static func box(fill: Color, edge: Color = BORDER, radius: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style

static func create_theme() -> Theme:
	var value := Theme.new()
	var font: Font = Fonts.portable_font()
	value.default_font = font
	value.default_font_size = 18
	for kind: String in ["Label", "Button", "LineEdit", "TextEdit", "RichTextLabel", "CheckButton", "OptionButton", "PopupMenu", "TooltipLabel"]:
		value.set_color("font_color", kind, INK)
		value.set_font("font", kind, font)
	for role: String in ["normal_font", "bold_font", "italics_font", "bold_italics_font", "mono_font"]:
		value.set_font(role, "RichTextLabel", font)
	value.set_color("font_disabled_color", "Button", MUTED)
	value.set_color("font_placeholder_color", "LineEdit", MUTED)
	value.set_stylebox("panel", "PanelContainer", box(PANEL))
	for kind: String in ["Button", "OptionButton"]:
		value.set_stylebox("normal", kind, box(Color("213647")))
		value.set_stylebox("hover", kind, box(Color("294655"), CYAN))
		value.set_stylebox("pressed", kind, box(Color("234d58"), CYAN))
		value.set_stylebox("disabled", kind, box(Color("172634")))
		value.set_stylebox("focus", kind, box(Color(0, 0, 0, 0), AMBER))
	value.set_stylebox("normal", "LineEdit", box(BACKGROUND))
	value.set_stylebox("focus", "LineEdit", box(BACKGROUND, CYAN))
	for kind: String in ["VBoxContainer", "HBoxContainer"]:
		value.set_constant("separation", kind, 10)
	return value
