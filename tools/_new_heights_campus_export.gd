# New Heights (user 2026-11-07): "we still need the campus to be put in, I don't think we need to change much of the
# campus". Dumps the campus exactly as the game builds it — every placed campus GLB (buildings, wall pieces, campus
# extras) with its world transform in BLENDER axes, the terrain heights inside the wall, the pond, and the campus
# roads/paths — for art work/buildings 3d/hb_new_heights.py.     Godot --headless --path . -s res://tools/_new_heights_campus_export.gd
extends SceneTree

const OUT := "C:/Users/lsosb/Desktop/viben liquid bliss/art work/buildings 3d/new_heights/new_heights_campus.json"
var _s = null
var _f := 0

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)

## Godot world -> Blender world: (x, y, z) -> (x, -z, y). A glTF model's Blender-local point (X, Y, Z) arrives in Godot
## as local (X, Z, -Y), so the Blender-space matrix is C * B * C^-1 with translation C * origin.
func _to_blender(t: Transform3D) -> Array:
	var C := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))   # columns: images of x, y, z
	var Bb : Basis = C * t.basis * C.inverse()
	var o := C * t.origin
	return [[Bb.x.x, Bb.y.x, Bb.z.x, o.x], [Bb.x.y, Bb.y.y, Bb.z.y, o.y], [Bb.x.z, Bb.y.z, Bb.z.z, o.z]]

func _under(n: Node, roots: Array) -> bool:
	var p := n
	while p != null:
		if p in roots: return true
		p = p.get_parent()
	return false

func _process(_d: float) -> bool:
	_f += 1
	if _f < 3: return false
	var skip : Array = []
	if _s.mill: skip.append(_s.mill)
	if _s.main_st: skip.append(_s.main_st)
	for a in _s.plan_areas:
		if a.area_name != "Campus": skip.append(a)              # Union Hill + the stadium are re-laid in New Heights
	var models : Array = []
	var stack : Array = [_s]
	while not stack.is_empty():
		var n : Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		if n == _s or not (n is Node3D): continue
		var sfp : String = n.scene_file_path
		if not sfp.ends_with(".glb") or _under(n, skip): continue
		models.append({"glb": ProjectSettings.globalize_path(sfp), "name": str(n.name), "m": _to_blender((n as Node3D).global_transform)})
	# terrain heights inside (and a little past) the wall
	var wall : Array = []
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var wsum := 0.0
	for p in _s._data["boundary"]:
		var w : Vector2 = _s._w(float(p[0]), float(p[1]))
		wall.append([snappedf(w.x, 0.01), snappedf(w.y, 0.01)])
		lo = lo.min(w); hi = hi.max(w)
		wsum += _s._hworld(w.x, w.y)
	var step := 6.0
	lo -= Vector2(30, 30); hi += Vector2(30, 30)
	var nx := int((hi.x - lo.x) / step) + 1
	var nz := int((hi.y - lo.y) / step) + 1
	var hs : Array = []
	for j in nz:
		for i in nx:
			hs.append(snappedf(_s._hworld(lo.x + i * step, lo.y + j * step), 0.01))
	# campus roads + paths (inside the wall): world segments with their draped heights
	var wpoly := PackedVector2Array()
	for p in wall: wpoly.append(Vector2(p[0], p[1]))
	var segs : Array = []
	for sg in _s._segs:
		var m : Vector2 = (sg[0] + sg[1]) * 0.5
		if not Geometry2D.is_point_in_polygon(m, wpoly): continue
		segs.append([snappedf(sg[0].x, 0.01), snappedf(sg[0].y, 0.01), snappedf(sg[1].x, 0.01), snappedf(sg[1].y, 0.01), float(sg[2]),
			snappedf(_s._road_y(sg[0]), 0.01), snappedf(_s._road_y(sg[1]), 0.01)])
	var pond_c : Vector2 = _s._w(_s.POND_C.x, _s.POND_C.y)
	var out := {"models": models, "terrain": {"x0": lo.x, "z0": lo.y, "step": step, "nx": nx, "nz": nz, "h": hs},
		"wall": wall, "wall_mean_h": wsum / maxf(1, wall.size()), "segs": segs,
		"pond": {"c": [pond_c.x, pond_c.y], "r": 45.0 * _s.M_PER_UNIT, "y": _s.POND_LEVEL * _s.HEIGHT_SCALE}}
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	var hmin := INF
	var hmax := -INF
	for h in hs:
		hmin = minf(hmin, h); hmax = maxf(hmax, h)
	print("[campus export] %d models, %d road segs, terrain %dx%d (%.1f..%.1f m), wall mean %.1f m -> %s" % [models.size(), segs.size(), nx, nz, hmin, hmax, out["wall_mean_h"], OUT])
	for m2 in models.slice(0, 40): print("   ", m2["name"], "  ", m2["glb"].get_file())
	quit()
	return true
