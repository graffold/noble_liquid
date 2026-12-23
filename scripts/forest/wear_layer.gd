# wear_layer.gd — draws the walk-worn ground in the forest (TrailState wear grid):
#   bent grass   — light blades folded the way you walked
#   trampled     — a flattened, paler patch
#   dirt track   — bare earth (dark + wet-looking after rain = mud)
#   gravel       — light grey gravel with speckles
#   boardwalk    — wooden planks laid across the way you walked
#   snow prints  — footprints while it's snowing
# Sits just above the forest floor, under the trails, trees and everything else.
# Drawn in square chunks: a step only redraws the ground around it, not every worn
# path in the forest (that made walking stutter in a well-trodden save).
class_name WearLayer
extends Node2D

const CHUNK := 16   # cells per chunk side
const LINKS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]

var _all_dirty := true
var _dirty: Dictionary = {}      # chunk (Vector2i) → true
var _chunks: Dictionary = {}     # chunk → the Node2D that draws it
var _wear_keys: Dictionary = {}  # chunk → {wear cell key: true}
var _surf_keys: Dictionary = {}  # chunk → {surface cell key: true}
var _muddy := false

func _ts():
	return get_node_or_null("/root/TrailState")

func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED   # the chunks inherit it (gravel / boardwalk strips)
	var ts = _ts()
	if ts:
		ts.wear_changed.connect(func(): _all_dirty = true)
		ts.wear_changed_at.connect(_on_step)

static func chunk_of(c: Vector2i) -> Vector2i:
	return Vector2i(floori(float(c.x) / CHUNK), floori(float(c.y) / CHUNK))

func _on_step(p: Vector2) -> void:
	if _all_dirty:
		return
	var c: Vector2i = Trails.cell_of(p)
	_file_cell(Trails.cell_key(c), c)
	_dirty[chunk_of(c)] = true
	for l in LINKS:   # neighbours that join up to this cell may sit in the next chunk
		_dirty[chunk_of(c - l)] = true

func _file_cell(k: String, c: Vector2i) -> void:
	var ts = _ts()
	var ch := chunk_of(c)
	if ts.wear.has(k):
		_wear_keys.get_or_add(ch, {})[k] = true
	if ts.surface.has(k):
		_surf_keys.get_or_add(ch, {})[k] = true

func _process(_d: float) -> void:
	if not _all_dirty and _dirty.is_empty():
		return
	var ts = _ts()
	if ts == null:
		return
	if ts.is_muddy() != _muddy:   # rain came or went: every track changes colour together
		_muddy = ts.is_muddy()
		_all_dirty = true
	if _all_dirty:
		_all_dirty = false
		_wear_keys.clear()
		_surf_keys.clear()
		for k in ts.wear:
			_file_cell(str(k), Trails.key_cell(str(k)))
		for k in ts.surface:
			_file_cell(str(k), Trails.key_cell(str(k)))
		for ch in _chunks:
			_dirty[ch] = true
		for ch in _wear_keys:
			_dirty[ch] = true
		for ch in _surf_keys:
			_dirty[ch] = true
		for sp in ts.snow_prints:
			_dirty[chunk_of(Trails.cell_of(Vector2(float(sp[0]), float(sp[1]))))] = true
	for ch in _dirty:
		if not _chunks.has(ch):
			var n := Node2D.new()
			n.draw.connect(_draw_chunk.bind(n, ch))
			add_child(n)
			_chunks[ch] = n
		(_chunks[ch] as Node2D).queue_redraw()
	_dirty.clear()

func _rand(k: String, salt: int) -> float:
	return float(abs(hash([k, salt])) % 1000) / 1000.0

## Gravel / boardwalk the player laid, from the Blender-baked strips (12-02): a short
## piece of strip per cell, turned along the way you walked it; the texture runs on
## from cell to cell (offset by how far along that direction the cell sits) so a
## straight run reads as one path.
func _draw_baked_surfaces(ci: Node2D, ts, surf: Array) -> void:
	for k in surf:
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
		ci.draw_set_transform(p, ang, Vector2.ONE)
		ci.draw_texture_rect_region(t, Rect2(-span * 0.5, -full * 0.5, span, full), Rect2(u0, 0, span * 2.0, full * 2.0))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_chunk(ci: Node2D, ch: Vector2i) -> void:
	var ts = _ts()
	if ts == null:
		return
	var worn: Array = (_wear_keys.get(ch, {}) as Dictionary).keys().filter(func(k): return ts.wear.has(k))
	var surf: Array = (_surf_keys.get(ch, {}) as Dictionary).keys().filter(func(k): return ts.surface.has(k))
	var half := Trails.WEAR_CELL * 0.5
	var muddy := _muddy
	# join neighbouring worn cells into one smooth band (no "string of beads")
	var dirt_col := Color(0.3, 0.22, 0.13) if muddy else Color(0.45, 0.35, 0.22)
	for k in worn:
		var c0: Vector2i = Trails.key_cell(str(k))
		var s0: int = ts.stage_at_cell(c0)
		if s0 < 2 or s0 == 4:
			continue
		for l in LINKS:
			var s1: int = ts.stage_at_cell(c0 + l)
			if s1 >= 2 and s1 != 4:
				var lvl := mini(s0, s1)
				if lvl == 2 and ForestGround.snowy_now():
					continue
				ci.draw_line(Trails.cell_center(c0), Trails.cell_center(c0 + l), dirt_col if lvl == 3 else Color(0.3, 0.42, 0.18, 0.8),
						half * (2.1 if lvl == 3 else 1.9))
	var baked: bool = TrailArt.tex("gravel") != null and TrailArt.tex("boardwalk") != null
	for k in surf:
		var c1: Vector2i = Trails.key_cell(str(k))
		if str(ts.surface[k]) != "gravel" or baked:
			continue
		for l in LINKS:
			var nk: String = Trails.cell_key(c1 + l)
			if str(ts.surface.get(nk, "")) == "gravel":
				ci.draw_line(Trails.cell_center(c1), Trails.cell_center(c1 + l), Color(0.68, 0.65, 0.58), half * 2.1)
	# worn ground (bent / trampled / dirt) — bigger, softer blobs so tracks join up
	var snowy: bool = ForestGround.snowy_now()
	for k in worn:
		var c: Vector2i = Trails.key_cell(str(k))
		var p: Vector2 = Trails.cell_center(c)
		var st: int = ts.stage_at_cell(c)
		if st == 4 or st == 0 or (snowy and st < 3):   # bent grass is under the snow
			continue
		var ang := deg_to_rad(float(ts.wear_dir.get(k, 0)))
		var fwd := Vector2.from_angle(ang)
		if st == 1:
			for b in 5:
				var o := Vector2((_rand(k, b) - 0.5) * Trails.WEAR_CELL * 0.8, (_rand(k, b + 9) - 0.5) * Trails.WEAR_CELL * 0.8)
				ci.draw_line(p + o, p + o + fwd * 9.0 + Vector2(0, -2), Color(0.36, 0.52, 0.22), 2.0)   # folded blades
		elif st == 2:
			ci.draw_circle(p, half * 1.05, Color(0.3, 0.42, 0.18, 0.8))
			for b in 4:
				var o2 := Vector2((_rand(k, b) - 0.5) * Trails.WEAR_CELL * 0.7, (_rand(k, b + 9) - 0.5) * Trails.WEAR_CELL * 0.7)
				ci.draw_line(p + o2, p + o2 + fwd * 11.0, Color(0.42, 0.55, 0.26), 2.0)
		else:
			ci.draw_circle(p, half * 1.05, dirt_col)
			for b2 in 3:   # pebbles + scuffs, not a pattern
				var o4 := Vector2((_rand(k, b2 + 30) - 0.5) * Trails.WEAR_CELL * 0.8, (_rand(k, b2 + 40) - 0.5) * Trails.WEAR_CELL * 0.8)
				ci.draw_circle(p + o4, 2.0 + _rand(k, b2 + 50) * 2.0, Color(0.25, 0.19, 0.12, 0.6) if muddy else Color(0.53, 0.42, 0.28))
			if muddy:
				ci.draw_circle(p + Vector2(5, 4), 4.0, Color(0.5, 0.55, 0.6, 0.5))   # puddle shine
	# laid surfaces
	if baked:
		_draw_baked_surfaces(ci, ts, surf)
	for k in surf:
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
				ci.draw_line(p2 + o3 - across * 18.0, p2 + o3 + across * 18.0, Color(0.55, 0.38, 0.22), 8.0)
				ci.draw_line(p2 + o3 - across * 18.0, p2 + o3 + across * 18.0, Color(0.42, 0.28, 0.15), 1.0)
		else:
			ci.draw_circle(p2, half * 1.1, Color(0.68, 0.65, 0.58))
			for s in 6:
				ci.draw_circle(p2 + Vector2((_rand(k, s) - 0.5) * 34.0, (_rand(k, s + 20) - 0.5) * 34.0), 1.8, Color(0.52, 0.5, 0.46))
		if ts.surface_weedy(str(k)):   # nobody's used it in a while — weeds poke through
			for wd in 5:
				var wp := p2 + Vector2((_rand(k, wd + 60) - 0.5) * 34.0, (_rand(k, wd + 70) - 0.5) * 34.0)
				ci.draw_line(wp, wp + Vector2(-3, -7), Color(0.3, 0.5, 0.2), 2.0)
				ci.draw_line(wp, wp + Vector2(3, -6), Color(0.35, 0.55, 0.22), 2.0)
	# footprints in the snow: a left and a right boot per stride, pressed in (blue shade,
	# with a lit rim on the far side)
	for sp in ts.snow_prints:
		var fp := Vector2(float(sp[0]), float(sp[1]))
		if chunk_of(Trails.cell_of(fp)) != ch:
			continue
		draw_print(ci, sp)

## One stride [x, y, angle]. The brewery yard draws its prints with this too.
static func draw_print(ci: Node2D, sp: Array) -> void:
	var fp := Vector2(float(sp[0]), float(sp[1]))
	var fwd := Vector2.from_angle(deg_to_rad(float(sp[2])))
	for s in [-1.0, 1.0]:
		var q: Vector2 = fp + fwd.orthogonal() * 5.5 * s + fwd * 7.0 * s
		_boot(ci, q + Vector2(1.0, 1.2), fwd, Color(1, 1, 1, 0.85))
		_boot(ci, q, fwd, Color(0.47, 0.56, 0.7, 0.95))

static func _boot(ci: Node2D, at: Vector2, fwd: Vector2, col: Color) -> void:
	for part in [[2.8, 5.6, 3.5], [-5.2, 3.0, 2.8]]:   # sole, heel: [along, half length, half width]
		var pts := PackedVector2Array()
		for i in 10:
			var t := TAU * i / 10.0
			pts.append(at + fwd * (float(part[0]) + cos(t) * float(part[1])) + fwd.orthogonal() * sin(t) * float(part[2]))
		ci.draw_colored_polygon(pts, col)
