# trail_art.gd — top-down art for a trail / path (drawn in code). Each borough's
# trail has its own surface so you can tell where a trail leads (user 11-23):
#   paved       Crystal Oasis lakeshore promenade — smooth asphalt, white edge
#               lines, a dashed centre line, lamp posts
#   dirt        Maple Meadows farm trail — double-track dirt, two wheel ruts,
#               a grass strip down the middle
#   singletrack National Trail — narrow rough dirt, rocks and roots
#   mtb         Heights bike trail — red-brown dirt, banked edges, jump mounds
#   rail        Clonewood old rail trail — packed gravel, old wooden ties, a few
#               rusty rail stubs
#   rocky       Vista Point ridge trail — grey-tan grit with stepping stones
#   gravel      a path YOU built — light gravel with wooden edging
# `overgrown` draws it faint with grass growing over (not open yet).
class_name TrailArt
extends Node2D

const WIDTH := {"paved": 58.0, "dirt": 50.0, "singletrack": 34.0, "mtb": 36.0, "rail": 46.0, "rocky": 40.0, "gravel": 28.0}

var points: Array = []
var style: String = "dirt"
var overgrown: bool = false
var seed_i: int = 0

func _rand(k: int) -> float:
	return float(abs(hash([seed_i, k])) % 1000) / 1000.0

func _pts() -> PackedVector2Array:
	var p := PackedVector2Array()
	for v in points:
		p.append(v)
	return p

## The polyline pushed `d` px sideways (averaged normals at the corners).
func _offset(d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := points.size()
	for i in n:
		var nrm := Vector2.ZERO
		if i > 0:
			nrm += ((points[i] as Vector2) - (points[i - 1] as Vector2)).normalized().orthogonal()
		if i < n - 1:
			nrm += ((points[i + 1] as Vector2) - (points[i] as Vector2)).normalized().orthogonal()
		out.append((points[i] as Vector2) + nrm.normalized() * d)
	return out

## Walk along the polyline every `step` px: callback(pos, dir, k).
func _along(step: float, cb: Callable, start: float = 0.0) -> void:
	var k := 0
	var carry := start
	for i in points.size() - 1:
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var seg := a.distance_to(b)
		var dir := (b - a) / maxf(seg, 0.001)
		var t := carry
		while t < seg:
			cb.call(a + dir * t, dir, k)
			k += 1
			t += step
		carry = t - seg

# ── Blender-baked surfaces (art work/forest paths 3d/build_forest_paths.py, 12-02) ──
# One seamless top-down tile per style, laid along the trail as a textured Line2D
# (tiled along its length); the code-drawn look below stays as the fallback.
const ART_DIR := "res://assets/forest/paths/"
static var _meta: Dictionary = {}
static var _tex: Dictionary = {}
static var _tried := false

static func art_load() -> void:
	if _tried:
		return
	_tried = true
	var f := FileAccess.open(ART_DIR + "forest_paths_meta.json", FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		return
	for k in d:
		if typeof(d[k]) != TYPE_DICTIONARY:
			continue
		var file: String = ("path_%s.png" % k) if not str(k).begins_with("bank") and str(k) != "lamp" else ("%s.png" % k)
		if ResourceLoader.exists(ART_DIR + file):
			var t = load(ART_DIR + file)
			if t is Texture2D:
				_tex[str(k)] = t
				_meta[str(k)] = d[k]

static func tex(key: String) -> Texture2D:
	art_load()
	return _tex.get(key)

static func meta(key: String) -> Dictionary:
	art_load()
	return _meta.get(key, {})

## A Line2D carrying a baked strip along `pts` (behind its parent's own drawing).
static func strip_line(key: String, pts: PackedVector2Array, width: float = -1.0) -> Line2D:
	var t := tex(key)
	if t == null:
		return null
	var ln := Line2D.new()
	ln.points = pts
	ln.texture = t
	ln.texture_mode = Line2D.LINE_TEXTURE_TILE
	ln.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	ln.width = width if width > 0.0 else float(meta(key).width)
	ln.joint_mode = Line2D.LINE_JOINT_ROUND
	ln.begin_cap_mode = Line2D.LINE_CAP_ROUND
	ln.end_cap_mode = Line2D.LINE_CAP_ROUND
	ln.show_behind_parent = true
	return ln

var _baked: Line2D = null

func _ready() -> void:
	if points.size() < 2:
		return
	_baked = strip_line(style, _pts())
	if _baked:
		_baked.name = "Surface"
		add_child(_baked)

func _draw() -> void:
	if points.size() < 2:
		return
	var w: float = WIDTH.get(style, 40.0)
	var pts := _pts()
	modulate.a = 0.4 if overgrown and _baked == null else 1.0
	if _baked:
		_baked.modulate.a = 0.45 if overgrown else 1.0
	if _baked:
		_draw_baked_extras(w)
		return
	match style:
		"paved": _draw_paved(pts, w)
		"dirt": _draw_dirt(pts, w)
		"singletrack": _draw_singletrack(pts, w)
		"mtb": _draw_mtb(pts, w)
		"rail": _draw_rail(pts, w)
		"rocky": _draw_rocky(pts, w)
		_: _draw_gravel(pts, w)
	if overgrown:
		_along(46.0, func(p: Vector2, d: Vector2, k: int):
			var o := d.orthogonal() * (_rand(k) - 0.5) * w
			draw_circle(p + o, 9.0 + _rand(k + 500) * 7.0, Color(0.16, 0.3, 0.12)))

## What sits ON the baked surface: lamps on the promenade, jump mounds on the bike
## trail, rusty rail stubs, and grass growing over a trail that isn't open yet.
func _draw_baked_extras(w: float) -> void:
	match style:
		"paved":
			var lamp := func(p: Vector2, d: Vector2, k: int):
				var side := d.orthogonal() * (w * 0.5 + 12.0) * (1.0 if k % 2 == 0 else -1.0)
				draw_circle(p + side, 16.0, Color(1.0, 0.88, 0.5, 0.18))      # its glow on the ground
				if tex("lamp"):
					var m: Dictionary = meta("lamp")
					var an: Array = m.anchor
					draw_texture_rect(tex("lamp"), Rect2(p + side - Vector2(float(an[0]), float(an[1])) * 0.5,
							Vector2(float(m.w), float(m.h)) * 0.5), false)
			_along(420.0, lamp, 120.0)
		"mtb":
			var jump := func(p: Vector2, d: Vector2, _k: int):
				var ang := d.angle()
				var pts2 := PackedVector2Array()
				for i in 12:
					var a := TAU * i / 12.0
					pts2.append(p + Vector2(cos(a) * w * 0.55, sin(a) * w * 0.3).rotated(ang))
				draw_colored_polygon(pts2, Color(0.5, 0.27, 0.16, 0.9))
				for i in 12:
					pts2[i] = p + (pts2[i] - p) * 0.7 + Vector2(-2, -2)
				draw_colored_polygon(pts2, Color(0.66, 0.38, 0.24))
				draw_line(p - d * w * 0.25, p + d * w * 0.25, Color(0.78, 0.5, 0.34), 2.0)
			_along(520.0, jump, 200.0)
		"rail":
			var stub := func(p: Vector2, d: Vector2, _k: int):
				for s in [-1.0, 1.0]:
					var o: Vector2 = d.orthogonal() * w * 0.22 * s
					draw_line(p + o + Vector2(1, 2), p + o + d * 90.0 + Vector2(1, 2), Color(0, 0, 0, 0.3), 4.0)
					draw_line(p + o, p + o + d * 90.0, Color(0.5, 0.27, 0.14), 4.0)
					draw_line(p + o - d.orthogonal(), p + o + d * 90.0 - d.orthogonal(), Color(0.68, 0.42, 0.24), 1.5)
			_along(700.0, stub, 300.0)
	if overgrown:
		ForestGround.art_load()
		_along(30.0, func(p: Vector2, d: Vector2, k: int):
			var o := d.orthogonal() * (_rand(k) - 0.5) * w * 1.1
			if not ForestGround._sprite(self, "grass_t_%d" % (k % 4), p + o, Color(0.42, 0.55, 0.22), 0.8 + _rand(k + 300) * 0.3):
				draw_circle(p + o, 9.0 + _rand(k + 500) * 7.0, Color(0.16, 0.3, 0.12)))

func _draw_paved(pts: PackedVector2Array, w: float) -> void:
	draw_polyline(pts, Color(0.7, 0.7, 0.66), w + 10, true)                 # curb / concrete edge
	draw_polyline(pts, Color(0.3, 0.31, 0.33), w, true)                     # asphalt
	draw_polyline(_offset(w * 0.42), Color(0.95, 0.95, 0.92), 2.0)          # edge lines
	draw_polyline(_offset(-w * 0.42), Color(0.95, 0.95, 0.92), 2.0)
	_along(36.0, func(p: Vector2, d: Vector2, k: int):
		if k % 2 == 0:
			draw_line(p, p + d * 16.0, Color(0.95, 0.85, 0.35), 2.0))         # dashed centre
	var lamp := func(p: Vector2, d: Vector2, k: int):
		var side := d.orthogonal() * (w * 0.5 + 12.0) * (1.0 if k % 2 == 0 else -1.0)
		draw_circle(p + side, 5.0, Color(0.25, 0.25, 0.28))                 # lamp post
		draw_circle(p + side, 10.0, Color(1.0, 0.9, 0.55, 0.25))   # its glow
	_along(420.0, lamp, 120.0)

func _draw_dirt(pts: PackedVector2Array, w: float) -> void:
	draw_polyline(pts, Color(0.4, 0.31, 0.19), w + 6, true)
	draw_polyline(pts, Color(0.5, 0.39, 0.24), w, true)
	draw_polyline(_offset(w * 0.24), Color(0.38, 0.28, 0.16), 7.0)          # wheel ruts
	draw_polyline(_offset(-w * 0.24), Color(0.38, 0.28, 0.16), 7.0)
	draw_polyline(pts, Color(0.3, 0.45, 0.18), 5.0)                         # grass strip
	_along(28.0, func(p: Vector2, d: Vector2, k: int):
		draw_circle(p + d.orthogonal() * (_rand(k) - 0.5) * 5.0, 3.5, Color(0.36, 0.52, 0.22)))

func _draw_singletrack(pts: PackedVector2Array, w: float) -> void:
	draw_polyline(pts, Color(0.42, 0.36, 0.26), w + 8, true)
	draw_polyline(pts, Color(0.56, 0.48, 0.34), w, true)
	_along(64.0, func(p: Vector2, d: Vector2, k: int):
		var o := d.orthogonal() * (_rand(k) - 0.5) * w * 0.8
		if _rand(k + 100) < 0.55:
			draw_circle(p + o, 3.0 + _rand(k + 200) * 3.5, Color(0.55, 0.55, 0.52))   # rocks
		else:
			var r := d.orthogonal() * w * 0.45
			draw_line(p - r, p + r + d * 6.0, Color(0.32, 0.22, 0.12), 3.0))        # roots across

func _draw_mtb(pts: PackedVector2Array, w: float) -> void:
	draw_polyline(pts, Color(0.36, 0.2, 0.12), w + 12, true)               # banked berms
	draw_polyline(pts, Color(0.58, 0.32, 0.2), w, true)                    # red-brown dirt
	draw_polyline(pts, Color(0.5, 0.27, 0.16), 6.0)                        # the line
	var jump := func(p: Vector2, d: Vector2, _k: int):
		var ang := d.angle()
		var pts2 := PackedVector2Array()
		for i in 12:
			var a := TAU * i / 12.0
			pts2.append(p + Vector2(cos(a) * w * 0.55, sin(a) * w * 0.28).rotated(ang))
		draw_colored_polygon(pts2, Color(0.66, 0.38, 0.24))                 # jump mound
		draw_line(p - d * w * 0.3, p + d * w * 0.3, Color(0.75, 0.48, 0.32), 2.0)
	_along(520.0, jump, 200.0)

func _draw_rail(pts: PackedVector2Array, w: float) -> void:
	draw_polyline(pts, Color(0.5, 0.48, 0.44), w + 6, true)
	draw_polyline(pts, Color(0.62, 0.6, 0.55), w, true)                    # packed gravel
	_along(34.0, func(p: Vector2, d: Vector2, k: int):
		if _rand(k) < 0.82:                                                  # some ties are gone
			var r := d.orthogonal() * w * 0.4
			draw_line(p - r, p + r, Color(0.35, 0.25, 0.16), 6.0)
		draw_circle(p + d.orthogonal() * (_rand(k + 300) - 0.5) * w, 1.5, Color(0.42, 0.4, 0.38)))
	var stub := func(p: Vector2, d: Vector2, _k: int):
		for s in [-1.0, 1.0]:
			var o: Vector2 = d.orthogonal() * w * 0.22 * s
			draw_line(p + o, p + o + d * 90.0, Color(0.55, 0.3, 0.16), 4.0)   # rusty rail stubs
	_along(700.0, stub, 300.0)

func _draw_rocky(pts: PackedVector2Array, w: float) -> void:
	draw_polyline(pts, Color(0.45, 0.43, 0.38), w + 8, true)
	draw_polyline(pts, Color(0.62, 0.58, 0.48), w, true)
	_along(40.0, func(p: Vector2, d: Vector2, k: int):
		var o := d.orthogonal() * (_rand(k) - 0.5) * w * 0.4
		var pts2 := PackedVector2Array()
		for i in 8:
			var a := TAU * i / 8.0
			pts2.append(p + o + Vector2(cos(a) * 11.0, sin(a) * 7.0).rotated(d.angle() + _rand(k + 50)))
		draw_colored_polygon(pts2, Color(0.74, 0.72, 0.68)))                 # stepping stones

func _draw_gravel(pts: PackedVector2Array, w: float) -> void:
	draw_polyline(_offset(w * 0.5 + 2), Color(0.42, 0.29, 0.16), 4.0)        # wooden edging
	draw_polyline(_offset(-w * 0.5 - 2), Color(0.42, 0.29, 0.16), 4.0)
	draw_polyline(pts, Color(0.7, 0.67, 0.6), w, true)
	_along(10.0, func(p: Vector2, d: Vector2, k: int):
		draw_circle(p + d.orthogonal() * (_rand(k) - 0.5) * w * 0.85, 1.6, Color(0.55, 0.52, 0.47)))
