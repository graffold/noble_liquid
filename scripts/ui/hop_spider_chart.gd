# hop_spider_chart.gd — flavor/aroma spider (radar) graph for bred hop cultivars.
# Spokes: Citrus, Tropical, Berry/Stonefruit, Floral, Herbal/Spicy, Pine/Resin,
# Dank. Footer prints AA% and X-Flavor. Optional parent overlay for comparison.
# Fruit co-cultivation (FruitCoculture) shows as a GOLD band: the green shape is
# the hop's own genetics, the gold beyond it on a spoke is what the fruit growing
# in the Breeding House added, and the spoke label reads e.g. "Citrus 6.9 +0.9".
class_name HopSpiderChart
extends Control

const AXES: Array = [
	"citrus", "tropical", "berry_stonefruit", "floral",
	"herbal_spicy", "pine_resin", "dank",
]
const GRID_COLOR := Color(0.6, 0.6, 0.6, 0.28)
const LABEL_COLOR := Color(0.78, 0.82, 0.72)
const FILL_COLOR := Color(0.45, 0.78, 0.38, 0.22)
const STROKE_COLOR := Color(0.55, 0.88, 0.42, 0.95)
const PARENT_COLOR := Color(0.75, 0.72, 0.45, 0.85)
const BOOST_COLOR := Color(1.0, 0.78, 0.25, 0.95)
const BASE_FILL := Color(0.24, 0.42, 0.2, 0.92)
const FOOTER_H := 36.0
const LABEL_PAD := 52.0

var axes_values: Dictionary = {}
var parent_values: Dictionary = {}
var boost_values: Dictionary = {}    # points fruit added per spoke
var aa_pct: float = 0.0
var x_flavor: int = 0
var title: String = ""


func _ready() -> void:
	resized.connect(queue_redraw)
	if custom_minimum_size == Vector2.ZERO:     # keep a size the caller already set
		custom_minimum_size = Vector2(280, 260)


func set_profile(profile: Dictionary, parent_profile: Dictionary = {}) -> void:
	axes_values = (profile.get("axes", {}) as Dictionary).duplicate()
	aa_pct = float(profile.get("aa_pct", profile.get("aa", 0.0)))
	x_flavor = int(profile.get("x_flavor", 0))
	title = String(profile.get("name", ""))
	parent_values = (parent_profile.get("axes", {}) as Dictionary).duplicate() if not parent_profile.is_empty() else {}
	boost_values = {}
	var b: Dictionary = profile.get("boost_axes", {})
	for axis in b:
		if float(b[axis]) > 0.0:
			boost_values[axis] = float(b[axis])
	queue_redraw()


## The hop's own spokes, before any fruit boost.
func base_values() -> Dictionary:
	var out: Dictionary = {}
	for axis in AXES:
		out[axis] = maxf(float(axes_values.get(axis, 0.0)) - float(boost_values.get(axis, 0.0)), 0.0)
	return out


func _pt(i: int, value: float, c: Vector2, r: float) -> Vector2:
	var n: int = AXES.size()
	var a := -PI / 2.0 + float(i) * TAU / float(n)
	return c + Vector2(cos(a), sin(a)) * r * clampf(value / 10.0, 0.0, 1.0)


func _draw() -> void:
	var n: int = AXES.size()
	var radar_h: float = maxf(size.y - FOOTER_H, 80.0)
	var c := Vector2(size.x * 0.5, radar_h * 0.5)
	var r: float = maxf(minf(c.x, c.y) - LABEL_PAD, 16.0)
	for ring in 4:
		var rv: float = 10.0 * float(ring + 1) / 4.0
		var pts := PackedVector2Array()
		for i in n:
			pts.append(_pt(i, rv, c, r))
		pts.append(pts[0])
		draw_polyline(pts, GRID_COLOR, 1.0)
	for i in n:
		draw_line(c, _pt(i, 10.0, c, r), GRID_COLOR, 1.0)

	if not parent_values.is_empty():
		_draw_poly(parent_values, c, r, PARENT_COLOR, false, true)
	if not axes_values.is_empty():
		if boost_values.is_empty():
			_draw_poly(axes_values, c, r, STROKE_COLOR, true, false)
		else:
			# gold = with the fruit; the hop's own genetics drawn solid on top,
			# so the gold you can still see IS the boost
			_draw_poly(axes_values, c, r, BOOST_COLOR, true, false, 0.55)
			_draw_poly(base_values(), c, r, STROKE_COLOR, true, false, 0.0)
			var base_fill := PackedVector2Array()
			for i in n:
				base_fill.append(_pt(i, float(base_values()[AXES[i]]), c, r))
			draw_colored_polygon(base_fill, BASE_FILL)
			_draw_poly(base_values(), c, r, STROKE_COLOR, false, false)
			for i in n:
				var axis: String = String(AXES[i])
				if boost_values.has(axis):
					var base: float = float(axes_values.get(axis, 0.0)) - float(boost_values[axis])
					draw_line(_pt(i, base, c, r), _pt(i, float(axes_values[axis]), c, r), BOOST_COLOR, 4.0, true)
					draw_circle(_pt(i, float(axes_values[axis]), c, r), 4.0, BOOST_COLOR)

	var font := get_theme_default_font()
	if font != null:
		for i in n:
			var axis: String = String(AXES[i])
			var label: String = HopFlavorProfile.axis_label(axis)
			var score: float = float(axes_values.get(axis, 0.0))
			var text := "%s %.1f" % [label, score]
			var boost_text := ""
			if boost_values.has(axis):
				var bv: float = float(boost_values[axis])
				boost_text = " +%.1f" % bv if bv >= 0.05 else " +<0.1"
			var a := -PI / 2.0 + float(i) * TAU / float(n)
			var anchor := c + Vector2(cos(a), sin(a)) * (r + 8.0)
			var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
			var bs := font.get_string_size(boost_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11) if boost_text != "" else Vector2.ZERO
			var full_w := ts.x + bs.x
			var pos := Vector2(anchor.x - full_w * 0.5, anchor.y + ts.y * 0.3)
			if cos(a) > 0.3:
				pos.x = anchor.x
			elif cos(a) < -0.3:
				pos.x = anchor.x - full_w
			draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, LABEL_COLOR)
			if boost_text != "":
				draw_string(font, pos + Vector2(ts.x, 0), boost_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, BOOST_COLOR)
		if not boost_values.is_empty():
			# legend, top-left
			draw_rect(Rect2(8, 6, 12, 10), STROKE_COLOR.darkened(0.2))
			draw_string(font, Vector2(24, 15), "hop genetics", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, LABEL_COLOR)
			draw_rect(Rect2(8, 22, 12, 10), BOOST_COLOR)
			draw_string(font, Vector2(24, 31), "fruit boost", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, BOOST_COLOR)
		var footer := "AA%%  %.1f    X-Flavor  %+d" % [aa_pct, x_flavor]
		if title != "":
			footer = "%s   ·   %s" % [title, footer]
		draw_string(font, Vector2(8, size.y - 12), footer, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.9, 0.75))


func _draw_poly(values: Dictionary, c: Vector2, r: float, col: Color, fill: bool, dashed: bool, fill_alpha: float = 0.22) -> void:
	var n: int = AXES.size()
	var poly := PackedVector2Array()
	for i in n:
		poly.append(_pt(i, float(values.get(AXES[i], 0.0)), c, r))
	if fill and poly.size() >= 3 and fill_alpha > 0.0:
		var fc := col
		fc.a = fill_alpha
		draw_colored_polygon(poly, fc)
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		if dashed:
			draw_dashed_line(a, b, col, 1.5, 5.0)
		else:
			draw_line(a, b, col, 2.0, true)
	if fill:
		for p in poly:
			draw_circle(p, 3.0, col)
