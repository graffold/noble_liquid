## One area of The Heights re-layout (user-approved 2026-11-01; layout data/campus/heights_plan.json from
## tools/heights_plan_gen.gd, buildings modelled + approved in Blender and exported by
## art work/buildings 3d/export_heights_new_glb.py to assets/heights_campus/new/): Union Hill, the stadium, or the
## campus pocket features. Stands on the campus terrain (heights_campus.gd's _hworld / _road_y).
## It looks like a district to the delivery driver: `poi`, `data.boxes` (tagged shop boxes), `bbox`, `poi_curb()`.
extends Node3D

const NEW_DIR := "res://assets/heights_campus/new/"
const SETBACK : float = 3.6             # Union Hill: the house front stands this far back from the kerb (stoops, porches)
const DRAPE_CELL : float = 3.0
const MASONRY_SRC := "res://scripts/logistics/mill_district.gd"

var campus = null                       # heights_campus.gd
var area_name : String = ""             # "Union Hill" / "Stadium" / "Campus" (the invoice book's district)
var poi : Dictionary = {}               # name -> {pos: Vector3, out: Vector3}   (local = world: the area sits at 0,0,0)
var data : Dictionary = {"boxes": []}   # [{tag, c:[x,y,z], half:[x,y,z], yaw}] — shops (tagged) + every building
var bbox := Rect2()
var _index : Dictionary = {}
var _mason = null                       # a mill_district.gd instance, only for its brick materials
var _mason_cache : Dictionary = {}

func poi_curb(name: String, out_m: float = 6.0) -> Vector3:
	if not poi.has(name):
		return Vector3.INF
	var p : Dictionary = poi[name]
	return to_global(p["pos"] + p["out"] * out_m)

static func v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

func _grow_bbox(p: Vector2) -> void:
	bbox = Rect2(p, Vector2.ZERO) if bbox.size == Vector2.ZERO and bbox.position == Vector2.ZERO else bbox.expand(p)

func _ground(p: Vector2) -> float:
	return campus._hworld(p.x, p.y)

func _exit_tree() -> void:
	if _mason != null:
		_mason.free()
		_mason = null

func _load_index() -> void:
	if not _index.is_empty():
		return
	var f := FileAccess.open(NEW_DIR + "index.json", FileAccess.READ)
	if f:
		_index = JSON.parse_string(f.get_as_text())

# ── placing the Blender models ───────────────────────────────────────────────
## Blender frame -> Godot: (x, y, z) -> (x, z, -y); a model's front faces Blender -Y = local +Z.
## The transform that stands a model with its Blender point (0, front_y) on `front` (world xz), facing `out`.
func _place_xf(front: Vector2, out: Vector2, front_y: float, y: float, sx: float = 1.0) -> Transform3D:
	var yaw := atan2(out.x, out.y)
	var b := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(sx, 1.0, 1.0))
	var o := Vector3(front.x, y, front.y) - b * Vector3(0.0, 0.0, -front_y)
	return Transform3D(b, o)

## A GLB instanced once (shops, the stadium, the church, campus sheds); brick surfaces get the district bricks.
func _instance(slug: String, xf: Transform3D) -> Node3D:
	var ps : PackedScene = load(NEW_DIR + slug + ".glb")
	if ps == null:
		push_warning("[plan area] missing %s.glb (run export_heights_new_glb.py)" % slug)
		return null
	var n : Node3D = ps.instantiate()
	n.transform = xf
	add_child(n)
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		_matte(mi as MeshInstance3D)
		_masonry(mi as MeshInstance3D)
	return n

## glTF brings Blender's Principled defaults in shiny: flat lots and paving mirror the sky as pale blue. Matte them
## (glass keeps its shine).
var _matte_cache : Dictionary = {}
func _matte(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var src = mi.mesh.surface_get_material(i)
		if src == null or not (src is StandardMaterial3D) or str(src.resource_name).contains("glass"):
			continue
		if not _matte_cache.has(src):
			var m : StandardMaterial3D = (src as StandardMaterial3D).duplicate()
			m.roughness = maxf(m.roughness, 0.92)
			m.metallic = 0.0
			m.metallic_specular = 0.2
			if str(src.resource_name).begins_with("hb_asphalt"):
				m.albedo_color = Color(0.11, 0.11, 0.12)       # match the campus road ribbons (the glTF grey reads pale blue)
			_matte_cache[src] = m
		mi.set_surface_override_material(i, _matte_cache[src])

func _masonry(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	if _mason == null:
		_mason = load(MASONRY_SRC).new()
	for i in mi.mesh.get_surface_count():
		var src = mi.mesh.surface_get_material(i)
		if src == null or not (src is StandardMaterial3D):
			continue
		var nm : String = str(src.resource_name)
		var key := ""
		for p in _mason.MASONRY:
			if nm.begins_with(p) and p.length() > key.length():
				key = p
		if key == "":
			continue
		if not _mason_cache.has(nm):
			_mason_cache[nm] = _mason._brick_material((src as StandardMaterial3D).albedo_color, _mason.MASONRY[key], nm.hash())
		mi.set_surface_override_material(i, _mason_cache[nm])

## The meshes inside a GLB with their transforms relative to its root (for MultiMesh instancing).
func _harvest(slug: String) -> Array:
	var ps : PackedScene = load(NEW_DIR + slug + ".glb")
	if ps == null:
		push_warning("[plan area] missing %s.glb" % slug)
		return []
	var root : Node3D = ps.instantiate()
	var out : Array = []
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var xf := Transform3D.IDENTITY
		var nd : Node = m
		while nd != null and nd != root:
			xf = (nd as Node3D).transform * xf
			nd = nd.get_parent()
		out.append([m.mesh, xf, str(m.name)])
	root.free()
	return out

func _body() -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1 | 4
	b.collision_mask = 0
	b.add_to_group("wall")
	add_child(b)
	return b

func _solid(body: StaticBody3D, c: Vector3, size: Vector3, yaw: float) -> void:
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	cs.shape = bx
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), c)
	body.add_child(cs)

func _record(tag: String, c: Vector2, y0: float, half_w: float, half_d: float, h: float, out: Vector2) -> void:
	# box yaw in the district convention (local +X along the frontage, ax = (cos yaw, -sin yaw))
	var ax := Vector2(out.y, -out.x)
	data["boxes"].append({"tag": tag, "c": [c.x, y0 + h * 0.5, c.y], "half": [half_w, h * 0.5, half_d], "yaw": atan2(-ax.y, ax.x)})
	_grow_bbox(c)

# ── UNION HILL ───────────────────────────────────────────────────────────────
const UH_VARIANTS := ["uh_greek_3", "uh_italianate_3", "uh_porch_3", "uh_bay_3", "uh_greek_17", "uh_italianate_17",
	"uh_porch_17", "uh_bay_17", "uh_greek_29", "uh_italianate_29", "uh_porch_29", "uh_bay_29"]
const UH_SHOP := {"Circle Market": "uh_shop_circlemarket", "The Steeple Tavern": "uh_shop_thesteepletavern",
	"Rowhouse Kitchen": "uh_shop_rowhousekitchen", "Parkside Bakehouse": "uh_shop_parksidebakehouse"}

func build_union_hill(d: Dictionary) -> void:
	area_name = "Union Hill"
	name = "UnionHill"
	_load_index()
	var houses : Array = d["houses"]
	# shops are 9 m wide: clear the plain rowhouses beside each one on its row
	var shops : Array = []
	for h in houses:
		if h.has("tag"):
			shops.append(h)
	var body := _body()
	var per_variant := {}                                  # slug -> [Transform3D]
	for i in houses.size():
		var h : Dictionary = houses[i]
		var c := v2(h["c"])
		var out := v2(h["out"])
		var half := v2(h["half"])
		var kerb := c + out * half.y
		var front := kerb - out * SETBACK
		if h.has("tag"):
			var slug : String = UH_SHOP.get(str(h["tag"]), "")
			var meta : Dictionary = _index.get(slug, {})
			var fy : float = float(meta.get("front_y", 5.0))
			_instance(slug, _place_xf(front, out, fy, _ground(front)))
			var dep : float = float(meta.get("depth", 14.0))
			var cc := front - out * dep * 0.5
			_solid(body, Vector3(cc.x, 4.5, cc.y), Vector3(9.0, 9.0, dep), atan2(out.x, out.y))
			_record(str(h["tag"]), cc, 0.0, 4.5, dep * 0.5, 9.0, out)
			poi[str(h["tag"])] = {"pos": Vector3(front.x, _ground(front), front.y), "out": Vector3(out.x, 0, out.y)}
			continue
		var crowded := false
		for s in shops:
			if v2(s["out"]).dot(out) > 0.99 and v2(s["c"]).distance_to(c) < 4.5 + half.x + 0.3:
				crowded = true
		if crowded:
			continue
		var slug2 : String = UH_VARIANTS[(int(h["col"]) * 5 + i * 7) % UH_VARIANTS.size()]
		var meta2 : Dictionary = _index.get(slug2, {})
		var fy2 : float = float(meta2.get("front_y", 5.0))
		var w : float = half.x * 2.0 + 0.3
		var xf := _place_xf(front, out, fy2, _ground(front), w / float(meta2.get("width", 6.5)))
		if not per_variant.has(slug2):
			per_variant[slug2] = []
		per_variant[slug2].append(xf)
		var dep2 : float = float(meta2.get("depth", 12.0))
		var hh : float = float(meta2.get("h", 10.0))
		var cc2 := front - out * dep2 * 0.5
		_solid(body, Vector3(cc2.x, hh * 0.5, cc2.y), Vector3(w, hh, dep2), atan2(out.x, out.y))
		_record("", cc2, 0.0, w * 0.5, dep2 * 0.5, hh, out)
	# one MultiMesh per mesh of each variant: 300+ houses in a few dozen draw calls
	for slug in per_variant:
		var xfs : Array = per_variant[slug]
		for entry in _harvest(slug):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = entry[0]
			mm.instance_count = xfs.size()
			for k in xfs.size():
				mm.set_instance_transform(k, (xfs[k] as Transform3D) * (entry[1] as Transform3D))
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "%s_%s" % [slug, entry[2]]
			mmi.multimesh = mm
			mmi.visibility_range_end = 650.0
			add_child(mmi)
			_masonry_mm(mmi)
	# the hilltop park (a lawn with trees) and the church on its green, facing south down the hill
	var park := PackedVector2Array()
	for p in d["park"]:
		park.append(v2(p))
	_drape(park, _flat_mat(Color(0.30, 0.52, 0.24)), 0.04)
	_park_trees(park)
	var green := PackedVector2Array()
	for p in d["green"]:
		green.append(v2(p))
	_drape(green, _flat_mat(Color(0.33, 0.55, 0.26)), 0.04)
	var gc := Vector2.ZERO
	for p in green:
		gc += p
	gc /= green.size()
	var gfront := Vector2(gc.x, gc.y + 13.0)
	var cmeta : Dictionary = _index.get("uh_church", {})
	_instance("uh_church", _place_xf(gfront, Vector2(0, 1), float(cmeta.get("front_y", -1.3)), _ground(gfront)))
	_solid(body, Vector3(gc.x, 6.0, gfront.y - 6.3 - 3.0 - 13.0), Vector3(14.0, 12.0, 26.0), 0.0)
	_solid(body, Vector3(gc.x, 8.0, gfront.y - 6.3 + 0.4), Vector3(5.6, 16.0, 5.6), 0.0)

## MultiMesh draws the mesh's own surface materials (a MultiMeshInstance3D can only override the whole mesh), so
## bake the matte + district-brick materials into a copy of the mesh instead.
func _masonry_mm(mmi: MultiMeshInstance3D) -> void:
	var mesh = mmi.multimesh.mesh
	if mesh == null or not (mesh is ArrayMesh):
		return
	var tmp := MeshInstance3D.new()
	tmp.mesh = mesh
	_matte(tmp)
	_masonry(tmp)
	var baked : ArrayMesh = (mesh as ArrayMesh).duplicate()
	for i in baked.get_surface_count():
		var ov = tmp.get_surface_override_material(i)
		if ov != null:
			baked.surface_set_material(i, ov)
	mmi.multimesh.mesh = baked
	tmp.free()

func _flat_mat(col: Color, tex: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	if tex:
		m.albedo_texture = tex
	return m

## A ground sheet over a polygon, draped on the terrain (grid of DRAPE_CELL quads whose centres are inside it).
func _drape(poly: PackedVector2Array, mat: Material, lift: float, uv_scale: float = 0.1) -> void:
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 0
	var y := lo.y
	while y < hi.y:
		var x := lo.x
		while x < hi.x:
			if Geometry2D.is_point_in_polygon(Vector2(x + DRAPE_CELL * 0.5, y + DRAPE_CELL * 0.5), poly):
				var q : Array = []
				for dd in [Vector2(0, 0), Vector2(DRAPE_CELL, 0), Vector2(DRAPE_CELL, DRAPE_CELL), Vector2(0, DRAPE_CELL)]:
					var p : Vector2 = Vector2(x, y) + dd
					q.append(Vector3(p.x, campus._road_y(p) + lift, p.y))
				for idx in [0, 1, 2, 0, 2, 3]:
					var v : Vector3 = q[idx]
					st.set_uv(Vector2(v.x, v.z) * uv_scale)
					st.add_vertex(v)
				n += 1
			x += DRAPE_CELL
		y += DRAPE_CELL
	if n == 0:
		return
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	for p in poly:
		_grow_bbox(p)

func _park_trees(poly: PackedVector2Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	var spots : Array = []
	for i in 70:
		var p := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
		if Geometry2D.is_point_in_polygon(p, poly) and not campus._on_road(p):
			spots.append(Vector3(p.x, _ground(p), p.y))
	var leaf := SphereMesh.new()
	leaf.radius = 2.6; leaf.height = 4.8; leaf.radial_segments = 9; leaf.rings = 5
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.2; trunk.bottom_radius = 0.3; trunk.height = 3.2; trunk.radial_segments = 6; trunk.rings = 0
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	for pair in [[leaf, Color(0.17, 0.42, 0.14), 4.4], [trunk, Color(0.30, 0.18, 0.08), 1.5]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = pair[0]
		mm.instance_count = spots.size()
		for i in spots.size():
			var s : Vector3 = spots[i]
			mm.set_instance_transform(i, Transform3D(Basis(), s + Vector3(0, float(pair[2]), 0)))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = _flat_mat(pair[1])
		add_child(mi)
	for s in spots:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.45; cyl.height = 4.0
		cs.shape = cyl
		cs.position = (s as Vector3) + Vector3(0, 2.0, 0)
		body.add_child(cs)

# ── STADIUM: the Blender model sits with its origin on LOT B's centre (+Y north = Godot -Z) ──────────────
func build_stadium(d: Dictionary) -> void:
	area_name = "Stadium"
	name = "Stadium"
	_load_index()
	var meta : Dictionary = _index.get("stadium", {})
	var lot_b := Vector2.ZERO
	for lot in d["lots"]:
		var lc := v2(lot["c"])
		var lh := v2(lot["half"])
		_grow_bbox(lc - lh)
		_grow_bbox(lc + lh)
		campus.paved.append(Rect2(lc - lh, lh * 2.0))
		if str(lot["kind"]) == "small":
			lot_b = lc
	var y0 := _ground(lot_b)
	var pcx : float = lot_b.x + float(meta.get("cx", -114.0))
	var phw : float = float(meta.get("hw", 72.0))
	var phl : float = float(meta.get("hl", 98.0))
	campus.paved.append(Rect2(Vector2(pcx - phw - 12.0, lot_b.y - phl - 8.0), Vector2(phw + 12.0 + (lot_b.x - 30.0 - pcx), (phl + 8.0) * 2.0)))   # apron round the bowl
	campus.paved.append(Rect2(Vector2(pcx - phw - 41.0, lot_b.y - 40.0), Vector2(30.0, 80.0)))                                         # the rotunda plaza
	_instance("stadium", Transform3D(Basis(), Vector3(lot_b.x, y0 + 0.04, lot_b.y)))   # paving clear of the ground (no z-fight)
	# collision: the outer wall of the oval, the rotunda drum, the light towers, the scoreboard legs
	var cx : float = lot_b.x + float(meta.get("cx", -114.0))
	var cz : float = lot_b.y - float(meta.get("cy", 0.0))
	var hl : float = float(meta.get("hl", 98.0))
	var hw : float = float(meta.get("hw", 72.0))
	var body := _body()
	var pts : Array = []
	var s := hl - hw
	for t in 17:
		var a := PI + PI * t / 16.0
		pts.append(Vector2(cx + cos(a) * hw, cz + s - sin(a) * hw))
	for t in 17:
		var a := PI * t / 16.0
		pts.append(Vector2(cx + cos(a) * hw, cz - s - sin(a) * hw))
	for i in pts.size():
		var a : Vector2 = pts[i]
		var b : Vector2 = pts[(i + 1) % pts.size()]
		var m := (a + b) * 0.5
		_solid(body, Vector3(m.x, y0 + 8.0, m.y), Vector3(0.8, 20.0, a.distance_to(b) + 0.6), atan2(b.x - a.x, b.y - a.y))
	var drum := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 15.6; cyl.height = 30.0
	drum.shape = cyl
	drum.position = Vector3(cx - hw - 6.0, y0 + 15.0, cz)
	body.add_child(drum)
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			_solid(body, Vector3(cx + sx * (hw + 6.0), y0 + 20.0, cz - sy * (hl - hw * 0.6)), Vector3(1.4, 40.0, 1.4), 0.0)
	for x in [cx - 10.0, cx + 10.0]:
		_solid(body, Vector3(x, y0 + 12.0, cz + hl + 3.0), Vector3(1.2, 24.0, 1.2), 0.0)
	data["boxes"].append({"tag": "", "c": [cx, y0 + 8.0, cz], "half": [hw, 8.0, hl], "yaw": 0.0})
	for k in d["pois"]:
		var pp : Dictionary = d["pois"][k]
		var pos := v2(pp["pos"])
		var out := v2(pp["out"])
		data["boxes"].append({"tag": k, "c": [cx, y0 + 8.0, cz], "half": [hw, 8.0, hl], "yaw": 0.0})
		poi[k] = {"pos": Vector3(pos.x, _ground(pos), pos.y), "out": Vector3(out.x, 0, out.y)}

# ── CAMPUS pocket features: fields, a faculty lot + the Student Union dock, a farm + farmers' market, courts ──
static func _tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func lot_texture() -> ImageTexture:
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for y in 128:
		for x in 128:
			var g := 0.13 + rng.randf() * 0.04
			img.set_pixel(x, y, Color(g, g, g * 1.05))
	for x in 128:
		for t in 3:
			img.set_pixel(x, 2 + t, Color(0.9, 0.9, 0.85))
	for k in 5:
		var cx : int = k * 26
		for y in range(5, 50):
			img.set_pixel(cx, y, Color(0.9, 0.9, 0.85))
			img.set_pixel(cx + 1, y, Color(0.9, 0.9, 0.85))
	return _tex(img)

static func stripe_texture(a: Color, b: Color, line: Color, lines: bool) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var c : Color = a if (y / 16) % 2 == 0 else b
			if lines and (y == 0 or y == 1):
				c = line
			img.set_pixel(x, y, c)
	return _tex(img)

static func court_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var c := Color(0.20, 0.42, 0.62)
			if x < 2 or y < 2 or x == 32 or (y == 32 and x > 8 and x < 56):
				c = Color(0.95, 0.95, 0.95)
			img.set_pixel(x, y, c)
	return _tex(img)

const CAMPUS_SHED := {"Student Union Dock": ["su_dock", 4.0, 10.0, 16.0, 6.0], "Campus Farmers' Market": ["fm_market", 2.0, 9.0, 18.0, 6.5]}

func build_campus(d: Dictionary) -> void:
	area_name = "Campus"
	name = "CampusFeatures"
	_load_index()
	var lot_tex := lot_texture()
	for f in d["features"]:
		var poly := PackedVector2Array()
		for p in f["poly"]:
			poly.append(v2(p))
		match str(f["type"]):
			"fields":
				_drape(poly, _flat_mat(Color(1, 1, 1), stripe_texture(Color(0.26, 0.55, 0.22), Color(0.22, 0.50, 0.19), Color(0.95, 0.95, 0.95), true)), 0.05, 1.0 / 18.0)
			"lot":
				campus.paved.append(poly)
				_drape(poly, _flat_mat(Color(1, 1, 1), lot_tex), 0.08, 1.0 / 13.5)
			"farm":
				_drape(poly, _flat_mat(Color(1, 1, 1), stripe_texture(Color(0.42, 0.28, 0.16), Color(0.30, 0.48, 0.20), Color(0.42, 0.28, 0.16), false)), 0.05, 1.0 / 6.0)
			"courts":
				_drape(poly, _flat_mat(Color(1, 1, 1), court_texture()), 0.07, 1.0 / 24.0)
			_:
				pass                                         # left open on purpose (user: "leave some of the spaces open")
	var body := _body()
	for k in d["pois"]:
		var pp : Dictionary = d["pois"][k]
		var pos := v2(pp["pos"])
		var out := v2(pp["out"])
		var spec : Array = CAMPUS_SHED.get(k, ["", 3.0, 8.0, 10.0, 5.0])
		var front := pos - out * float(spec[1])
		# stand it on the lowest ground under its footprint (the campus slopes); it sinks rather than floats
		var side := Vector2(out.y, -out.x)
		var lo := INF
		for sx in [-0.5, 0.5]:
			for sd in [0.0, 1.0]:
				lo = minf(lo, _ground(front + side * float(spec[3]) * sx - out * float(spec[2]) * sd))
		if str(spec[0]) != "":
			var meta : Dictionary = _index.get(str(spec[0]), {})
			_instance(str(spec[0]), _place_xf(front, out, float(meta.get("front_y", 5.0)), lo))
		var cc := front - out * float(spec[2]) * 0.5
		_solid(body, Vector3(cc.x, lo + float(spec[4]) * 0.5, cc.y), Vector3(float(spec[3]), float(spec[4]), float(spec[2])), atan2(out.x, out.y))
		_record(k, cc, lo, float(spec[3]) * 0.5, float(spec[2]) * 0.5, float(spec[4]), out)
		poi[k] = {"pos": Vector3(pos.x, _ground(pos), pos.y), "out": Vector3(out.x, 0, out.y)}
