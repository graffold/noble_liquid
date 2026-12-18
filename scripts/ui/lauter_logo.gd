extends Control
## Lauter's wordmark: the word "lauter" cut out of a stainless false bottom plate,
## with golden wort showing through the letters.
## (12-17) From the "Lauter · cut out of a false bottom" board on the style canvas.
##
##   shape = "bar"   rounded plate (600 x 190 design units) for headers
##   shape = "disk"  round plate (300 x 300) for the opening screen
##   fill  = 0 → 1   how far the wort has risen in the letters (the opening screen
##                   animates this; everywhere else it stays 1)
##   slit_scale      bigger, fewer slits for small sizes so it still reads

const STEEL   := Color("D3DCE1")
const STEEL_D := Color("8C9DA7")
const EDGE    := Color("5E6E77")
const SLIT    := Color("4A5962")
const EMPTY   := Color("3A4650")   # an empty letter: you see the dark tun below
const WORT    := Color("E9AE48")
const WORT_HI := Color("F6CF7A")
const WORD    := "lauter"
const LOGO_FONT_FILE := "res://assets/fonts/FuzzyBubbles-Bold.ttf"
const NLS = preload("res://scripts/ui/nl_style.gd")

@export_enum("bar", "disk") var shape: String = "bar"
@export var fill: float = 1.0:
	set(v):
		fill = clampf(v, 0.0, 1.0)
		_layout_fill()
@export var slit_scale: float = 1.0

static var _logo_font: Font = null

var _clip: Control      # grows upward with `fill`, clips the golden letters
var _gold: Control      # draws the golden letters, inside _clip


## The round lettering of the logo (Fuzzy Bubbles Bold). If that font isn't in
## the project yet, a heavy Nunito stands in.
static func logo_font() -> Font:
	if _logo_font == null:
		var f: Font = null
		if ResourceLoader.exists(LOGO_FONT_FILE):
			f = load(LOGO_FONT_FILE) as Font
		if f == null and FileAccess.file_exists(LOGO_FONT_FILE):
			var ff := FontFile.new()
			if ff.load_dynamic_font(LOGO_FONT_FILE) == OK:
				f = ff
		if f == null:
			var fv := FontVariation.new()
			fv.base_font = NLS._font("Nunito-Variable.ttf")
			var ts := TextServerManager.get_primary_interface()
			if ts:
				fv.variation_opentype = {ts.name_to_tag("wght"): 900}
			f = fv
		_logo_font = f
	return _logo_font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)
	_gold = Control.new()
	_gold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gold.draw.connect(_draw_gold)
	_clip.add_child(_gold)
	resized.connect(_layout_fill)
	_layout_fill()


func _layout_fill() -> void:
	if _clip == null:
		return
	var h: float = size.y * fill
	_clip.position = Vector2(0, size.y - h)
	_clip.size = Vector2(size.x, h)
	_gold.position = Vector2(0, -(size.y - h))   # keep the letters still while the clip grows
	_gold.size = size
	_gold.queue_redraw()
	queue_redraw()


# ── geometry ────────────────────────────────────────────────────────────────

func _design() -> Vector2:
	return Vector2(600, 190) if shape == "bar" else Vector2(300, 300)


func _scale_and_origin() -> Array:
	var d := _design()
	var s: float = minf(size.x / d.x, size.y / d.y)
	var o := (size - d * s) * 0.5
	return [s, o]


func _text_pos(s: float, o: Vector2, fsize: int) -> Vector2:
	var font := logo_font()
	var w: float = font.get_string_size(WORD, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var cx: float = 300.0 if shape == "bar" else 150.0
	# Nudge the baseline so the letters sit in the middle whatever font is used.
	var asc: float = font.get_ascent(fsize)
	var desc: float = font.get_descent(fsize)
	var mid_y: float = (95.0 if shape == "bar" else 150.0) * s
	var y: float = mid_y + (asc - desc) * 0.5 - desc * 0.15
	return o + Vector2(cx * s - w * 0.5, y)


func _font_size(s: float) -> int:
	return maxi(8, int((132.0 if shape == "bar" else 86.0) * s))


# ── drawing ─────────────────────────────────────────────────────────────────

func _draw() -> void:
	var so := _scale_and_origin()
	var s: float = so[0]
	var o: Vector2 = so[1]
	if s <= 0.0:
		return
	var font := logo_font()
	var fsize := _font_size(s)
	var tp := _text_pos(s, o, fsize)

	if shape == "bar":
		var plate := StyleBoxFlat.new()
		plate.bg_color = STEEL
		plate.border_color = EDGE
		plate.set_border_width_all(maxi(1, int(round(5.0 * s))))
		plate.set_corner_radius_all(int(34.0 * s))
		plate.anti_aliasing = true
		draw_style_box(plate, Rect2(o + Vector2(6, 6) * s, Vector2(588, 178) * s))
		_slits(o, s, Rect2(26, 32, 548, 128), 12.0, 24.0, 8.0, 3.6, -1.0)
		var hi := StyleBoxFlat.new()
		hi.draw_center = false
		hi.border_color = Color(1, 1, 1, 0.6)
		hi.set_border_width_all(maxi(1, int(round(2.0 * s))))
		hi.set_corner_radius_all(int(26.0 * s))
		hi.anti_aliasing = true
		draw_style_box(hi, Rect2(o + Vector2(16, 16) * s, Vector2(568, 158) * s))
		var x := 50
		while x < 560:
			draw_circle(o + Vector2(x, 22) * s, 3.6 * s, STEEL_D)
			draw_circle(o + Vector2(x, 168) * s, 3.6 * s, STEEL_D)
			x += 64
	else:
		var c := o + Vector2(150, 150) * s
		draw_circle(c, 144.0 * s, STEEL)
		_slits(o, s, Rect2(30, 30, 240, 240), 11.0, 20.0, 7.0, 3.6, 118.0)
		draw_arc(c, 114.0 * s, 0.0, TAU, 96, Color(1, 1, 1, 0.5), maxf(1.0, 2.0 * s), true)
		draw_arc(c, 144.0 * s, 0.0, TAU, 128, EDGE, maxf(1.5, 6.0 * s), true)
		for i in 12:
			var a: float = i / 12.0 * TAU
			draw_circle(c + Vector2(cos(a), sin(a)) * 129.0 * s, 3.6 * s, STEEL_D)

	# A clean steel border round each letter (the slits stop short of the cut).
	var halo: int = maxi(2, int((20.0 if shape == "bar" else 16.0) * s * maxf(1.0, slit_scale * 0.7)))
	draw_string_outline(font, tp, WORD, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, halo, STEEL)
	# The cut-out itself: dark until the wort rises into it.
	draw_string(font, tp, WORD, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, EMPTY)
	draw_string_outline(font, tp, WORD, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, maxi(1, int(3.0 * s)), EDGE)


func _draw_gold() -> void:
	var so := _scale_and_origin()
	var s: float = so[0]
	var o: Vector2 = so[1]
	if s <= 0.0:
		return
	var font := logo_font()
	var fsize := _font_size(s)
	var tp := _text_pos(s, o, fsize)
	_gold.draw_string(font, tp, WORD, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, WORT)
	# The wort's surface line, while it's still rising.
	if fill < 0.999:
		var top_y: float = size.y * (1.0 - fill)
		_gold.draw_line(Vector2(0, top_y + 1.0), Vector2(size.x, top_y + 1.0), Color(WORT_HI, 0.9), maxf(1.0, 2.0 * s))
	_gold.draw_string_outline(font, tp, WORD, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, maxi(1, int(3.0 * s)), EDGE)


## Rows of milled slits, staggered like a real false bottom.
## r > 0 keeps them inside a circle of that radius (round plate).
func _slits(o: Vector2, s: float, area: Rect2, step: float, slot: float, gap: float, th: float, r: float) -> void:
	var k: float = slit_scale
	step *= k; slot *= k; gap *= k; th *= k
	var row := 0
	var yy: float = area.position.y + step * 0.5
	while yy < area.end.y:
		var x0: float = area.position.x - (row % 2) * (slot + gap) * 0.5
		var lo: float = area.position.x
		var hi: float = area.end.x
		if r > 0.0:
			var dy: float = yy - 150.0
			if absf(dy) >= r:
				yy += step; row += 1
				continue
			var half: float = sqrt(r * r - dy * dy)
			lo = 150.0 - half
			hi = 150.0 + half
		var xx: float = x0
		while xx < hi:
			var a: float = maxf(xx, lo)
			var b: float = minf(xx + slot, hi)
			if b - a > 2.0:
				draw_rect(Rect2(o + Vector2(a, yy - th * 0.5) * s, Vector2(b - a, th) * s), SLIT)
			xx += slot + gap
		yy += step
		row += 1
