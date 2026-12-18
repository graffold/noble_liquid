# brewhouse_stairs.gd
# The central staircase + catwalk platform that sits in the gap BETWEEN the two
# brewhouse vessels (mash tun ↔ boil kettle) — the classic two-vessel brewhouse
# layout, where a flight of steps climbs to a platform spanning both tank tops.
#
# Drawn in the same 45° oblique steel style as VesselSilhouette. It is a
# StaticBody2D: the step/platform SURFACE draws under the player (so she reads as
# standing ON it), the handrails are Line2D children at z=1 (drawn OVER her), and
# collision walls fence the flight + platform so she walks UP the steps and the
# railings keep her on the platform. Interaction is still the BrewhouseInteraction
# Area2D nearby.
extends StaticBody2D
class_name BrewhouseStairs

## Steel palette (matches the vessel body_color darkened/lightened variants).
const C_TREAD   := Color(0.60, 0.63, 0.67)
const C_RISER   := Color(0.40, 0.43, 0.47)
const C_SIDE    := Color(0.49, 0.52, 0.56)
const C_PLAT    := Color(0.63, 0.66, 0.70)
const C_PLAT_ED := Color(0.36, 0.39, 0.43)
const C_RAIL    := Color(0.28, 0.30, 0.33)
const C_EDGE    := Color(0.30, 0.32, 0.35)

@export var steps: int = 6
@export var step_w: float = 60.0    # as wide as the gap between the tanks
@export var rise: float = 11.0
@export var run: float = 6.0        # foreshortened tread depth (drawn as up-offset)
@export var depth_skew: float = 4.0 # oblique x-shift per depth (3/4 view)
@export var base_y: float = 47.0    # floor level (local) — sits at the vessel feet
@export var plat_w: float = 64.0    # catwalk width (reaches toward both tanks)
@export var plat_run: float = 10.0
## Collision depth of the catwalk. Set to ~the player's body height (56px) so the
## back wall stops her HEAD while her FEET reach the top step — in this 2.5D view
## the feet are the ground point and the body reads as extending up behind.
@export var plat_depth: float = 56.0
@export var rail_h: float = 19.0

func _ready() -> void:
	z_index = 0   # surface draws UNDER the player (player node is later in the tree)
	var g := build(steps, step_w, rise, run, depth_skew, base_y, plat_w, plat_run, rail_h)
	# Handrails as Line2D children. Front/side rails at z=1 draw OVER the player;
	# the BACK rail is tagged "behind" → z=0 so it draws on the platform surface but
	# BEHIND the player (she's later in the tree), since it's on the far/north side.
	for r in g["rails"]:
		var ln := Line2D.new()
		ln.width = r["width"]
		ln.default_color = r["color"]
		ln.z_index = 0 if r.get("behind", false) else 1
		ln.add_point(r["a"])
		ln.add_point(r["b"])
		add_child(ln)
	_build_collision()
	queue_redraw()

func _draw() -> void:
	var g := build(steps, step_w, rise, run, depth_skew, base_y, plat_w, plat_run, rail_h)
	for f in g["fills"]:
		draw_colored_polygon(f["poly"], f["color"])
		draw_polyline((f["poly"] + PackedVector2Array([f["poly"][0]])), C_EDGE, 1.0)

## Collision walls that fence the flight + platform: the player enters ONLY at the
## bottom-front of the flight, climbs up, and the railings/back stop her leaving.
func _build_collision() -> void:
	var pf := base_y - float(steps) * rise   # platform front edge (top of the flight)
	var pb := pf - plat_depth                 # platform back edge
	var fx := step_w * 0.5                     # flight half-width
	var px := plat_w * 0.5                     # platform half-width
	var th := 6.0
	# Flight side walls (funnel the climb).
	_wall(-fx, (pf + base_y) * 0.5, th, base_y - pf)
	_wall(fx, (pf + base_y) * 0.5, th, base_y - pf)
	# Platform side walls.
	_wall(-px, (pb + pf) * 0.5, th, pf - pb)
	_wall(px, (pb + pf) * 0.5, th, pf - pb)
	# Back wall.
	_wall(0.0, pb, 2.0 * px + th, th)
	# Front railings, left + right of the stair opening.
	_wall((-px - fx) * 0.5, pf, px - fx, th)
	_wall((px + fx) * 0.5, pf, px - fx, th)

func _wall(cx: float, cy: float, w: float, h: float) -> void:
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(maxf(w, 2.0), maxf(h, 2.0))
	cs.shape = rs
	cs.position = Vector2(cx, cy)
	add_child(cs)

## Builds the staircase geometry. Returns { fills:[{poly,color}] back→front,
## rails:[{a,b,width,color}] }. Static so a preview harness can rasterize it.
static func build(steps_n: int, sw: float, rise_p: float, run_p: float, skew_p: float,
		base: float, pw: float, prun: float, rh: float) -> Dictionary:
	var fills: Array = []
	var plat_y := base - float(steps_n) * rise_p

	# ── Right-hand depth stringer (the solid side of the flight) ──
	fills.append({"poly": PackedVector2Array([
		Vector2(sw * 0.5, base), Vector2(sw * 0.5, plat_y),
		Vector2(sw * 0.5 + skew_p, plat_y - run_p), Vector2(sw * 0.5 + skew_p, base - run_p)
	]), "color": C_SIDE})

	# ── Steps: top/back first so lower/front steps overlap them ──
	for i in range(steps_n - 1, -1, -1):
		var top_y := base - float(i + 1) * rise_p
		var bot_y := base - float(i) * rise_p
		fills.append({"poly": PackedVector2Array([
			Vector2(-sw * 0.5, top_y), Vector2(sw * 0.5, top_y),
			Vector2(sw * 0.5 + skew_p, top_y - run_p), Vector2(-sw * 0.5 + skew_p, top_y - run_p)
		]), "color": C_TREAD})
		fills.append({"poly": PackedVector2Array([
			Vector2(-sw * 0.5, top_y), Vector2(sw * 0.5, top_y),
			Vector2(sw * 0.5, bot_y), Vector2(-sw * 0.5, bot_y)
		]), "color": C_RISER})

	# ── Top catwalk platform (spans toward both tanks) ──
	fills.append({"poly": PackedVector2Array([
		Vector2(-pw * 0.5, plat_y), Vector2(pw * 0.5, plat_y),
		Vector2(pw * 0.5, plat_y + 5.0), Vector2(-pw * 0.5, plat_y + 5.0)
	]), "color": C_PLAT_ED})
	fills.append({"poly": PackedVector2Array([
		Vector2(-pw * 0.5, plat_y), Vector2(pw * 0.5, plat_y),
		Vector2(pw * 0.5 + skew_p, plat_y - prun), Vector2(-pw * 0.5 + skew_p, plat_y - prun)
	]), "color": C_PLAT})

	# ── Handrails: diagonal rails up each side + platform guard rail + posts ──
	var rails: Array = []
	for side: float in [-1.0, 1.0]:
		var x0 := side * sw * 0.5
		var a := Vector2(x0, base - rh)
		var b := Vector2(x0 + skew_p, plat_y - run_p - rh)
		rails.append({"a": a, "b": b, "width": 2.0, "color": C_RAIL})
		for k in range(0, steps_n + 1, 2):
			var t := float(k) / float(steps_n)
			var px2 := lerpf(a.x, b.x, t)
			var py_top := lerpf(a.y, b.y, t)
			rails.append({"a": Vector2(px2, py_top), "b": Vector2(px2, py_top + rh), "width": 2.0, "color": C_RAIL})
	# Platform guard rail (front-left, front-right, and back).
	var pyf := plat_y
	for sx: float in [-1.0, 1.0]:
		var ox := sx * pw * 0.5
		rails.append({"a": Vector2(ox, pyf - rh), "b": Vector2(ox, pyf), "width": 2.0, "color": C_RAIL})
		rails.append({"a": Vector2(sx * sw * 0.5, pyf - rh), "b": Vector2(ox, pyf - rh), "width": 2.0, "color": C_RAIL})
	rails.append({"a": Vector2(-pw * 0.5 + skew_p, pyf - prun - rh),
		"b": Vector2(pw * 0.5 + skew_p, pyf - prun - rh), "width": 2.0, "color": C_RAIL, "behind": true})
	rails.append({"a": Vector2(-pw * 0.5 + skew_p, pyf - prun - rh),
		"b": Vector2(-pw * 0.5 + skew_p, pyf - prun), "width": 2.0, "color": C_RAIL, "behind": true})
	rails.append({"a": Vector2(pw * 0.5 + skew_p, pyf - prun - rh),
		"b": Vector2(pw * 0.5 + skew_p, pyf - prun), "width": 2.0, "color": C_RAIL, "behind": true})

	return {"fills": fills, "rails": rails}
