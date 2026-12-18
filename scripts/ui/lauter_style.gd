extends RefCounted
## Lauter: the in-game photo app ("pictures speak lauter than words").
## (12-17) Its own look, so opening it feels like opening a new app instead of
## another chalkboard tab on the brewery computer. Palette "Hop Garden" from the
## style canvas: soft sage, fresh-hop green, sunny gold, cream cards.
##
## Use:  some_root_control.theme = LauterStyle.build_theme()
##       var bar := LauterStyle.top_bar(); bar.add_child(header)   # green top bar
##       header.add_child(LauterStyle.brand())   # pint + plate + tagline
## Loaded by path (no class_name) so it works without the editor re-scanning.

const NLS = preload("res://scripts/ui/nl_style.gd")
const Logo = preload("res://scripts/ui/lauter_logo.gd")
const Mark = preload("res://scripts/ui/lauter_mark.gd")

# ── Hop Garden ───────────────────────────────────────────────────────────────
const BG        := Color("EEF3E2")
const DOTS      := Color("C3D7A3")
const PANEL     := Color("FFFDF7")
const LINE      := Color("D3DFBE")
const TEXT      := Color("2F3A24")
const SUB       := Color("6C7A58")
const ACCENT    := Color("6F9A4B")
const ACCENT_DK := Color("4E7A2E")
const ON_ACCENT := Color("FFFFFF")
const CHIP      := Color("E6EFD6")
const TRACK     := Color("DDE7CB")
const GOLD      := Color("F2C46B")
const SHADOW    := Color(0.2, 0.28, 0.12, 0.14)
# Status colors that read on the light background.
const GOOD      := Color("3F8A3A")
const WARN      := Color("B9741C")
const BAD       := Color("B8453A")
const YOU       := Color("2F6FA0")
# The app's top bar is hop green, so the cream foam of the pint stands out (12-17).
const TOP       := Color("5C8A3C")
const TOP_TEXT  := Color("FFFDF7")
const TOP_SUB   := Color("E6EFD6")

const TAGLINE := "pictures speak lauter than words"


## The round logo lettering, for section headings inside the app.
static func heading_font() -> Font:
	return Logo.logo_font()


static func heading(l: Label, size: int = 20, color: Color = TEXT) -> void:
	if l == null:
		return
	l.add_theme_font_override("font", heading_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)


## Pint + "lauter" plate + tagline, for the top bar of every Lauter screen.
static func brand(plate_width: float = 170.0) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark = Mark.new()
	mark.custom_minimum_size = Vector2(46, 46)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mark)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var logo = Logo.new()
	logo.shape = "bar"
	logo.slit_scale = 1.9
	logo.custom_minimum_size = Vector2(plate_width, plate_width * 190.0 / 600.0)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(logo)
	var tag := Label.new()
	tag.text = TAGLINE
	tag.add_theme_font_override("font", NLS.note_font())
	tag.add_theme_font_size_override("font_size", 17)
	tag.add_theme_color_override("font_color", TOP_SUB)
	col.add_child(tag)
	return row


## The hop-green bar that holds the header row of every Lauter screen.
## Put the header HBoxContainer inside it.
static func top_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	var sb := _box(TOP, TOP.darkened(0.15), 0, 16, 16.0, 8.0)
	sb.shadow_color = SHADOW
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0, 2)
	bar.add_theme_stylebox_override("panel", sb)
	return bar


## The app's background: sage with soft hop-green bubbles drifting up.
static func backdrop(bg: ColorRect) -> void:
	if bg == null:
		return
	bg.color = BG
	var bubbles = NLS._BubbleField.new()
	bubbles.bubble_color = DOTS
	bubbles.alpha = 0.55
	bg.add_child(bubbles)


static func _box(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0,
		radius: int = 12, pad_x: float = 12.0, pad_y: float = 8.0) -> StyleBoxFlat:
	return NLS.box(bg, border, border_w, radius, pad_x, pad_y)


static func _ring(radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = ACCENT_DK
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(radius)
	sb.set_expand_margin_all(3.0)
	sb.anti_aliasing = true
	return sb


## A cream card with a soft shadow (posts, side panels).
static func card(radius: int = 16, pad: float = 12.0) -> StyleBoxFlat:
	var sb := _box(PANEL, LINE, 2, radius, pad, pad)
	sb.shadow_color = SHADOW
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	return sb


## Theme for everything inside Lauter. Set it on the screen's root Control.
static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = NLS.ui_font()
	t.default_font_size = 16

	var panel := card(18, 14.0)
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "PopupPanel", _box(PANEL, LINE, 2, 12, 8.0, 8.0))
	t.set_stylebox("panel", "PopupMenu", _box(PANEL, LINE, 2, 10, 8.0, 6.0))
	t.set_stylebox("hover", "PopupMenu", _box(ACCENT, Color(0, 0, 0, 0), 0, 8, 8.0, 4.0))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", ON_ACCENT)
	t.set_stylebox("panel", "TooltipPanel", _box(PANEL, LINE, 2, 8, 10.0, 6.0))
	t.set_color("font_color", "TooltipLabel", TEXT)

	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)

	# Buttons: soft green pills; hop green when hovered / pressed.
	var b_normal := _box(CHIP, LINE, 2, 22, 12.0, 6.0)
	var b_hover := _box(ACCENT, ACCENT_DK, 2, 22, 12.0, 6.0)
	var b_pressed := _box(ACCENT_DK, ACCENT_DK, 2, 22, 12.0, 6.0)
	var b_disabled := _box(Color(CHIP, 0.55), Color(LINE, 0.6), 2, 22, 12.0, 6.0)
	for ty in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", ty, b_normal)
		t.set_stylebox("hover", ty, b_hover)
		t.set_stylebox("pressed", ty, b_pressed)
		t.set_stylebox("hover_pressed", ty, b_pressed)
		t.set_stylebox("disabled", ty, b_disabled)
		t.set_stylebox("focus", ty, _ring(22))
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_hover_color", ty, ON_ACCENT)
		t.set_color("font_pressed_color", ty, ON_ACCENT)
		t.set_color("font_hover_pressed_color", ty, ON_ACCENT)
		t.set_color("font_focus_color", ty, TEXT)
		t.set_color("font_disabled_color", ty, Color(TEXT, 0.4))
	for ty in ["CheckBox", "CheckButton"]:
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_hover_color", ty, ACCENT_DK)
		t.set_color("font_pressed_color", ty, TEXT)
		t.set_color("font_hover_pressed_color", ty, ACCENT_DK)
		t.set_color("font_focus_color", ty, TEXT)
		t.set_stylebox("focus", ty, _ring(10))

	var tab_sel := _box(ACCENT, Color(0, 0, 0, 0), 0, 12, 14.0, 6.0)
	tab_sel.set_corner_radius_all(0)
	tab_sel.corner_radius_top_left = 12
	tab_sel.corner_radius_top_right = 12
	var tab_off := tab_sel.duplicate() as StyleBoxFlat
	tab_off.bg_color = CHIP
	for ty in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", ty, tab_sel)
		t.set_stylebox("tab_unselected", ty, tab_off)
		t.set_stylebox("tab_hovered", ty, tab_off)
		t.set_stylebox("tab_focus", ty, _ring(12))
		t.set_color("font_selected_color", ty, ON_ACCENT)
		t.set_color("font_unselected_color", ty, TEXT)
		t.set_color("font_hovered_color", ty, TEXT)
	t.set_stylebox("panel", "TabContainer", _box(PANEL, LINE, 2, 10, 8.0, 8.0))

	for ty in ["ItemList", "Tree"]:
		t.set_stylebox("panel", ty, _box(PANEL, LINE, 2, 10, 8.0, 8.0))
		t.set_stylebox("selected", ty, _box(ACCENT, Color(0, 0, 0, 0), 0, 8, 6.0, 2.0))
		t.set_stylebox("selected_focus", ty, _box(ACCENT, Color(0, 0, 0, 0), 0, 8, 6.0, 2.0))
		t.set_stylebox("cursor", ty, _ring(8))
		t.set_stylebox("cursor_unfocused", ty, _box(Color(0, 0, 0, 0), LINE, 2, 8, 6.0, 2.0))
		t.set_stylebox("hovered", ty, _box(CHIP, Color(0, 0, 0, 0), 0, 8, 6.0, 2.0))
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_selected_color", ty, ON_ACCENT)
		t.set_color("font_hovered_color", ty, TEXT)

	for ty in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", ty, _box(Color.WHITE, LINE, 2, 10, 10.0, 6.0))
		t.set_stylebox("focus", ty, _box(Color.WHITE, ACCENT, 3, 10, 10.0, 6.0))
		t.set_stylebox("read_only", ty, _box(CHIP, LINE, 2, 10, 10.0, 6.0))
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_placeholder_color", ty, Color(TEXT, 0.45))
		t.set_color("font_selected_color", ty, TEXT)
		t.set_color("caret_color", ty, TEXT)
		t.set_color("selection_color", ty, Color(GOLD, 0.6))
		t.set_color("font_readonly_color", ty, Color(TEXT, 0.6))

	t.set_stylebox("background", "ProgressBar", _box(TRACK, Color(0, 0, 0, 0), 0, 9, 0.0, 0.0))
	t.set_stylebox("fill", "ProgressBar", _box(ACCENT, Color(0, 0, 0, 0), 0, 9, 0.0, 0.0))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_constant("outline_size", "ProgressBar", 0)
	for ty in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", ty, _box(TRACK, Color(0, 0, 0, 0), 0, 6, 0.0, 4.0))
		t.set_stylebox("grabber_area", ty, _box(ACCENT, Color(0, 0, 0, 0), 0, 6, 0.0, 4.0))
		t.set_stylebox("grabber_area_highlight", ty, _box(ACCENT_DK, Color(0, 0, 0, 0), 0, 6, 0.0, 4.0))
	for ty in ["HScrollBar", "VScrollBar"]:
		t.set_stylebox("scroll", ty, _box(Color(TRACK, 0.6), Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))
		t.set_stylebox("grabber", ty, _box(Color(SUB, 0.55), Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))
		t.set_stylebox("grabber_highlight", ty, _box(ACCENT, Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))
		t.set_stylebox("grabber_pressed", ty, _box(ACCENT_DK, Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))

	var line := StyleBoxLine.new()
	line.color = LINE
	line.thickness = 2
	t.set_stylebox("separator", "HSeparator", line)
	var vline := line.duplicate() as StyleBoxLine
	vline.vertical = true
	t.set_stylebox("separator", "VSeparator", vline)
	return t
