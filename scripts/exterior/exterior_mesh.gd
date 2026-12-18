# exterior_mesh.gd — accumulates the brewery exterior's geometry into one surface
# per material, then emits a MeshInstance3D per material (a few draw calls total).
# Geometry is in building-local metres (x east, y up, z south). UVs are world-space
# per face so siding/roof textures line up like the mockup:
#   "wall"  : vertical faces u = along wall, v = height; top faces u = x, v = z
#   "roofX" : ridge runs along x  → u = x, v = z + y   (seams run down the slope)
#   "roofZ" : ridge runs along z  → u = z, v = x + y
# Material keys: "t:<texture key>" (textured), "c:#rrggbb[:rough]" (flat colour), "glass".
class_name ExteriorMesh
extends RefCounted

var _st: Dictionary = {}

func _surface(key: String) -> SurfaceTool:
	if not _st.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[key] = st
	return _st[key]

static func _uv(p: Vector3, n: Vector3, mode: String, tile: float) -> Vector2:
	var u: float
	var v: float
	if mode == "roofX":
		u = p.x; v = p.z + p.y
	elif mode == "roofZ":
		u = p.z; v = p.x + p.y
	elif absf(n.y) > 0.7:
		u = p.x; v = p.z
	elif absf(n.x) > absf(n.z):
		u = p.z; v = -p.y
	else:
		u = p.x; v = -p.y
	return Vector2(u, v) / tile

func tri(key: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3, mode: String = "wall", tile: float = 3.0) -> void:
	var st := _surface(key)
	for p in [a, b, c]:
		st.set_normal(n)
		st.set_uv(_uv(p, n, mode, tile))
		st.add_vertex(p)

func quad(key: String, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, mode: String = "wall", tile: float = 3.0) -> void:
	tri(key, p0, p1, p2, n, mode, tile)
	tri(key, p0, p2, p3, n, mode, tile)

## Axis-aligned or transformed box. `xf` places the box centre; size is full extents.
func box_xf(key: String, xf: Transform3D, size: Vector3, mode: String = "wall", tile: float = 3.0) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for i in 8:
		c.append(xf * Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z))
	var b := xf.basis
	var faces := [
		[[0, 2, 6, 4], Vector3(-1, 0, 0)], [[1, 5, 7, 3], Vector3(1, 0, 0)],
		[[0, 4, 5, 1], Vector3(0, -1, 0)], [[2, 3, 7, 6], Vector3(0, 1, 0)],
		[[0, 1, 3, 2], Vector3(0, 0, -1)], [[4, 6, 7, 5], Vector3(0, 0, 1)],
	]
	for f in faces:
		var idx: Array = f[0]
		var n: Vector3 = (b * (f[1] as Vector3)).normalized()
		quad(key, c[idx[0]], c[idx[1]], c[idx[2]], c[idx[3]], n, mode, tile)

func box(key: String, center: Vector3, size: Vector3, mode: String = "wall", tile: float = 3.0) -> void:
	box_xf(key, Transform3D(Basis(), center), size, mode, tile)

## Extrude a 2D profile (u across, v up) along local z by `length`, placed by `xf`.
func prism(key: String, poly: PackedVector2Array, length: float, xf: Transform3D, mode: String = "wall", tile: float = 3.0, caps: bool = true) -> void:
	var area := 0.0
	for i in poly.size():
		var a := poly[i]; var b := poly[(i + 1) % poly.size()]
		area += a.x * b.y - b.x * a.y
	var ccw := area > 0.0
	var hl := length * 0.5
	for i in poly.size():
		var a := poly[i]; var b := poly[(i + 1) % poly.size()]
		var d := b - a
		var nl := Vector3(d.y, -d.x, 0.0) if ccw else Vector3(-d.y, d.x, 0.0)
		if nl.length() < 1e-5:
			continue
		var n := (xf.basis * nl.normalized()).normalized()
		quad(key, xf * Vector3(a.x, a.y, -hl), xf * Vector3(b.x, b.y, -hl), xf * Vector3(b.x, b.y, hl), xf * Vector3(a.x, a.y, hl), n, mode, tile)
	if caps:
		var ids := Geometry2D.triangulate_polygon(poly)
		for side in [-1.0, 1.0]:
			var n := (xf.basis * Vector3(0, 0, side)).normalized()
			for t in range(0, ids.size(), 3):
				var p0 := poly[ids[t]]; var p1 := poly[ids[t + 1]]; var p2 := poly[ids[t + 2]]
				tri(key, xf * Vector3(p0.x, p0.y, side * hl), xf * Vector3(p1.x, p1.y, side * hl), xf * Vector3(p2.x, p2.y, side * hl), n, mode, tile)

## Wall panel along a footprint edge with (possibly) different top heights at each end.
func wall_panel(key: String, a: Vector2, b: Vector2, ha: float, hb: float, thick: float, outward: Vector2, tile: float, y0: float = 0.0) -> void:
	var o := outward.normalized()
	var ia := a - o * thick; var ib := b - o * thick
	var n := Vector3(o.x, 0, o.y)
	quad(key, Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, hb, b.y), Vector3(a.x, ha, a.y), n, "wall", tile)
	quad(key, Vector3(ia.x, y0, ia.y), Vector3(ib.x, y0, ib.y), Vector3(ib.x, hb, ib.y), Vector3(ia.x, ha, ia.y), -n, "wall", tile)
	quad(key, Vector3(a.x, ha, a.y), Vector3(b.x, hb, b.y), Vector3(ib.x, hb, ib.y), Vector3(ia.x, ha, ia.y), Vector3.UP, "wall", tile)

func tri_uv(key: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var st := _surface(key)
	for pair in [[a, ua], [b, ub], [c, uc]]:
		st.set_normal(n)
		st.set_uv(pair[1])
		st.add_vertex(pair[0])

## Upright cylinder; sides get wrap-around UVs (u = arc length, v = height) so
## siding/brick textures run continuously round a tower.
func cylinder(key: String, base: Vector3, r: float, h: float, seg: int = 24, top: bool = true, tile: float = 1.0) -> void:
	for i in seg:
		var a0 := TAU * i / seg; var a1 := TAU * (i + 1) / seg
		var d0 := Vector3(cos(a0), 0, sin(a0)); var d1 := Vector3(cos(a1), 0, sin(a1))
		var n := (d0 + d1).normalized()
		var u0 := a0 * r / tile; var u1 := a1 * r / tile; var vh := -h / tile
		var p0 := base + d0 * r; var p1 := base + d1 * r
		var p2 := p1 + Vector3(0, h, 0); var p3 := p0 + Vector3(0, h, 0)
		tri_uv(key, p0, p1, p2, n, Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, vh))
		tri_uv(key, p0, p2, p3, n, Vector2(u0, 0), Vector2(u1, vh), Vector2(u0, vh))
		if top:
			var c := base + Vector3(0, h, 0)
			tri(key, c, c + d0 * r, c + d1 * r, Vector3.UP, "wall", 1.0)

## UV sphere (shrubs, tree crowns). `sy` squashes it vertically.
func sphere(key: String, c: Vector3, r: float, seg: int = 12, rings: int = 8, sy: float = 1.0) -> void:
	for i in rings:
		var a0 := PI * float(i) / rings - PI / 2.0; var a1 := PI * float(i + 1) / rings - PI / 2.0
		for j in seg:
			var b0 := TAU * float(j) / seg; var b1 := TAU * float(j + 1) / seg
			var pts := []
			for ab in [[a0, b0], [a0, b1], [a1, b1], [a1, b0]]:
				var a: float = ab[0]; var b: float = ab[1]
				pts.append(Vector3(cos(a) * cos(b), sin(a), cos(a) * sin(b)))
			var n: Vector3 = (pts[0] + pts[2]).normalized()
			var p: Array = []
			for v in pts:
				var q: Vector3 = v
				p.append(c + Vector3(q.x * r, q.y * r * sy, q.z * r))
			quad(key, p[0], p[1], p[2], p[3], n, "wall", 1.0)

## Round cone roof with radial UVs (u = arc length, v = slope distance).
func cone_roof(key: String, base: Vector3, r: float, h: float, tile: float, seg: int = 28) -> void:
	var apex := base + Vector3(0, h, 0)
	var sl := sqrt(r * r + h * h)
	for i in seg:
		var a0 := TAU * i / seg; var a1 := TAU * (i + 1) / seg
		var p0 := base + Vector3(cos(a0), 0, sin(a0)) * r; var p1 := base + Vector3(cos(a1), 0, sin(a1)) * r
		var n := (p1 - p0).cross(apex - p0).normalized()
		if n.y < 0: n = -n
		tri_uv(key, p0, p1, apex, n, Vector2(a0 * r / tile, sl / tile), Vector2(a1 * r / tile, sl / tile), Vector2((a0 + a1) * 0.5 * r / tile, 0))

## Pyramid/cone with its base at `base` (y up), `seg` sides.
func cone(key: String, base: Vector3, r: float, h: float, seg: int = 4, rot: float = PI / 4.0) -> void:
	var apex := base + Vector3(0, h, 0)
	for i in seg:
		var a0 := TAU * i / seg + rot; var a1 := TAU * (i + 1) / seg + rot
		var p0 := base + Vector3(cos(a0), 0, sin(a0)) * r; var p1 := base + Vector3(cos(a1), 0, sin(a1)) * r
		var n := (p1 - p0).cross(apex - p0).normalized()
		if n.y < 0: n = -n
		tri(key, p0, p1, apex, n, "wall", 1.0)

## Flat (partial) disc in a vertical plane facing +z, angles in radians (0 = +x, PI/2 = up).
func disc(key: String, center: Vector3, r: float, a0: float = 0.0, a1: float = TAU, seg: int = 24) -> void:
	for i in seg:
		var t0 := lerpf(a0, a1, float(i) / seg); var t1 := lerpf(a0, a1, float(i + 1) / seg)
		tri(key, center, center + Vector3(cos(t0), sin(t0), 0) * r, center + Vector3(cos(t1), sin(t1), 0) * r, Vector3(0, 0, 1), "wall", 1.0)

func ring(key: String, center: Vector3, r0: float, r1: float, a0: float = 0.0, a1: float = TAU, seg: int = 24) -> void:
	for i in seg:
		var t0 := lerpf(a0, a1, float(i) / seg); var t1 := lerpf(a0, a1, float(i + 1) / seg)
		var d0 := Vector3(cos(t0), sin(t0), 0); var d1 := Vector3(cos(t1), sin(t1), 0)
		quad(key, center + d0 * r0, center + d1 * r0, center + d1 * r1, center + d0 * r1, Vector3(0, 0, 1), "wall", 1.0)

## A thin bar from p to q (in a vertical z-facing plane), width w, depth d.
func bar(key: String, p: Vector3, q: Vector3, w: float, d: float) -> void:
	var dir := q - p
	var ln := dir.length()
	if ln < 1e-4:
		return
	var x := dir / ln
	var z := Vector3(0, 0, 1)
	var y := z.cross(x).normalized()
	z = x.cross(y).normalized()
	box_xf(key, Transform3D(Basis(x, y, z), (p + q) * 0.5), Vector3(ln, w, d), "wall", 1.0)

# ── output ──────────────────────────────────────────────────────────────────
static func make_material(key: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.metallic = 0.0
	m.metallic_specular = 0.35
	m.roughness = 0.8
	if key.begins_with("t:"):
		var tk := key.substr(2)
		m.albedo_texture = ExteriorTextures.get_tex(tk)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.texture_repeat = true
		if tk.begins_with("seam") or tk in ["corr", "galv", "galvRust", "corten", "zinc", "decoSteel", "rivetSteel", "copper"]:
			m.roughness = 0.55
			m.metallic_specular = 0.5
	elif key == "glass":
		m.albedo_color = Color.html("#8ea7ba")
		m.roughness = 0.15
		m.metallic_specular = 0.8
	elif key == "glow":          # night-pass window glass: warm interior light
		m.albedo_color = Color.html("#2a1c10")
		m.emission_enabled = true
		m.emission = Color.html("#ffb45e")
		m.emission_energy_multiplier = 1.6
	elif key == "bulb":          # night-pass lamp bulbs
		m.albedo_color = Color.BLACK
		m.emission_enabled = true
		m.emission = Color.html("#ffd08a")
		m.emission_energy_multiplier = 3.0
	elif key == "shadow":        # ground-shadow mask pass
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color.BLACK
	elif key.begins_with("c:"):
		var p := key.substr(2).split(":")
		m.albedo_color = Color.html(p[0])
		if p.size() > 1:
			m.roughness = float(p[1])
	return m

## Ground shadow of a convex solid: project its vertices onto y=0 along the sun
## (`off` = ground shift per metre of height) and fill the convex hull.
func shadow_hull(points: Array, off: Vector2) -> void:
	var pts := PackedVector2Array()
	for p in points:
		var v: Vector3 = p
		pts.append(Vector2(v.x, v.z) + off * maxf(v.y, 0.0))
	var hull := Geometry2D.convex_hull(pts)
	if hull.size() < 4:
		return
	var c := hull[0]
	for i in range(1, hull.size() - 2):
		tri("shadow", Vector3(c.x, 0.02, c.y), Vector3(hull[i].x, 0.02, hull[i].y), Vector3(hull[i + 1].x, 0.02, hull[i + 1].y), Vector3.UP, "wall", 1.0)

func is_empty() -> bool:
	return _st.is_empty()

func emit(parent: Node3D, layer: int = 1) -> void:
	for key in _st:
		var st: SurfaceTool = _st[key]
		var mesh := st.commit()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = make_material(key)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if key in ["shadow", "glow", "bulb"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.layers = layer
		parent.add_child(mi)
