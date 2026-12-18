# wear_layer.gd — draws the walk-worn ground in the forest (TrailState wear grid):
#   bent grass   — light blades folded the way you walked
#   trampled     — a flattened, paler patch
#   dirt track   — bare earth (dark + wet-looking after rain = mud)
#   gravel       — light grey gravel with speckles
#   boardwalk    — wooden planks laid across the way you walked
#   snow prints  — footprints while it's snowing
# Sits just above the forest floor, under the trails, trees and everything else.
class_name WearLayer
extends Node2D

var _dirty := true

func _ts():
	return get_node_or_null("/root/TrailState")

func _ready() -> void:
	var ts = _ts()
	if ts:
		ts.wear_changed.connect(func(): _dirty = true)

func _process(_d: float) -> void:
	if _dirty:
		_dirty = false
		queue_redraw()

func _rand(k: String, salt: int) -> float:
	return float(abs(hash([k, salt])) % 1000) / 1000.0

## Gravel / boardwalk the player laid, from the Blender-baked strips (12-02): a short
## piece of strip per cell, turned along the way you walked it; the texture runs on
## from cell to cell (offset by how far along that direction the cell sits) so a
## straight run reads as one path.
func _draw_baked_surfaces(ts) -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	for k in ts.surface:
		var kind: String = str(ts.surface[k])
		var t: Texture2D = TrailArt.tex(kind)
		if t == null:
			continue
		var m: Dictionary = TrailArt.meta(kind)
		var p: Vector2 = Trails.cell_center(Trails.key_cell(str(k)))
		var ang := deg_to_rad(float(ts.wear_dir.get(k, 0)))
		var along := Vector2.from_angle(ang)
		var full: float = float(m.width)
		var span: float = Trails.WEAR_CELL * 1.5
		var u0: float = fposmod(p.dot(along) - span * 0.5, float(m.length)) * 2.0
		draw_set_transform(p, ang, Vector2.ONE)
		draw_texture_rect_region(t, Rect2(-span * 0.5, -full * 0.5, span, full), Rect2(u0, 0, span * 2.0, full * 2.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw() -> void:
	var ts = _ts()
	if ts == null:
		return
	var half := Trails.WEAR_CELL * 0.5
	var muddy: bool = ts.is_muddy()
	# join neighbouring worn cells into one smooth band (no "string of beads")
	var dirt_col := Color(0.3, 0.22, 0.13) if muddy else Color(0.45, 0.35, 0.22)
	var links := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]
	for k in ts.wear:
		var c0: Vector2i = Trails.key_cell(str(k))
		var s0: int = ts.stage_at_cell(c0)
		if s0 < 2 or s0 == 4:
			continue
		for l in links:
			var s1: int = ts.stage_at_cell(c0 + l)
			if s1 >= 2 and s1 != 4:
				var lvl := mini(s0, s1)
				draw_line(Trails.cell_center(c0), Trails.cell_center(c0 + l), dirt_col if lvl == 3 else Color(0.3, 0.42, 0.18, 0.8),
						half * (2.1 if lvl == 3 else 1.9))
	var baked: bool = TrailArt.tex("gravel") != null and TrailArt.tex("boardwalk") != null
	for k in ts.surface:
		var c1: Vector2i = Trails.key_cell(str(k))
		if str(ts.surface[k]) != "gravel" or baked:
			continue
		for l in links:
			var nk: String = Trails.cell_key(c1 + l)
			if str(ts.surface.get(nk, "")) == "gravel":
				draw_line(Trails.cell_center(c1), Trails.cell_center(c1 + l), Color(0.68, 0.65, 0.58), half * 2.1)
	# worn ground (bent / trampled / dirt) — bigger, softer blobs so tracks join up
	for k in ts.wear:
		var c: Vector2i = Trails.key_cell(str(k))
		var p: Vector2 = Trails.cell_center(c)
		var st: int = ts.stage_at_cell(c)
		if st == 4 or st == 0:
			continue
		var ang := deg_to_rad(float(ts.wear_dir.get(k, 0)))
		var fwd := Vector2.from_angle(ang)
		if st == 1:
			for b in 5:
				var o := Vector2((_rand(k, b) - 0.5) * Trails.WEAR_CELL * 0.8, (_rand(k, b + 9) - 0.5) * Trails.WEAR_CELL * 0.8)
				draw_line(p + o, p + o + fwd * 9.0 + Vector2(0, -2), Color(0.36, 0.52, 0.22), 2.0)   # folded blades
		elif st == 2:
			draw_circle(p, half * 1.05, Color(0.3, 0.42, 0.18, 0.8))
			for b in 4:
				var o2 := Vector2((_rand(k, b) - 0.5) * Trails.WEAR_CELL * 0.7, (_rand(k, b + 9) - 0.5) * Trails.WEAR_CELL * 0.7)
				draw_line(p + o2, p + o2 + fwd * 11.0, Color(0.42, 0.55, 0.26), 2.0)
		else:
			draw_circle(p, half * 1.05, dirt_col)
			for b2 in 3:   # pebbles + scuffs, not a pattern
				var o4 := Vector2((_rand(k, b2 + 30) - 0.5) * Trails.WEAR_CELL * 0.8, (_rand(k, b2 + 40) - 0.5) * Trails.WEAR_CELL * 0.8)
				draw_circle(p + o4, 2.0 + _rand(k, b2 + 50) * 2.0, Color(0.25, 0.19, 0.12, 0.6) if muddy else Color(0.53, 0.42, 0.28))
			if muddy:
				draw_circle(p + Vector2(5, 4), 4.0, Color(0.5, 0.55, 0.6, 0.5))   # puddle shine
	# laid surfaces
	if baked:
		_draw_baked_surfaces(ts)
	for k in ts.surface:
		var c2: Vector2i = Trails.key_cell(str(k))
		var p2: Vector2 = Trails.cell_center(c2)
		if baked:
			pass
		elif str(ts.surface[k]) == "boardwalk":
			var ang2 := deg_to_rad(float(ts.wear_dir.get(k, 0)))
			var across := Vector2.from_angle(ang2).orthogonal()
			var along := Vector2.from_angle(ang2)
			for pl in 4:
				var o3 := along * (-15.0 + pl * 10.0)
				draw_line(p2 + o3 - across * 18.0, p2 + o3 + across * 18.0, Color(0.55, 0.38, 0.22), 8.0)
				draw_line(p2 + o3 - across * 18.0, p2 + o3 + across * 18.0, Color(0.42, 0.28, 0.15), 1.0)
		else:
			draw_circle(p2, half * 1.1, Color(0.68, 0.65, 0.58))
			for s in 6:
				draw_circle(p2 + Vector2((_rand(k, s) - 0.5) * 34.0, (_rand(k, s + 20) - 0.5) * 34.0), 1.8, Color(0.52, 0.5, 0.46))
		if ts.surface_weedy(str(k)):   # nobody's used it in a while — weeds poke through
			for wd in 5:
				var wp := p2 + Vector2((_rand(k, wd + 60) - 0.5) * 34.0, (_rand(k, wd + 70) - 0.5) * 34.0)
				draw_line(wp, wp + Vector2(-3, -7), Color(0.3, 0.5, 0.2), 2.0)
				draw_line(wp, wp + Vector2(3, -6), Color(0.35, 0.55, 0.22), 2.0)
	# footprints in the snow
	for sp in ts.snow_prints:
		var fp := Vector2(float(sp[0]), float(sp[1]))
		var a := deg_to_rad(float(sp[2]))
		var side := Vector2.from_angle(a).orthogonal() * 5.0
		for s2 in [-1.0, 1.0]:
			var q: Vector2 = fp + side * s2 + Vector2.from_angle(a) * (4.0 * s2)
			var pts := PackedVector2Array()
			for i in 8:
				var t := TAU * i / 8.0
				pts.append(q + Vector2(cos(t) * 5.0, sin(t) * 3.0).rotated(a))
			draw_colored_polygon(pts, Color(0.92, 0.94, 0.98, 0.85))
