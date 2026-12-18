# beer_fill_cylinder.gd
# The beer inside a tank, drawn as a CYLINDER instead of a flat box (user 12-13:
# "have the beer look like it's in a cylinder, not just a square thing").
#   • curved bottom (front half of an ellipse),
#   • an oval liquid surface on top at the fill level,
#   • round-wall shading: darker at the sides, a soft highlight band.
# Used by fermentor_interaction + bright_tank_interaction (_update_fill_bar).
extends Node2D
class_name BeerFillCylinder

var rect := Rect2()          # tank body box, local to the tank
var fill: float = 0.0        # 0..1
var beer := Color(0.76, 0.58, 0.22)
var alpha: float = 0.88

## Find-or-create the cylinder on `tank` (and retire the old flat ColorRect bar).
static func on(tank: Node) -> BeerFillCylinder:
	var old = tank.get_node_or_null("FillBar")
	if old is ColorRect:
		old.queue_free()
	var cyl = tank.get_node_or_null("FillCylinder") as BeerFillCylinder
	if cyl == null:
		cyl = BeerFillCylinder.new()
		cyl.name = "FillCylinder"
		tank.add_child(cyl)
	return cyl

func set_fill(r: Rect2, f: float, c: Color) -> void:
	rect = r
	fill = clampf(f, 0.0, 1.0)
	beer = Color(c.r, c.g, c.b, 1.0)
	visible = fill > 0.0
	queue_redraw()

## Brightness across the round wall: u = -1 (left edge) .. 1 (right edge).
static func _shade(u: float) -> float:
	var depth: float = sqrt(maxf(0.0, 1.0 - u * u))
	var s: float = lerpf(0.52, 1.0, depth)
	s += 0.28 * exp(-pow((u + 0.38) / 0.16, 2.0))   # highlight band, light from the left
	return s

func _tint(s: float, a: float) -> Color:
	return Color(clampf(beer.r * s, 0.0, 1.0), clampf(beer.g * s, 0.0, 1.0), clampf(beer.b * s, 0.0, 1.0), a)

func _ellipse(center: Vector2, rx: float, ry: float, from_a: float, to_a: float, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in steps + 1:
		var a: float = lerpf(from_a, to_a, float(i) / float(steps))
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw() -> void:
	if fill <= 0.0 or rect.size.x <= 2.0 or rect.size.y <= 2.0:
		return
	var w: float = rect.size.x - 2.0
	var x_left: float = rect.position.x + 1.0
	var rx: float = w * 0.5
	var ry: float = minf(w * 0.16, rect.size.y * 0.25)   # oval tilt of the view
	var cx: float = x_left + rx
	var bottom: float = rect.end.y - ry                  # centre line of the bottom oval
	var top_limit: float = rect.position.y + ry
	var surf: float = lerpf(bottom, top_limit, fill)    # centre line of the liquid surface

	# Body: thin vertical slices, each from the surface oval's front edge down to the
	# bottom oval's front edge, shaded like a round wall.
	var n: int = int(clampf(w, 10.0, 48.0))
	for i in n:
		var t0: float = float(i) / float(n)
		var t1: float = float(i + 1) / float(n)
		var u: float = (t0 + t1) - 1.0
		var depth: float = sqrt(maxf(0.0, 1.0 - u * u))
		var y_top: float = surf + ry * depth
		var y_bot: float = bottom + ry * depth
		if y_bot <= y_top:
			continue
		draw_rect(Rect2(x_left + w * t0, y_top, w * (t1 - t0) + 0.35, y_bot - y_top), _tint(_shade(u), alpha))

	# Bottom rim — a darker line along the curved base.
	draw_polyline(_ellipse(Vector2(cx, bottom), rx, ry, 0.0, PI, 18), _tint(0.42, alpha), 1.0)

	# Liquid surface (seen a little from above): a lighter oval with a darker back rim.
	var surface := _ellipse(Vector2(cx, surf), rx, ry, 0.0, TAU, 28)
	draw_colored_polygon(surface, _tint(1.22, alpha))
	draw_polyline(_ellipse(Vector2(cx, surf), rx, ry, PI, TAU, 14), _tint(0.6, alpha), 1.0)
	# a little glint on the surface
	draw_circle(Vector2(cx - rx * 0.35, surf - ry * 0.15), maxf(1.0, ry * 0.28), Color(1, 1, 1, 0.35))
