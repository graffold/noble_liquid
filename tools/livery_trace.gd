# livery_trace.gd — trace the Blender vinyl silhouettes into data/livery_vinyls.json.
#
#   1. blender --background --factory-startup --python tools/blender/livery_silhouettes.py -- <png_dir>
#   2. godot --headless --path . --script tools/livery_trace.gd -- <png_dir> [id ...]
#
# Dark pixels are ink. BitMap.opaque_to_polygons only returns outer outlines, so
# enclosed white areas (the tri-clamp's ring, a mug handle, a lens) are found with
# a flood fill from the border and joined to their outline by a zero-width bridge:
# one "keyhole" polygon that fills with the hole left open. Each vinyl is scaled
# to fit [-0.48, 0.48] and centred, then merged into the JSON (other keys kept).
extends SceneTree

const OUT_JSON := "res://data/livery_vinyls.json"
const EPSILON := 1.2        # outline simplification, in render pixels
const FIT := 0.96           # longest side in unit space
const MIN_AREA := 40.0      # px²: smaller ink / hole specks are dropped

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <png_dir> [id ...]")
		quit(1)
		return
	var dir: String = args[0]
	var only := args.slice(1)
	var data: Dictionary = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUT_JSON))
	if parsed is Dictionary:
		data = parsed
	var bad := 0
	var files := Array(DirAccess.get_files_at(dir))
	files.sort()
	for f: String in files:
		if not f.ends_with(".png"):
			continue
		var id := f.get_basename()
		if not only.is_empty() and not (id in only):
			continue
		var polys := trace(Image.load_from_file(dir.path_join(f)))
		var pts := 0
		var flat: Array = []
		for p: PackedVector2Array in polys:
			if Geometry2D.triangulate_polygon(p).is_empty():
				# Fine in pixels but not once scaled down: hull the sliver instead.
				p = Geometry2D.convex_hull(p)
				p.remove_at(p.size() - 1)
			if Geometry2D.triangulate_polygon(p).is_empty():
				push_warning("%s: a piece did not triangulate (%d pts, area %.4f, centre %s)"
					% [id, p.size(), _area(p), _centre(p)])
				bad += 1
			pts += p.size()
			var arr: Array = []
			for v in p:
				arr.append(snappedf(v.x, 0.0001))
				arr.append(snappedf(v.y, 0.0001))
			flat.append(arr)
		data[id] = flat
		print("[trace] %-22s %3d pieces %5d points" % [id, polys.size(), pts])
	var keys := data.keys()
	keys.sort()
	var ordered := {}
	for k in keys:
		ordered[k] = data[k]
	var fa := FileAccess.open(OUT_JSON, FileAccess.WRITE)
	fa.store_string(JSON.stringify(ordered))
	fa.close()
	print("[trace] wrote %s (%d vinyls)%s" % [OUT_JSON, ordered.size(), "" if bad == 0 else "  —  %d BAD PIECES" % bad])
	quit(0 if bad == 0 else 1)


## Ink outlines (holes bridged in) for one render, in unit space.
static func trace(img: Image) -> Array:
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var ink := PackedByteArray()
	ink.resize(w * h)
	for y in h:
		for x in w:
			ink[y * w + x] = 1 if img.get_pixel(x, y).get_luminance() < 0.5 else 0
	# Flood the background in from the border; white left unreached is a hole.
	var outside := PackedByteArray()
	outside.resize(w * h)
	var queue := PackedInt32Array()
	for x in w:
		for y in [0, h - 1]:
			_seed(ink, outside, queue, y * w + x)
	for y in h:
		for x in [0, w - 1]:
			_seed(ink, outside, queue, y * w + x)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var x := i % w
		var y := i / w
		if x > 0: _seed(ink, outside, queue, i - 1)
		if x < w - 1: _seed(ink, outside, queue, i + 1)
		if y > 0: _seed(ink, outside, queue, i - w)
		if y < h - 1: _seed(ink, outside, queue, i + w)
	var ink_bm := BitMap.new()
	ink_bm.create(Vector2i(w, h))
	var hole_bm := BitMap.new()
	hole_bm.create(Vector2i(w, h))
	var any_hole := false
	for y in h:
		for x in w:
			var i := y * w + x
			if ink[i] == 1:
				ink_bm.set_bit(x, y, true)
			elif outside[i] == 0:
				hole_bm.set_bit(x, y, true)
				any_hole = true
	var rect := Rect2i(0, 0, w, h)
	# Specks smaller than MIN_AREA px² are anti-aliasing crumbs, not art.
	var keep := func(p): return p.size() >= 3 and absf(_area(p)) >= MIN_AREA
	var outers: Array = Array(ink_bm.opaque_to_polygons(rect, EPSILON)).filter(keep)
	var holes: Array = []
	if any_hole:
		holes = Array(hole_bm.opaque_to_polygons(rect, EPSILON)).filter(keep)
	# Each hole goes to the smallest outline that holds (nearly) all its points.
	var areas: Array = outers.map(func(p): return absf(_area(p)))
	var owned: Array = []
	for o in outers:
		owned.append([])
	for hp: PackedVector2Array in holes:
		var best := -1
		for k in outers.size():
			var inside := 0
			for v in hp:
				if Geometry2D.is_point_in_polygon(v, outers[k]):
					inside += 1
			if inside >= hp.size() * 0.8 and (best < 0 or areas[k] < areas[best]):
				best = k
		if best >= 0:
			owned[best].append(hp)
	var out: Array = []
	for k in outers.size():
		var p: PackedVector2Array = outers[k]
		for hp: PackedVector2Array in owned[k]:
			p = _bridge(p, hp)
		if Geometry2D.triangulate_polygon(p).is_empty():
			for q: PackedVector2Array in _repair(p):     # a pinched outline: let Clipper untangle it
				if Geometry2D.triangulate_polygon(q).is_empty():
					q = Geometry2D.convex_hull(q)         # last resort for a crumb-sized sliver
					q.remove_at(q.size() - 1)
				out.append(q)
		else:
			out.append(p)
	return _normalize(out)


## Untangle a self-touching outline into simple pieces (holes bridged back in).
static func _repair(p: PackedVector2Array) -> Array:
	var parts: Array = Geometry2D.merge_polygons(p, p)
	if parts.is_empty():
		return []
	var big: PackedVector2Array = parts[0]
	for q: PackedVector2Array in parts:
		if absf(_area(q)) > absf(_area(big)):
			big = q
	var cw := Geometry2D.is_polygon_clockwise(big)
	var outs: Array = parts.filter(func(q): return Geometry2D.is_polygon_clockwise(q) == cw)
	var hs: Array = parts.filter(func(q): return Geometry2D.is_polygon_clockwise(q) != cw)
	var res: Array = []
	for o: PackedVector2Array in outs:
		var q := o
		for hp: PackedVector2Array in hs:
			if Geometry2D.is_point_in_polygon(hp[0], o):
				q = _bridge(q, hp)
		res.append(q)
	return res


static func _seed(ink: PackedByteArray, outside: PackedByteArray, queue: PackedInt32Array, i: int) -> void:
	if ink[i] == 0 and outside[i] == 0:
		outside[i] = 1
		queue.append(i)


static func _centre(p: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for v in p:
		c += v
	return c / maxf(1.0, float(p.size()))


static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		var j := (i + 1) % p.size()
		a += p[i].x * p[j].y - p[j].x * p[i].y
	return a * 0.5


## Splice `hole` into `outer` at their closest pair of points (a zero-width cut),
## winding the hole the other way so it stays open when filled.
static func _bridge(outer: PackedVector2Array, hole: PackedVector2Array) -> PackedVector2Array:
	if Geometry2D.is_polygon_clockwise(hole) == Geometry2D.is_polygon_clockwise(outer):
		hole.reverse()
	var bi := 0
	var bj := 0
	var bd := INF
	for i in outer.size():
		for j in hole.size():
			var d := outer[i].distance_squared_to(hole[j])
			if d < bd:
				bd = d
				bi = i
				bj = j
	var res := PackedVector2Array()
	for i in bi + 1:
		res.append(outer[i])
	for k in hole.size() + 1:
		res.append(hole[(bj + k) % hole.size()])
	for i in range(bi, outer.size()):
		res.append(outer[i])
	return res


static func _normalize(polys: Array) -> Array:
	if polys.is_empty():
		return polys
	var r := Rect2((polys[0] as PackedVector2Array)[0], Vector2.ZERO)
	for p: PackedVector2Array in polys:
		for v in p:
			r = r.expand(v)
	var s := FIT / maxf(r.size.x, r.size.y)
	var c := r.get_center()
	var out: Array = []
	for p: PackedVector2Array in polys:
		var q := PackedVector2Array()
		for v in p:
			q.append((v - c) * s)
		out.append(q)
	return out
