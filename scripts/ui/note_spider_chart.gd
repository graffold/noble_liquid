# note_spider_chart.gd — a spider chart whose spokes are FLAVOR NOTES (tart,
# barnyard, wood, vinegar, the cave's note…), not the 9 style spokes of
# FlavorRadarChart. Built for blending (user 12-07): every beer gets the SAME
# spokes in the same order, so their charts line up side by side, and the blend
# can be drawn over its parts to see what each one pushes up or pulls down.
#
#   chart.set_chart(["tart", "barnyard", "wood"], [
#       {"values": {...}, "color": Color.ORANGE, "fill": true},            # the blend
#       {"values": {...}, "color": Color.GRAY, "dashed": true},            # last taste
#       {"values": {...}, "color": Color.SKY_BLUE, "width": 1.0}])         # a part
extends Control
class_name NoteSpiderChart

const GRID_COLOR  := Color(0.6, 0.6, 0.6, 0.25)
const LABEL_COLOR := Color(0.78, 0.76, 0.7)

var axes: Array = []          # note keys, clockwise from the top
var layers: Array = []        # {values: {note: 0-1}, color, fill, width, dashed}
var scale_max := 0.8          # the outer ring's intensity
var show_labels := true
var label_size := 11
var label_pad := 40.0
## Optional: note → intensity whose SCORE (0–10) is printed after each spoke's
## name ("Tart 3.5"). Usually the filled layer's values.
var score_values: Dictionary = {}
var score_color := Color(1, 1, 1)
## false = print only the score at each spoke (small charts lined up under a
## big one that carries the names, in the same spoke order).
var show_names := true

func _ready() -> void:
	resized.connect(queue_redraw)

func set_chart(axis_keys: Array, chart_layers: Array, max_value: float = -1.0) -> void:
	axes = axis_keys.duplicate()
	layers = chart_layers.duplicate()
	if max_value > 0.0:
		scale_max = max_value
	queue_redraw()

## A note's name for a spoke label.
static func note_name(key: String) -> String:
	if FlavorDatabase.has_note(key):
		var n = FlavorDatabase.get_note(key)
		if n and String(n.display) != "":
			return String(n.display)
	return key.replace("_", " ").capitalize()

## A note intensity (0–1) as the 0–10 score the charts print.
static func score(v: float) -> float:
	return snappedf(clampf(v, 0.0, 1.0) * 10.0, 0.1)

## Outer ring that fits every value, rounded up to 0.2 (at least 0.4).
static func fit_scale(value_sets: Array) -> float:
	var hi := 0.0
	for vs in value_sets:
		for k in (vs as Dictionary).keys():
			hi = maxf(hi, float(vs[k]))
	return maxf(0.4, ceilf(hi / 0.2 - 0.001) * 0.2)

func _pt(i: int, v: float, c: Vector2, r: float) -> Vector2:
	var n: int = maxi(axes.size(), 1)
	var a := -PI / 2.0 + float(i) * TAU / float(n)
	return c + Vector2(cos(a), sin(a)) * r * clampf(v / scale_max, 0.0, 1.0)

func _draw() -> void:
	var n := axes.size()
	if n < 3:
		return
	var pad := label_pad if show_labels else 6.0
	var c := size * 0.5
	var r: float = maxf(minf(c.x, c.y) - pad, 12.0)
	for ring in 4:
		var rv: float = scale_max * float(ring + 1) / 4.0
		var pts := PackedVector2Array()
		for i in n:
			pts.append(_pt(i, rv, c, r))
		pts.append(pts[0])
		draw_polyline(pts, GRID_COLOR, 1.0)
	for i in n:
		draw_line(c, _pt(i, scale_max, c, r), GRID_COLOR, 1.0)
	for L in layers:
		var vals: Dictionary = L.get("values", {})
		var col: Color = L.get("color", Color.WHITE)
		var poly := PackedVector2Array()
		for i in n:
			poly.append(_pt(i, float(vals.get(axes[i], 0.0)), c, r))
		if bool(L.get("fill", false)):
			var fc := col
			fc.a = 0.22
			for i in n:      # a slice at a time: a shape with many zeros in it can't be filled in one go
				var slice := PackedVector2Array([c, poly[i], poly[(i + 1) % n]])
				if absf((slice[1] - c).cross(slice[2] - c)) > 1.0:
					draw_colored_polygon(slice, fc)
		var w: float = float(L.get("width", 2.0))
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			if bool(L.get("dashed", false)):
				draw_dashed_line(a, b, col, w, 5.0)
			else:
				draw_line(a, b, col, w, true)
		if bool(L.get("fill", false)):
			for p in poly:
				draw_circle(p, 3.0, col)
	if not show_labels:
		return
	var font := get_theme_default_font()
	if font == null:
		return
	for i in n:
		var text := note_name(String(axes[i])) if show_names else ""
		var sc := ""
		if not score_values.is_empty():
			sc = ("%s%.1f" % [" " if show_names else "", score(float(score_values.get(axes[i], 0.0)))])
		var a := -PI / 2.0 + float(i) * TAU / float(n)
		var anchor := c + Vector2(cos(a), sin(a)) * (r + 8.0)
		var ts := font.get_string_size(text + sc, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size)
		var pos := Vector2(anchor.x - ts.x * 0.5, anchor.y + ts.y * 0.3)
		if cos(a) > 0.3:
			pos.x = anchor.x
		elif cos(a) < -0.3:
			pos.x = anchor.x - ts.x
		if sin(a) < -0.7:
			pos.y -= 4.0
		elif sin(a) > 0.7:
			pos.y += 8.0
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, LABEL_COLOR)
		if sc != "":
			var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x
			draw_string(font, pos + Vector2(tw, 0), sc, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, score_color)
