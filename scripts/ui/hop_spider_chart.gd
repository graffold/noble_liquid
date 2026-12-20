# hop_spider_chart.gd — flavor/aroma spider (radar) graph for bred hop cultivars.
# Spokes: Citrus, Tropical, Berry/Stonefruit, Floral, Herbal/Spicy, Pine/Resin,
# Dank. Footer prints AA% and X-Flavor. Optional parent overlay for comparison.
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
const FOOTER_H := 36.0
const LABEL_PAD := 52.0

var axes_values: Dictionary = {}
var parent_values: Dictionary = {}
var aa_pct: float = 0.0
var x_flavor: int = 0
var title: String = ""


func _ready() -> void:
	resized.connect(queue_redraw)
	custom_minimum_size = Vector2(280, 260)


func set_profile(profile: Dictionary, parent_profile: Dictionary = {}) -> void:
	axes_values = (profile.get("axes", {}) as Dictionary).duplicate()
	aa_pct = float(profile.get("aa_pct", profile.get("aa", 0.0)))
	x_flavor = int(profile.get("x_flavor", 0))
	title = String(profile.get("name", ""))
	parent_values = (parent_profile.get("axes", {}) as Dictionary).duplicate() if not parent_profile.is_empty() else {}
	queue_redraw()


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
		_draw_poly(axes_values, c, r, STROKE_COLOR, true, false)

	var font := get_theme_default_font()
	if font != null:
		for i in n:
			var axis: String = String(AXES[i])
			var label: String = HopFlavorProfile.axis_label(axis)
			var score: float = float(axes_values.get(axis, 0.0))
			var text := "%s %.1f" % [label, score]
			var a := -PI / 2.0 + float(i) * TAU / float(n)
			var anchor := c + Vector2(cos(a), sin(a)) * (r + 8.0)
			var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
			var pos := Vector2(anchor.x - ts.x * 0.5, anchor.y + ts.y * 0.3)
			if cos(a) > 0.3:
				pos.x = anchor.x
			elif cos(a) < -0.3:
				pos.x = anchor.x - ts.x
			draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, LABEL_COLOR)
		var footer := "AA%%  %.1f    X-Flavor  %+d" % [aa_pct, x_flavor]
		if title != "":
			footer = "%s   ·   %s" % [title, footer]
		draw_string(font, Vector2(8, size.y - 12), footer, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.9, 0.75))


func _draw_poly(values: Dictionary, c: Vector2, r: float, col: Color, fill: bool, dashed: bool) -> void:
	var n: int = AXES.size()
	var poly := PackedVector2Array()
	for i in n:
		poly.append(_pt(i, float(values.get(AXES[i], 0.0)), c, r))
	if fill and poly.size() >= 3:
		var fc := col
		fc.a = 0.22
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
