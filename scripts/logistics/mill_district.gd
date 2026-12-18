extends Node3D
## The MILL DISTRICT (Brewery Row), north of Bluffside College — built in Blender by hb_district.py and exported by
## export_district_glb.py (one GLB per block + the streets, plus mill_district.json). heights_campus.gd instances
## this scene at the district's map position; it also runs on its own (open mill_district.tscn) for a quick look.
## Collision: one box per building (+ lamp poles), a 15 cm kerb slab per block, and a flat ground sheet under it all.

## also used for MAIN STREET (scenes/main_district.tscn sets data_path) — any district exported by export_district_glb.py
@export var data_path : String = "res://assets/heights_campus/mill/mill_district.json"
const GROUND_PAD : float = 60.0          # metres of ground sheet beyond the outermost block

@export var grass_material : Material = null    # the campus passes its own grass so the two grounds match
@export var build_ground : bool = true

var data : Dictionary = {}
var bbox : Rect2 = Rect2()               # x / z extent of the blocks, district-local metres
var poi : Dictionary = {}                # name -> {pos: Vector3 (local), out: Vector3}


func _ready() -> void:
	var f := FileAccess.open(data_path, FileAccess.READ)
	if f == null:
		push_error("[District] missing %s" % data_path)
		return
	data = JSON.parse_string(f.get_as_text())
	var b : Array = data["bbox"]
	bbox = Rect2(Vector2(b[0], b[1]), Vector2(float(b[2]) - float(b[0]), float(b[3]) - float(b[1])))
	for k in data["poi"]:
		var p : Dictionary = data["poi"][k]
		poi[k] = {"pos": Vector3(p["pos"][0], p["pos"][1], p["pos"][2]), "out": Vector3(p["out"][0], p["out"][1], p["out"][2])}
	_build_models()
	_build_collision()
	if build_ground:
		_build_ground()
	print("[district " + name + "] %d model files, %d buildings with collision, %d POIs" % [data["files"].size(), data["boxes"].size(), poi.size()])


func _build_models() -> void:
	for e in data["files"]:
		var res = load(str(e["glb"]))
		if res == null:
			push_warning("[MillDistrict] missing %s (import the project once)" % e["glb"])
			continue
		var inst : Node3D = res.instantiate()
		inst.name = "Mill_" + str(e["group"])
		add_child(inst)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			_lod(mi as MeshInstance3D)
			_masonry(mi as MeshInstance3D)


## perf (2026-10-09, user: lag at top speed): small detail (signs, lettering, glass streaks, lamps, patio props) is
## only drawn near the car and never casts shadows; the buildings themselves draw out to the fog.
func _lod(mi: MeshInstance3D) -> void:
	var nm := str(mi.name)
	var small := false
	for k in ["Signs", "Glass", "GlassShine", "Lamps", "Patio", "Towers"]:
		if nm.ends_with(k): small = true
	if small:
		mi.visibility_range_end = 220.0
		mi.visibility_range_end_margin = 20.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif nm.ends_with("Trim"):
		mi.visibility_range_end = 420.0
		mi.visibility_range_end_margin = 30.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	else:
		mi.visibility_range_end = 900.0


# ── masonry: glTF can't carry Blender's procedural brick, so every brick / block surface gets a generated brick
# texture (running bond, per-brick colour variation, light mortar, bumped joints), mapped in WORLD space with
# triplanar so it runs true on every wall at any angle without UVs. One material per source colour, cached.
const MASONRY := {        # material-name prefix -> [unit width m, course height m, mortar fraction, mortar colour, variation]
	"hb_brick_white": [0.38, 0.17, 0.10, Color(0.56, 0.55, 0.52), 0.05],
	"hb_brick": [0.38, 0.17, 0.12, Color(0.74, 0.71, 0.64), 0.16],
	"hb_ghost_bg": [0.38, 0.17, 0.12, Color(0.20, 0.22, 0.20), 0.12],
	"hb_wall_cream": [0.50, 0.25, 0.07, Color(0.58, 0.57, 0.54), 0.06],
	"hb_paint_sage": [0.38, 0.17, 0.10, Color(0.24, 0.30, 0.22), 0.04],         # Main Street: painted brick
	"hb_paint_cream2": [0.38, 0.17, 0.10, Color(0.62, 0.56, 0.44), 0.04],
	"hb_limestone2": [1.25, 0.52, 0.03, Color(0.42, 0.36, 0.26), 0.07],         # dressed limestone blocks
	"hb_terracotta": [0.90, 0.45, 0.03, Color(0.55, 0.47, 0.35), 0.05],
}
var _mason_cache : Dictionary = {}

func _masonry(mi: MeshInstance3D) -> void:
	if "nomasonry" in OS.get_cmdline_user_args():
		return
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var src = mi.mesh.surface_get_material(i)
		if src == null or not (src is StandardMaterial3D):
			continue
		var nm : String = str(src.resource_name)
		var key := ""
		for p in MASONRY:
			if nm.begins_with(p) and p.length() > key.length():
				key = p
		if key == "":
			continue
		var ck : String = nm
		if not _mason_cache.has(ck):
			_mason_cache[ck] = _brick_material((src as StandardMaterial3D).albedo_color, MASONRY[key], nm.hash())
		mi.set_surface_override_material(i, _mason_cache[ck])

func _brick_material(base: Color, spec: Array, seed_: int) -> StandardMaterial3D:
	var uw : float = spec[0]; var ch : float = spec[1]; var mf : float = spec[2]
	var mortar : Color = spec[3]; var vari : float = spec[4]
	var cols := 4; var rows := 8                         # one tile = 4 units x 8 courses
	var W := 512; var H := 512
	var bw : float = float(W) / cols; var bh : float = float(H) / rows
	var mpx : int = maxi(2, int(round(bh * mf)))
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	var hgt := Image.create(W, H, false, Image.FORMAT_L8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var tone := {}
	for r in rows:
		for c in cols + 1:
			var t := 1.0 + rng.randf_range(-vari, vari)
			var warm := rng.randf_range(-vari, vari) * 0.6
			tone[Vector2i(c, r)] = Color(base.r * t * (1.0 + warm), base.g * t, base.b * t * (1.0 - warm))
	for y in H:
		var r : int = int(y / bh)
		var yy : float = fmod(float(y), bh)
		var off : float = bw * 0.5 if r % 2 == 1 else 0.0
		for x in W:
			var xs : float = fposmod(float(x) - off, float(W))
			var c : int = int(xs / bw)
			var xx : float = fmod(xs, bw)
			var in_mortar : bool = yy < mpx or xx < mpx
			var grain : float = rng.randf_range(-0.05, 0.05)
			if in_mortar:
				img.set_pixel(x, y, Color(mortar.r + grain, mortar.g + grain, mortar.b + grain))
				hgt.set_pixel(x, y, Color(0.15, 0.15, 0.15))
			else:
				var bc : Color = tone[Vector2i(c, r)]
				# soft bevel: the brick face darkens a little toward its lower / right edges
				var edge : float = clampf(minf(bw - xx, bh - yy) / 6.0, 0.0, 1.0)
				var k : float = (0.9 + 0.1 * edge) * (1.0 + grain)
				img.set_pixel(x, y, Color(bc.r * k, bc.g * k, bc.b * k))
				hgt.set_pixel(x, y, Color(0.6 + 0.4 * edge, 0.6 + 0.4 * edge, 0.6 + 0.4 * edge))
	img.generate_mipmaps()
	hgt.convert(Image.FORMAT_RGBA8)
	hgt.bump_map_to_normal_map(4.0)
	hgt.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(hgt)
	m.normal_scale = 1.0
	m.roughness = 1.0
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(1.0 / (uw * cols), 1.0 / (ch * rows), 1.0 / (uw * cols))
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "MillCollision"
	body.collision_layer = 1 | 4                    # 4 = "wall" (near-miss boost bubble), like the campus walls
	body.collision_mask = 0
	body.add_to_group("wall")
	add_child(body)
	for bx in data["boxes"]:
		var h : Array = bx["half"]
		var c : Array = bx["c"]
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(float(h[0]) * 2.0, float(h[1]) * 2.0, float(h[2]) * 2.0)
		cs.shape = shape
		cs.transform = Transform3D(Basis(Vector3.UP, float(bx["yaw"])), Vector3(c[0], c[1], c[2]))
		body.add_child(cs)
	# kerbs: each block's sidewalk slab as a convex prism (the car mounts it like a curb)
	var kerb := StaticBody3D.new()
	kerb.name = "MillKerbs"
	kerb.collision_layer = 1
	kerb.collision_mask = 0
	add_child(kerb)
	var sh : float = float(data["slab_height"])
	for k in data["slabs"]:
		var pts := PackedVector3Array()
		for p in data["slabs"][k]:
			pts.append(Vector3(p[0], 0.0, p[1]))
			pts.append(Vector3(p[0], sh, p[1]))
		var cs := CollisionShape3D.new()
		var shape := ConvexPolygonShape3D.new()
		shape.points = pts
		cs.shape = shape
		kerb.add_child(cs)


func _build_ground() -> void:
	var r := bbox.grow(GROUND_PAD)
	var mi := MeshInstance3D.new()
	mi.name = "MillGround"
	var pm := PlaneMesh.new()
	pm.size = r.size
	mi.mesh = pm
	mi.position = Vector3(r.get_center().x, -0.02, r.get_center().y)     # just under the campus terrain where they overlap
	var mat : Material = grass_material
	if mat == null:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.33, 0.41, 0.22)
		mat = sm
	mi.material_override = mat
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "MillGroundBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(r.size.x, 1.0, r.size.y)
	cs.shape = shape
	cs.position = Vector3(r.get_center().x, -0.52, r.get_center().y)
	body.add_child(cs)
	add_child(body)


## world-space spot on the street in front of a POI (for spawns / delivery markers)
func poi_curb(name: String, out_m: float = 6.0) -> Vector3:
	if not poi.has(name):
		return Vector3.INF
	var p : Dictionary = poi[name]
	return to_global(p["pos"] + p["out"] * out_m)
