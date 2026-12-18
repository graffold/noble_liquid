# flavor_radar_chart.gd
# ─────────────────────────────────────────────────────────────────────────────
# A reusable, self-drawing spider chart for a beer's flavor. Feed it a
# FlavorRadar.RadarData via set_data() and it renders the nine flavor spokes as
# a filled polygon plus the two mouthfeel meters (bitter↔sweet, dry↔full body).
#
# Screen-agnostic: the recipe page, a tank read, a keg label popup, and the tap
# can all drop one of these in and hand it a RadarData. It owns no game logic —
# it only draws whatever RadarData it was last given.
#
#   var chart := FlavorRadarChart.new()
#   chart.custom_minimum_size = Vector2(360, 340)
#   parent.add_child(chart)
#   chart.set_data(FlavorRadar.from_recipe(recipe))
class_name FlavorRadarChart
extends Control

## Colours (kept flat; readable on the game's dark UI).
const FILL_COLOR   := Color(0.85, 0.35, 0.19, 0.18)
const STROKE_COLOR := Color(0.85, 0.35, 0.19, 0.95)
const DOT_COLOR    := Color(0.85, 0.35, 0.19, 1.0)
const GRID_COLOR   := Color(0.6, 0.6, 0.6, 0.28)
const LABEL_COLOR  := Color(0.72, 0.72, 0.70, 1.0)
const TRACK_COLOR  := Color(0.5, 0.5, 0.5, 0.35)
const END_COLOR    := Color(0.6, 0.6, 0.58, 1.0)

const LABEL_PAD := 42.0    # room outside ring 10 for spoke labels
const METERS_H  := 74.0    # vertical space reserved below the radar for meters

var _data: FlavorRadar.RadarData = null

func _ready() -> void:
	resized.connect(queue_redraw)

## Swap in a new chart. Pass null to clear.
func set_data(data: FlavorRadar.RadarData) -> void:
	_data = data
	queue_redraw()

func _draw() -> void:
	var font := get_theme_default_font()
	var fs := 12

	var radar_h: float = maxf(size.y - METERS_H, 80.0)
	var cx: float = size.x * 0.5
	var cy: float = radar_h * 0.5
	var R: float = maxf(minf(cx, cy) - LABEL_PAD, 20.0)

	# Concentric grid rings (2/4/6/8/10) + spokes.
	for ring in [2, 4, 6, 8, 10]:
		var pts := PackedVector2Array()
		for i in range(FlavorRadar.SPOKE_ORDER.size()):
			pts.append(_spoke_point(i, float(ring), cx, cy, R))
		pts.append(pts[0])
		draw_polyline(pts, GRID_COLOR, 1.0)
	for i in range(FlavorRadar.SPOKE_ORDER.size()):
		draw_line(Vector2(cx, cy), _spoke_point(i, 10.0, cx, cy, R), GRID_COLOR, 1.0)

	# The beer's polygon.
	if _data != null:
		var poly := PackedVector2Array()
		for i in range(FlavorRadar.SPOKE_ORDER.size()):
			var key: String = FlavorRadar.SPOKE_ORDER[i]
			poly.append(_spoke_point(i, _data.spoke(key), cx, cy, R))
		if poly.size() >= 3:
			draw_colored_polygon(poly, FILL_COLOR)
			var outline := poly.duplicate()
			outline.append(poly[0])
			draw_polyline(outline, STROKE_COLOR, 2.0)
			for p in poly:
				draw_circle(p, 3.0, DOT_COLOR)

	# Spoke labels.
	if font != null:
		for i in range(FlavorRadar.SPOKE_ORDER.size()):
			var key: String = FlavorRadar.SPOKE_ORDER[i]
			var text: String = FlavorRadar.SPOKE_LABEL.get(key, key)
			var anchor := _spoke_point(i, 11.6, cx, cy, R)
			var cosv: float = cos(-PI / 2.0 + i * TAU / 9.0)
			var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var pos := Vector2(anchor.x, anchor.y + ts.y * 0.32)
			if cosv > 0.3:
				pos.x = anchor.x
			elif cosv < -0.3:
				pos.x = anchor.x - ts.x
			else:
				pos.x = anchor.x - ts.x * 0.5
			draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, LABEL_COLOR)

	# Mouthfeel meters.
	if font != null:
		var bs: float = _data.bitter_sweet if _data != null else 50.0
		var df: float = _data.dry_full if _data != null else 30.0
		_draw_meter(font, fs, "Bitter", "Sweet", bs, radar_h + 14.0)
		_draw_meter(font, fs, "Dry", "Full", df, radar_h + 44.0)

func _spoke_point(i: int, value: float, cx: float, cy: float, R: float) -> Vector2:
	var a: float = -PI / 2.0 + i * TAU / 9.0
	var r: float = R * clampf(value, 0.0, 10.0) / 10.0
	return Vector2(cx + cos(a) * r, cy + sin(a) * r)

func _draw_meter(font: Font, fs: int, left_lbl: String, right_lbl: String, value: float, y: float) -> void:
	var left_x: float = 52.0
	var right_x: float = size.x - 52.0
	var track_w: float = maxf(right_x - left_x, 20.0)
	draw_string(font, Vector2(6, y + 4.0), left_lbl, HORIZONTAL_ALIGNMENT_LEFT, 44, fs, END_COLOR)
	var rsz := font.get_string_size(right_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(font, Vector2(size.x - rsz.x - 4.0, y + 4.0), right_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, END_COLOR)
	draw_line(Vector2(left_x, y), Vector2(right_x, y), TRACK_COLOR, 4.0)
	var mx: float = left_x + track_w * clampf(value, 0.0, 100.0) / 100.0
	draw_circle(Vector2(mx, y), 7.0, DOT_COLOR)
