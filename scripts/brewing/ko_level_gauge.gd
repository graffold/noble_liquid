# ko_level_gauge.gd — "x-ray" window into a tank during an in-world knockout.
#
# Over the tank's body (its Visual rect) it draws a see-through glass panel with
# the wort level INSIDE the tank — like the fill shown while filtering / in the
# bright tanks. The kettle / whirlpool drains, the fermentor being filled rises
# (moving surface + bubbles while it fills), with gallons and % in the window.
# Added as a child of the tank by KoPathwayOverlay.set_levels(); freed when the
# knockout ends.
extends Node2D
class_name KoLevelGauge

var gallons: float = 0.0
var capacity_gal: float = 155.0
var fluid: Color = Color(0.77, 0.48, 0.17)
## "drain" (kettle) or "fill" (fermentor)
var role: String = "fill"
var active: bool = false
## Tank body in the tank's local space (set by the overlay from its Visual rect)
var body: Rect2 = Rect2(-28, -60, 56, 100)
var _t: float = 0.0
var _shown: float = -1.0


func _ready() -> void:
	z_index = 40
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_t += delta
	var target: float = clampf(gallons / maxf(capacity_gal, 1.0), 0.0, 1.0)
	_shown = target if _shown < 0.0 else lerpf(_shown, target, minf(1.0, delta * 6.0))
	queue_redraw()


func _draw() -> void:
	var frac: float = maxf(_shown, 0.0)
	var r: Rect2 = body.grow(-3.0)
	# Glass: lighten the tank body so you can "see inside"
	draw_rect(r, Color(0.80, 0.88, 0.96, 0.45))
	# Liquid column from the bottom up, with a wavy surface
	var lh: float = r.size.y * frac
	if lh > 0.5 and lh < 4.0:
		draw_rect(Rect2(r.position.x, r.end.y - lh, r.size.x, lh), Color(fluid.r, fluid.g, fluid.b, 0.88))
	elif lh >= 4.0:
		var top_y: float = r.end.y - lh
		var poly := PackedVector2Array()
		var steps: int = 10
		var amp: float = minf(1.6, (lh - 1.0) * 0.4)
		for i in range(steps + 1):
			var x: float = r.position.x + r.size.x * float(i) / steps
			var wave: float = (sin(_t * 5.0 + float(i) * 0.9) * amp) if active else 0.0
			poly.append(Vector2(x, top_y + wave))
		poly.append(Vector2(r.end.x, r.end.y))
		poly.append(Vector2(r.position.x, r.end.y))
		if Geometry2D.triangulate_polygon(poly).is_empty():
			draw_rect(Rect2(r.position.x, top_y, r.size.x, lh), Color(fluid.r, fluid.g, fluid.b, 0.88))
		else:
			draw_colored_polygon(poly, Color(fluid.r, fluid.g, fluid.b, 0.88))
		# surface sheen / foam line
		var surf := PackedVector2Array()
		for i in range(steps + 1):
			surf.append(poly[i])
		draw_polyline(surf, Color(1.0, 0.97, 0.88, 0.8), 2.0 if role == "fill" and active else 1.2)
		# bubbles rising while it fills (wort coming in near the bottom)
		if active and role == "fill":
			for k in range(6):
				var ph: float = fmod(_t * 0.6 + float(k) * 0.17, 1.0)
				var bx: float = r.position.x + r.size.x * (0.15 + 0.7 * fmod(float(k) * 0.37, 1.0))
				var by: float = r.end.y - ph * lh
				draw_circle(Vector2(bx, by), 1.6, Color(1, 1, 1, 0.55 * (1.0 - ph)))
	# Glass outline + level ticks
	draw_rect(r, Color(0.92, 0.95, 1.0, 0.85), false, 1.5)
	for q in [0.25, 0.5, 0.75]:
		var y: float = r.end.y - r.size.y * q
		draw_line(Vector2(r.end.x - 6, y), Vector2(r.end.x, y), Color(1, 1, 1, 0.7), 1.0)
	# No numbers in the tanks — just the fill level (user call). Gallons live in
	# the HUD; ▲ filling / ▼ draining sits just above the window.
	if active:
		var c := Vector2(r.end.x - 4.0, r.position.y - 6.0)
		var col := Color(0.55, 0.85, 0.45) if role == "fill" else Color(0.95, 0.75, 0.35)
		var d: float = -1.0 if role == "fill" else 1.0
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, 5 * d), c + Vector2(-5, -4 * d), c + Vector2(5, -4 * d)]), col)
