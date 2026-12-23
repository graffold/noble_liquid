# water_source_art.gd — top-down art for each brewing-water SOURCE (drawn in
# code), so every water reads differently at a glance (user 11-21):
#   round      Haze Hollow    — mossy creek: a little waterfall into a plunge
#                                pool, rapids over rocks, soft-blue water
#   gypsum     Pacific Bitter — white crystal spring: milky pale-blue pool with a
#                                white mineral crust and sharp gypsum crystals
#   soft       Alpine Crisp   — sandstone well: a ring of orange sandstone blocks,
#                                clear blue water, wooden crank + bucket
#   limestone  Deepstone Dark — cave pool: grey limestone ledge, deep dark teal
#                                water, stalagmites, drip rings
#   city       Town Water     — town tap: concrete pad, water meter, spigot
class_name WaterSourceArt
extends Node2D

var water: String = "round"
var piped: bool = false
## (12-02) a forest water coming up in the CAVE: drawn as a rock pool (no grass
## underground), the water tinted its own colour
var underground: bool = false
var _t: float = 0.0

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()   # bubbles / ripples move

func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)

func _ring(c: Vector2, rx: float, ry: float, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_polyline(pts, col, w)

func _draw() -> void:
	if underground:
		_draw_cave_pool(Color(Waters.TYPES.get(water, {}).get("color", Color(0.2, 0.4, 0.5))).darkened(0.55))
	else:
		_draw_by_type()
	if piped and underground:   # out in the forest, water_pipes.gd draws the real pipe
		draw_line(Vector2(40, 6), Vector2(96, 6), Color(0.62, 0.64, 0.68), 6.0)
		draw_line(Vector2(40, 4), Vector2(96, 4), Color(0.8, 0.82, 0.86), 2.0)

func _draw_by_type() -> void:
	match water:
		"gypsum": _draw_gypsum()
		"soft": _draw_well()
		"limestone": _draw_cave_pool()
		"city": _draw_town_tap()
		_: _draw_round()

# Haze Hollow — a mossy creek: a little waterfall off a rock ledge into a plunge
# pool, then rapids running out over rocks (user 11-21). Soft blue water.
func _draw_round() -> void:
	var water := Color(0.42, 0.62, 0.82)
	var deep := Color(0.3, 0.5, 0.74)
	var foam := Color(0.92, 0.96, 1.0)
	_ellipse(Vector2(4, 6), 56, 38, Color(0.18, 0.34, 0.14))             # mossy banks
	_ellipse(Vector2(34, 24), 32, 20, Color(0.18, 0.34, 0.14))            # bank along the creek
	# the creek running out of the pool, down to the right
	var creek := PackedVector2Array([Vector2(-6, -4), Vector2(14, -2), Vector2(34, 10), Vector2(56, 26),
			Vector2(50, 36), Vector2(28, 22), Vector2(8, 12), Vector2(-14, 10)])
	draw_colored_polygon(creek, water)
	draw_polyline(PackedVector2Array([Vector2(-6, -4), Vector2(14, -2), Vector2(34, 10), Vector2(56, 26)]), Color(0.2, 0.3, 0.2), 2.0)
	draw_polyline(PackedVector2Array([Vector2(-14, 10), Vector2(8, 12), Vector2(28, 22), Vector2(50, 36)]), Color(0.2, 0.3, 0.2), 2.0)
	# plunge pool under the falls
	_ellipse(Vector2(-12, 2), 22, 13, deep)
	_ellipse(Vector2(-16, 0), 12, 6, Color(0.55, 0.74, 0.92, 0.7))
	# rock ledge the water falls off
	for r in [[Vector2(-38, -26), 11.0], [Vector2(-22, -30), 10.0], [Vector2(-4, -28), 9.0], [Vector2(10, -24), 8.0], [Vector2(-44, -12), 8.0]]:
		_ellipse(r[0] as Vector2, float(r[1]), float(r[1]) * 0.75, Color(0.4, 0.4, 0.42))
		_ellipse((r[0] as Vector2) + Vector2(-2, -2), float(r[1]) * 0.55, float(r[1]) * 0.4, Color(0.55, 0.55, 0.56))
	# the waterfall sheet + falling streaks
	draw_rect(Rect2(-22, -26, 18, 22), Color(0.6, 0.78, 0.95))
	for k in 4:
		var ph := fmod(_t * 1.6 + k * 0.25, 1.0)
		draw_line(Vector2(-19 + k * 4.5, -26 + ph * 14), Vector2(-19 + k * 4.5, -20 + ph * 14), foam, 1.5)
	# splash + foam ring where it lands
	for k in 3:
		var ph2 := fmod(_t * 0.9 + k * 0.33, 1.0)
		_ring(Vector2(-13, 0), 5 + ph2 * 12, 3 + ph2 * 6, Color(1, 1, 1, 0.7 * (1.0 - ph2)), 1.5)
	# rapids: rocks in the creek with white water breaking round them
	for rk in [Vector2(18, 6), Vector2(34, 18), Vector2(46, 28)]:
		_ellipse(rk, 4.5, 3.5, Color(0.5, 0.5, 0.5))
	for k in 6:
		var ph3 := fmod(_t * 1.1 + k / 6.0, 1.0)
		var p := Vector2(-2, 4).lerp(Vector2(52, 31), ph3)
		var side := (k % 2) * 2 - 1
		draw_line(p + Vector2(-3, side * 3), p + Vector2(4, side * 3 + 2), Color(1, 1, 1, 0.9 - ph3 * 0.5), 2.0)
	for x in [-50, -46, 30]:                                              # reeds on the banks
		var y0: float = 14.0 if x < 0 else -10.0
		draw_line(Vector2(x, y0), Vector2(x + 3, y0 - 30), Color(0.35, 0.5, 0.2), 2.0)
		_ellipse(Vector2(x + 3, y0 - 32), 2.5, 6, Color(0.45, 0.3, 0.15))

# Pacific Bitter — bright, hard, crystalline.
func _draw_gypsum() -> void:
	_ellipse(Vector2(0, 4), 50, 32, Color(0.82, 0.8, 0.74))             # pale gravel flat
	_ellipse(Vector2(0, 2), 36, 22, Color(0.95, 0.94, 0.9))             # white mineral crust
	_ellipse(Vector2(0, 2), 29, 17, Color(0.62, 0.8, 0.88))             # milky pale-blue water
	_ellipse(Vector2(-7, -2), 16, 8, Color(0.82, 0.92, 0.96, 0.8))
	var crystals := [[Vector2(-40, -6), 0.3], [Vector2(36, -12), -0.4], [Vector2(28, 22), 0.6], [Vector2(-30, 22), -0.2], [Vector2(44, 8), 0.1]]
	for c in crystals:                                                   # sharp gypsum blades
		var p: Vector2 = c[0]
		var rot: float = c[1]
		var tip := p + Vector2.from_angle(-PI / 2 + rot) * 20
		draw_colored_polygon(PackedVector2Array([p + Vector2(-5, 3), tip, p + Vector2(5, 3)]), Color(0.97, 0.97, 1.0))
		draw_line(p, tip, Color(0.8, 0.85, 0.92), 1.5)
	var rip := fmod(_t * 0.5, 1.0)
	_ring(Vector2(0, 2), 8 + rip * 16, 5 + rip * 9, Color(1, 1, 1, 0.6 * (1.0 - rip)), 1.5)

# Alpine Crisp — a built sandstone well with a crank.
func _draw_well() -> void:
	_ellipse(Vector2(3, 8), 44, 18, Color(0, 0, 0, 0.25))               # shadow
	_ellipse(Vector2(0, 0), 36, 30, Color(0.72, 0.45, 0.26))            # sandstone ring
	for k in 12:                                                         # block joints
		var a := TAU * k / 12.0
		draw_line(Vector2(cos(a) * 24, sin(a) * 20), Vector2(cos(a) * 36, sin(a) * 30), Color(0.52, 0.3, 0.16), 2.0)
	_ring(Vector2.ZERO, 36, 30, Color(0.85, 0.6, 0.38), 2.0)
	_ellipse(Vector2.ZERO, 24, 20, Color(0.2, 0.42, 0.62))              # clear deep blue
	_ellipse(Vector2(-5, -5), 12, 8, Color(0.55, 0.78, 0.95, 0.75))      # sparkle
	draw_rect(Rect2(-42, -34, 6, 46), Color(0.42, 0.28, 0.15))           # crank posts
	draw_rect(Rect2(36, -34, 6, 46), Color(0.42, 0.28, 0.15))
	draw_line(Vector2(-39, -30), Vector2(39, -30), Color(0.5, 0.34, 0.18), 5.0)   # axle
	draw_line(Vector2(42, -30), Vector2(52, -22), Color(0.3, 0.3, 0.32), 3.0)     # handle
	draw_line(Vector2(6, -30), Vector2(6, -14), Color(0.75, 0.7, 0.55), 1.5)      # rope
	draw_rect(Rect2(0, -14, 12, 10), Color(0.5, 0.36, 0.2))                       # bucket

# Deepstone Dark — dark, deep, rocky cave water.
func _draw_cave_pool(water_col: Color = Color(0.06, 0.2, 0.24)) -> void:
	_ellipse(Vector2(0, 2), 52, 36, Color(0.32, 0.32, 0.33))            # cave floor
	_ellipse(Vector2(0, -14), 50, 20, Color(0.55, 0.55, 0.52))          # limestone ledge (overhang)
	for k in 6:
		_ellipse(Vector2(-40 + k * 16, -18 + (k % 2) * 4), 9, 6, Color(0.66, 0.66, 0.62))
	_ellipse(Vector2(0, 8), 38, 22, water_col)                         # deep dark water (teal for limestone)
	_ellipse(Vector2(4, 12), 22, 10, water_col.darkened(0.5))         # the deep part
	for p in [Vector2(-44, 18), Vector2(40, 22), Vector2(-28, 30), Vector2(30, -4)]:   # stalagmites
		draw_colored_polygon(PackedVector2Array([p + Vector2(-6, 4), p + Vector2(0, -16), p + Vector2(6, 4)]), Color(0.74, 0.72, 0.66))
	for k in 2:                                                          # drip rings
		var ph := fmod(_t * 0.45 + k * 0.5, 1.0)
		_ring(Vector2(-8 + k * 18, 8), 3 + ph * 12, 2 + ph * 6, Color(0.6, 0.8, 0.85, 0.7 * (1.0 - ph)), 1.5)

# Town Water — plain municipal tap.
func _draw_town_tap() -> void:
	draw_rect(Rect2(-34, -24, 68, 48), Color(0.62, 0.62, 0.6))           # concrete pad
	draw_rect(Rect2(-34, -24, 68, 48), Color(0.48, 0.48, 0.46), false, 2.0)
	draw_rect(Rect2(-22, -14, 22, 18), Color(0.2, 0.22, 0.25))           # meter box
	draw_circle(Vector2(-11, -5), 6.0, Color(0.85, 0.85, 0.8))           # meter dial
	draw_line(Vector2(-11, -5), Vector2(-8, -9), Color(0.8, 0.1, 0.1), 1.5)
	draw_rect(Rect2(8, -20, 6, 30), Color(0.55, 0.57, 0.6))              # riser pipe
	draw_rect(Rect2(14, -6, 14, 5), Color(0.55, 0.57, 0.6))              # spigot
	draw_circle(Vector2(11, -22), 6.0, Color(0.15, 0.4, 0.75))           # blue handle
