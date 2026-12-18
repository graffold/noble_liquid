class_name NLStyle
extends RefCounted
## Noble Liquid chalkboard look: colors, fonts and the shared Theme.
##
## (12-08) Built from the "Noble Liquid Style Options" design canvas.
##   Day   = palette J "Tipsy Pastel"  (logo-blue chalkboard, pastel gold, peach)
##   Night = palette I "Berry Gose"    (dusty plum board, berry, lavender, butter)
## Fonts (all free for commercial use; licenses + FONT_CREDITS.txt in assets/fonts):
##   Fredericka the Great → big titles      Londrina Sketch → signs / headers
##   Gochi Hand → menus, tap lists, buttons Caveat → notes, tips, recipes
##   Rock Salt → tiny stamps (sparingly)    Nunito → plain UI text and numbers
##
## The autoload "NLTheme" (nl_theme_autoload.gd) applies build_theme() to the whole
## game, so every menu built in code picks up the look without touching it.

# ── Day palette (J) ──────────────────────────────────────────────────────────
const BOARD      := Color("2F5F78")
const BOARD_DARK := Color("24506A")
const WOOD       := Color("8B5A3C")
const CHALK      := Color("FBF5F0")
const CHALK_SOFT := Color("CFE0E8")
const GOLD       := Color("F2CF7E")
const PEACH      := Color("F5B5A8")
const SKY        := Color("A9D0E0")
const MINT       := Color("9FD3B0")
const INK        := Color("22303A")
const OAT        := Color("F4F1EA")
const WORT       := Color("E3A345")

# ── Night palette (I) ────────────────────────────────────────────────────────
const NIGHT_BOARD := Color("4A3B57")
const NIGHT_WOOD  := Color("A98467")
const NIGHT_GOLD  := Color("F9D27A")
const BERRY       := Color("F4A6B8")
const LAVENDER    := Color("B9A7E0")
const NIGHT_SOFT  := Color("D9CFE2")

const FONT_DIR := "res://assets/fonts/"

## Loaded by path (not by class name) so this works even before the Godot editor
## has re-scanned the project.
const _BubbleField = preload("res://scripts/ui/nl_bubble_field.gd")

static var _fonts: Dictionary = {}


static func _font(file: String) -> Font:
	if not _fonts.has(file):
		var path := FONT_DIR + file
		var f: Font = null
		if ResourceLoader.exists(path):
			f = load(path) as Font
		if f == null and FileAccess.file_exists(path):
			# Not imported yet (editor hasn't scanned) — read the .ttf directly.
			var ff := FontFile.new()
			if ff.load_dynamic_font(path) == OK:
				f = ff
		_fonts[file] = f if f != null else ThemeDB.fallback_font
	return _fonts[file]


## Big game titles ("Noble Liquid").
static func title_font() -> Font:
	return _font("FrederickaTheGreat-Regular.ttf")


## Signs and section headers.
static func header_font() -> Font:
	return _font("LondrinaSketch-Regular.ttf")


## Menus, tap lists, buttons.
static func hand_font() -> Font:
	return _font("GochiHand-Regular.ttf")


## Notes, tips, recipes.
static func note_font() -> Font:
	return _font("Caveat.ttf")


## Little stamps ("Fresh today!") — use sparingly, it's hard to read.
static func stamp_font() -> Font:
	return _font("RockSalt-Regular.ttf")


## Plain UI text: Nunito at semi-bold weight.
static func ui_font() -> Font:
	if not _fonts.has("_ui"):
		var fv := FontVariation.new()
		fv.base_font = _font("Nunito-Variable.ttf")
		var ts := TextServerManager.get_primary_interface()
		if ts:
			fv.variation_opentype = {ts.name_to_tag("wght"): 600}
		_fonts["_ui"] = fv
	return _fonts["_ui"]


## A rounded StyleBoxFlat. border_w = 0 → no border.
static func box(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0,
		radius: int = 12, pad_x: float = 12.0, pad_y: float = 8.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.anti_aliasing = true
	return sb


## A gold outline drawn around whatever has controller / keyboard focus.
static func focus_ring(radius: int = 22) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = GOLD
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(radius)
	sb.set_expand_margin_all(3.0)
	sb.anti_aliasing = true
	return sb


## The whole-game Theme.
static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = ui_font()
	t.default_font_size = 16

	# ── Panels: chalkboard in a wood frame ──
	var board := box(BOARD, WOOD, 4, 14, 10.0, 10.0)
	t.set_stylebox("panel", "Panel", board)
	t.set_stylebox("panel", "PanelContainer", board)
	t.set_stylebox("panel", "PopupPanel", board)
	t.set_stylebox("panel", "PopupMenu", box(BOARD, WOOD, 4, 10, 8.0, 6.0))
	t.set_stylebox("hover", "PopupMenu", box(GOLD, Color(0, 0, 0, 0), 0, 8, 8.0, 4.0))
	t.set_color("font_color", "PopupMenu", CHALK)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_stylebox("panel", "TooltipPanel", box(OAT, WOOD, 2, 8, 10.0, 6.0))
	t.set_color("font_color", "TooltipLabel", INK)

	# ── Text ──
	t.set_color("font_color", "Label", CHALK)
	t.set_color("default_color", "RichTextLabel", CHALK)

	# ── Buttons: chalk pill; gold when hovered / pressed; gold ring on focus ──
	var b_normal := box(BOARD_DARK, Color(CHALK_SOFT, 0.55), 2, 22, 12.0, 6.0)
	var b_hover := box(GOLD, GOLD.darkened(0.2), 2, 22, 12.0, 6.0)
	var b_pressed := box(GOLD.darkened(0.08), GOLD.darkened(0.3), 2, 22, 12.0, 6.0)
	var b_disabled := box(Color(BOARD_DARK, 0.6), Color(CHALK_SOFT, 0.25), 2, 22, 12.0, 6.0)
	for ty in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", ty, b_normal)
		t.set_stylebox("hover", ty, b_hover)
		t.set_stylebox("pressed", ty, b_pressed)
		t.set_stylebox("hover_pressed", ty, b_pressed)
		t.set_stylebox("disabled", ty, b_disabled)
		t.set_stylebox("focus", ty, focus_ring(22))
		t.set_color("font_color", ty, CHALK)
		t.set_color("font_hover_color", ty, INK)
		t.set_color("font_pressed_color", ty, INK)
		t.set_color("font_hover_pressed_color", ty, INK)
		t.set_color("font_focus_color", ty, CHALK)
		t.set_color("font_disabled_color", ty, Color(CHALK, 0.45))
	for ty in ["CheckBox", "CheckButton"]:
		t.set_color("font_color", ty, CHALK)
		t.set_color("font_hover_color", ty, GOLD)
		t.set_color("font_pressed_color", ty, CHALK)
		t.set_color("font_hover_pressed_color", ty, GOLD)
		t.set_color("font_focus_color", ty, CHALK)
		t.set_stylebox("focus", ty, focus_ring(10))

	# ── Tabs ──
	var tab_sel := box(GOLD, Color(0, 0, 0, 0), 0, 12, 14.0, 6.0)
	tab_sel.set_corner_radius_all(0)
	tab_sel.corner_radius_top_left = 12
	tab_sel.corner_radius_top_right = 12
	var tab_off := tab_sel.duplicate() as StyleBoxFlat
	tab_off.bg_color = BOARD_DARK
	var tab_hov := tab_sel.duplicate() as StyleBoxFlat
	tab_hov.bg_color = Color(GOLD, 0.35)
	for ty in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", ty, tab_sel)
		t.set_stylebox("tab_unselected", ty, tab_off)
		t.set_stylebox("tab_hovered", ty, tab_hov)
		t.set_stylebox("tab_disabled", ty, tab_off)
		t.set_stylebox("tab_focus", ty, focus_ring(12))
		t.set_color("font_selected_color", ty, INK)
		t.set_color("font_unselected_color", ty, CHALK)
		t.set_color("font_hovered_color", ty, CHALK)
		t.set_color("font_disabled_color", ty, Color(CHALK, 0.4))
	t.set_stylebox("panel", "TabContainer", box(BOARD, WOOD, 3, 10, 8.0, 8.0))

	# ── Lists ──
	var list_panel := box(BOARD_DARK, Color(CHALK_SOFT, 0.3), 2, 10, 8.0, 8.0)
	var list_sel := box(Color(GOLD, 0.92), Color(0, 0, 0, 0), 0, 8, 6.0, 2.0)
	var list_cursor := focus_ring(8)
	list_cursor.set_expand_margin_all(0.0)
	var list_cursor_off := list_cursor.duplicate() as StyleBoxFlat
	list_cursor_off.border_color = Color(GOLD, 0.35)
	for ty in ["ItemList", "Tree"]:
		t.set_stylebox("panel", ty, list_panel)
		t.set_stylebox("selected", ty, list_sel)
		t.set_stylebox("selected_focus", ty, list_sel)
		t.set_stylebox("cursor", ty, list_cursor)
		t.set_stylebox("cursor_unfocused", ty, list_cursor_off)
		t.set_stylebox("hovered", ty, box(Color(CHALK, 0.08), Color(0, 0, 0, 0), 0, 8, 6.0, 2.0))
		t.set_color("font_color", ty, CHALK)
		t.set_color("font_selected_color", ty, INK)
		t.set_color("font_hovered_color", ty, CHALK)

	# ── Text fields: paper with ink ──
	var field := box(OAT, Color(INK, 0.25), 2, 10, 10.0, 6.0)
	var field_focus := box(OAT, GOLD, 3, 10, 10.0, 6.0)
	for ty in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", ty, field)
		t.set_stylebox("focus", ty, field_focus)
		t.set_stylebox("read_only", ty, box(OAT.darkened(0.08), Color(INK, 0.15), 2, 10, 10.0, 6.0))
		t.set_color("font_color", ty, INK)
		t.set_color("font_placeholder_color", ty, Color(INK, 0.5))
		t.set_color("font_selected_color", ty, INK)
		t.set_color("caret_color", ty, INK)
		t.set_color("selection_color", ty, Color(GOLD, 0.6))
		t.set_color("font_readonly_color", ty, Color(INK, 0.6))

	# ── Bars and sliders: fill like a glass of beer ──
	t.set_stylebox("background", "ProgressBar", box(Color(CHALK, 0.18), Color(0, 0, 0, 0), 0, 9, 0.0, 0.0))
	t.set_stylebox("fill", "ProgressBar", box(GOLD, Color(0, 0, 0, 0), 0, 9, 0.0, 0.0))
	t.set_color("font_color", "ProgressBar", CHALK)
	t.set_color("font_outline_color", "ProgressBar", INK)
	t.set_constant("outline_size", "ProgressBar", 4)
	for ty in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", ty, box(Color(CHALK, 0.22), Color(0, 0, 0, 0), 0, 6, 0.0, 4.0))
		t.set_stylebox("grabber_area", ty, box(GOLD, Color(0, 0, 0, 0), 0, 6, 0.0, 4.0))
		t.set_stylebox("grabber_area_highlight", ty, box(GOLD.lightened(0.15), Color(0, 0, 0, 0), 0, 6, 0.0, 4.0))
	for ty in ["HScrollBar", "VScrollBar"]:
		t.set_stylebox("scroll", ty, box(Color(CHALK, 0.10), Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))
		t.set_stylebox("grabber", ty, box(Color(CHALK, 0.45), Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))
		t.set_stylebox("grabber_highlight", ty, box(GOLD, Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))
		t.set_stylebox("grabber_pressed", ty, box(GOLD, Color(0, 0, 0, 0), 0, 6, 2.0, 2.0))

	# ── Dividers: a chalk line ──
	var line := StyleBoxLine.new()
	line.color = Color(CHALK, 0.35)
	line.thickness = 2
	t.set_stylebox("separator", "HSeparator", line)
	var vline := line.duplicate() as StyleBoxLine
	vline.vertical = true
	t.set_stylebox("separator", "VSeparator", vline)
	return t


## Turns a mini game's dark full-screen backdrop into the chalkboard:
## board color, faint chalk bubbles drifting up, and a wood frame around the edge.
## night = true uses the plum night colors (forest / moonshine).
static func dress_backdrop(bg: ColorRect, night: bool = false) -> void:
	if bg == null:
		return
	bg.color = NIGHT_BOARD if night else BOARD
	var bubbles = _BubbleField.new()
	bubbles.bubble_color = LAVENDER if night else SKY
	bg.add_child(bubbles)
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = NIGHT_WOOD if night else WOOD
	sb.set_border_width_all(14)
	frame.add_theme_stylebox_override("panel", sb)
	bg.add_child(frame)


## Make a Label use one of the chalk fonts in one line.
static func chalk_label(l: Label, font: Font, size: int, color: Color = CHALK) -> void:
	if l == null:
		return
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)


## Brewer's tips shown on the loading screen (real rules from the game).
const TIPS: Array = [
	"Clean your tap lines every two weeks. Skip it and your beer's quality score slips.",
	"After a sour or a fruited beer, the old flavor hangs around in the line until you clean it.",
	"A steady pump in the whirlpool builds a tight trub cone, and that means more beer in the fermenter.",
	"Light beers left sitting too long after the boil can pick up a cooked-corn flavor. Knock out on time.",
	"Pitch your yeast at its own temperature. Too warm or too cold and it struggles.",
	"Running a pump against a closed valve wears its seals out fast.",
	"Mix the cave air through the vents to give a sour something nobody else can brew.",
	"Hot water does most of the work at mash in. Use the cold valve to trim the temperature.",
]
