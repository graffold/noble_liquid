# crystal_oasis.gd — the first REAL driving district: a Monaco-style street circuit.
# Elevated loop (Country Club high → harbor at sea level), asphalt road with real
# collision so the van's raycast suspension climbs the grades and drops into the
# tunnel, a harbor water plane, placeholder POI blocks, and a LAP TIMER to dial the
# lap to ~2:30. Reuses the van, the packing gate, and the speed streaks.
extends Node3D

const PACKVIEW := preload("res://scripts/ui/pallet_stack_view.gd")
const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

# ── Circuit centre-line (metres): x = east(+), z = south(+, toward harbor), y = height.
# Country Club sits north (−z) and high; the harbor straight is south (+z) at sea level.
const WAYPOINTS : Array = [
	Vector3(-180, 0.0, 150),   # 0  start/finish — harbor straight, west end (sea level)
	Vector3(-40,  0.0, 156),   # 1  Moon Lit Path straight (along the water)
	Vector3(90,   0.0, 152),   # 2
	Vector3(165,  1.5, 132),   # 3  east end of the straight, begin climb
	Vector3(205,  4.5, 80),    # 4  Lakeview sweeper
	Vector3(210,  8.0, 20),    # 5
	Vector3(178,  11.0, -28),  # 6  climbing toward the Country Club
	Vector3(120,  13.5, -66),  # 7
	Vector3(52,   15.5, -98),  # 8  Country Club approach (high point)
	Vector3(-14,  16.0, -120), # 9  Country Club apex
	Vector3(-72,  15.0, -108), # 10 Turn 6 — the Hairpin (downhill switchback)
	Vector3(-44,  13.5, -66),  # 11 switchback exit
	Vector3(-96,  9.5, -18),   # 12 descend the west side
	Vector3(-150, 5.5, 34),    # 13
	Vector3(-214, 3.0, 80),    # 14 Fountain Run (southwest, tightening)
	Vector3(-232, 1.5, 122),   # 15
	Vector3(-206, 0.4, 150),   # 16 back onto the harbor straight
]
const SCALE_XZ : float = 1.4       # loop scale — tuned for a ~1 min test lap, tighter/less empty (Y unscaled)
const RES : int = 10               # catmull subdivisions per segment
const ROAD_HW : float = 7.0        # road half-width (14 m road)
const ROAD_PALETTE := [Color(0.12,0.12,0.14), Color(0.03,0.03,0.04), Color(0.17,0.17,0.19)]

# ── embankment (grass slopes that carry the road height down to the valley floor)
const EMB_MIN_H     : float = 0.06 # bridge even a small lift — a bare road-box face taller than the car's ride height (~0.26 m) would stop it
const EMB_STEEP_H   : float = 9.0  # road edges higher than this get a steep, unclimbable bank
const EMB_DRIVE_RUN : float = 2.3  # horizontal run per metre of drop on driveable banks (~23°)
const EMB_STEEP_RUN : float = 0.45 # horizontal run per metre of drop on cliffs (~66° — no climb)
const EMB_THICK     : float = 0.6  # slab thickness of each ramp box (thin = less up-poke of the top corner on a steep grade)
const GRASS_PALETTE := [Color(0.36,0.44,0.24), Color(0.30,0.40,0.20), Color(0.46,0.52,0.32)]

var _cl : Array = []               # Vector3 centre-line samples
var _dir : Array = []              # Vector2 heading (xz) at each sample
var _lap_len : float = 0.0
var _start := Vector3.ZERO
var _van = null
var _loaded_pallets : Array = []
var _pack_view = null
var _brand_map : Dictionary = {}

# lap timing
var _lap_running : bool = false
var _lap_t : float = 0.0
var _best : float = -1.0
var _prev_side : float = 0.0
var _sf_point : Vector2       # start/finish point (xz)
var _sf_normal : Vector2      # forward direction across the line
var _hud : Label = null


func _drive_smooth() -> bool:
	var gs = get_node_or_null("/root/GraphicsSettings")
	return gs == null or bool(gs.smooth_motion)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _drive_smooth():
		get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		get_tree().physics_interpolation = true
	_open_packing()

func _exit_tree() -> void:
	if _drive_smooth():
		get_tree().physics_interpolation = false

# ── Step 1: load the truck, then drive ───────────────────────────────────────
func _open_packing() -> void:
	_pack_view = PACKVIEW.new()
	_pack_view.vehicle_name = VDB.at(0).display_name   # the Velvet Bubble drives this circuit
	add_child(_pack_view)
	_pack_view.loaded_truck.connect(_on_truck_loaded)
	_pack_view.cancelled.connect(func(): _loaded_pallets = []; _begin_drive())

func _on_truck_loaded(pallets: Array) -> void:
	_loaded_pallets = pallets.duplicate()
	if _pack_view != null and is_instance_valid(_pack_view):
		_brand_map = _pack_view.brand_map()
	_begin_drive()

# ── Step 2: build the district ───────────────────────────────────────────────
func _begin_drive() -> void:
	_build_environment()
	_build_ground_and_water()
	_build_centerline()
	_build_road()
	_build_embankments()
	_build_tunnel()
	_build_pois()
	_build_hud()
	_spawn_van()


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.28, 0.52, 0.82)      # bright Riviera sky
	sm.sky_horizon_color = Color(0.78, 0.82, 0.80)
	sm.ground_horizon_color = Color(0.70, 0.72, 0.68)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52), deg_to_rad(38), 0)
	sun.light_energy = 1.15
	add_child(sun)


func _build_ground_and_water() -> void:
	# big grassy land with collision (layer 1) so going off-road lands on grass instead
	# of falling. Safe now that the road uses reliable BOX colliders — on elevated road
	# the wheel rays hit the road boxes (higher), and the far-below land never fights them.
	var land := StaticBody3D.new()
	land.collision_layer = 1
	land.collision_mask = 0
	var gm := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(1600, 2, 1600)                 # covers the scaled loop with margin
	gm.mesh = gb
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.60, 0.62, 0.50)      # sun-bleached Mediterranean scrub
	gm.material_override = gmat
	land.add_child(gm)
	var gc := CollisionShape3D.new()
	var gs := BoxShape3D.new()
	gs.size = Vector3(1600, 2, 1600)
	gc.shape = gs
	land.add_child(gc)
	land.position = Vector3(0, -1.0, 0)              # top at y=0 (sea level)
	add_child(land)

	# the harbor — a big translucent water plane just south of the harbor straight
	var water := MeshInstance3D.new()
	var wq := BoxMesh.new()
	wq.size = Vector3(900, 0.4, 380)
	water.mesh = wq
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.13, 0.42, 0.55, 0.82)
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.metallic = 0.3
	wmat.roughness = 0.15
	water.material_override = wmat
	water.position = Vector3(-20 * SCALE_XZ, -0.05, 330 * SCALE_XZ)   # south of the straight
	add_child(water)


# ── centre-line: catmull-rom through the waypoints (closed loop), 3D ─────────
func _build_centerline() -> void:
	_cl = []
	var n := WAYPOINTS.size()
	for i in n:
		var p0 : Vector3 = _sw(WAYPOINTS[(i - 1 + n) % n])
		var p1 : Vector3 = _sw(WAYPOINTS[i])
		var p2 : Vector3 = _sw(WAYPOINTS[(i + 1) % n])
		var p3 : Vector3 = _sw(WAYPOINTS[(i + 2) % n])
		for s in RES:
			_cl.append(_catmull(p0, p1, p2, p3, float(s) / RES))
	# headings + total length
	_dir = []
	_lap_len = 0.0
	var m := _cl.size()
	for i in m:
		var a : Vector3 = _cl[i]
		var b : Vector3 = _cl[(i + 1) % m]
		_dir.append(Vector2(b.x - a.x, b.z - a.z).normalized())
		_lap_len += a.distance_to(b)
	_start = _cl[0]
	_sf_point = Vector2(_cl[0].x, _cl[0].z)
	_sf_normal = _dir[0]
	print("[CrystalOasis] lap length = %.0f m  (~%.0f s at 24 m/s)" % [_lap_len, _lap_len / 24.0])

func _sw(v: Vector3) -> Vector3:              # scale x/z, keep y (height)
	return Vector3(v.x * SCALE_XZ, v.y, v.z * SCALE_XZ)

func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t \
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 \
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


# ── road ribbon: 3D asphalt mesh WITH collision (layer 1) so the van rides it ─
func _build_road() -> void:
	var m := _cl.size()
	var L := []
	var R := []
	for i in m:
		var pr = Vector2(-_dir[i].y, _dir[i].x)      # right perpendicular (xz)
		var c : Vector3 = _cl[i]
		L.append(Vector3(c.x - pr.x * ROAD_HW, c.y, c.z - pr.y * ROAD_HW))
		R.append(Vector3(c.x + pr.x * ROAD_HW, c.y, c.z + pr.y * ROAD_HW))
	# distance for texture V
	var dist := []
	dist.resize(m)
	dist[0] = 0.0
	for i in range(1, m):
		dist[i] = dist[i - 1] + _cl[i].distance_to(_cl[i - 1])
	var tile : float = 4.0
	var u_r : float = (2.0 * ROAD_HW) / tile
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in m:
		var j := (i + 1) % m
		var vi : float = dist[i] / tile
		var vj : float = (dist[i] + _cl[i].distance_to(_cl[j])) / tile
		var l0 : Vector3 = L[i]; var r0 : Vector3 = R[i]
		var l1 : Vector3 = L[j]; var r1 : Vector3 = R[j]
		st.set_uv(Vector2(0, vi));   st.add_vertex(l0)
		st.set_uv(Vector2(u_r, vi)); st.add_vertex(r0)
		st.set_uv(Vector2(u_r, vj)); st.add_vertex(r1)
		st.set_uv(Vector2(0, vi));   st.add_vertex(l0)
		st.set_uv(Vector2(u_r, vj)); st.add_vertex(r1)
		st.set_uv(Vector2(0, vj));   st.add_vertex(l1)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _speckle_texture(Color(0.06, 0.06, 0.07), ROAD_PALETTE, 1400)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)
	# collision: one thin oriented BOX per centre-line segment. A runtime trimesh
	# (ConcavePolygonShape / create_trimesh_collision) did NOT register as hittable
	# here — boxes are rock-solid for the wheel rays and the body.
	for i in m:
		var a : Vector3 = _cl[i]
		var b : Vector3 = _cl[(i + 1) % m]
		var seg : Vector3 = b - a
		var slen : float = seg.length()
		if slen < 0.05:
			continue
		var mid : Vector3 = (a + b) * 0.5
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(2.0 * ROAD_HW + 1.0, 0.5, slen + 1.5)   # a bit wider/longer to close joints
		cs.shape = bx
		body.add_child(cs)
		# orient the box so its length (local Z) runs along the segment, tilted to the grade
		var zf : Vector3 = seg.normalized()
		var xf : Vector3 = Vector3.UP.cross(zf).normalized()
		var yf : Vector3 = zf.cross(xf).normalized()
		var basis := Basis(xf, yf, zf)
		body.transform = Transform3D(basis, mid - Vector3(0, 0.25, 0))   # box top at road surface
		add_child(body)
	# red/white kerbs along both edges
	_kerb(L)
	_kerb(R)

func _kerb(edge: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m := edge.size()
	var flip := false
	for i in m:
		var j := (i + 1) % m
		var a : Vector3 = edge[i]
		var b : Vector3 = edge[j]
		var d := Vector2(b.x - a.x, b.z - a.z).normalized()
		var pr := Vector2(-d.y, d.x) * 0.5           # kerb width
		var col : Color = Color(0.85, 0.2, 0.18) if flip else Color(0.93, 0.93, 0.93)
		flip = not flip
		var a0 := a + Vector3(pr.x, 0.06, pr.y)
		var b0 := b + Vector3(pr.x, 0.06, pr.y)
		var a1 := a - Vector3(pr.x, -0.06, pr.y)
		var b1 := b - Vector3(pr.x, -0.06, pr.y)
		for vtx in [a1, a0, b0, a1, b0, b1]:
			st.set_color(col)
			st.set_normal(Vector3.UP)
			st.add_vertex(vtx)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)


# ── grass embankments: slope the ground from each road edge down to the valley ─
# The road climbs to ~16 m at the Country Club; without this the road floats over
# grass at sea level. Each road segment gets a tilted grass slab on both sides that
# carries its edge height down to y=0. Most are gentle enough to drive up; the high
# sections get steep banks the car can't climb (so the road reads as cut into a hill).
# Uses BOX colliders (a runtime trimesh doesn't register as hittable here).
func _build_embankments() -> void:
	var m := _cl.size()
	var grass_tex := _speckle_texture(Color(0.33, 0.41, 0.22), GRASS_PALETTE, 900)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_texture = grass_tex
	gmat.uv1_scale = Vector3(6, 6, 6)
	gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var _n_emb := 0
	var _h_lo := 1e9
	var _h_hi := -1e9
	for side in [-1.0, 1.0]:          # -1 = left of road, +1 = right
		for i in m:
			var a : Vector3 = _cl[i]
			var b : Vector3 = _cl[(i + 1) % m]
			var seg : Vector3 = b - a
			if seg.length() < 0.05:
				continue
			var h : float = (a.y + b.y) * 0.5
			if h < EMB_MIN_H:
				continue
			var steep : bool = h > EMB_STEEP_H
			var run : float = h * (EMB_STEEP_RUN if steep else EMB_DRIVE_RUN)
			# outward horizontal direction for this side
			var d2 := Vector2(seg.x, seg.z).normalized()
			var pr := Vector2(-d2.y, d2.x)              # right perpendicular (xz)
			var ow = pr * side                           # outward (plain = : side is an untyped loop var)
			# top (road edge) and bottom (valley floor) mid-points of the slope.
			# The bank top edge lands flush at the road-collision box's OUTER edge
			# (ROAD_HW + 0.5), tucked in 0.05 m so there's no vertical lip to catch on.
			var inner_mid : Vector3 = (a + b) * 0.5 + Vector3(ow.x, 0, ow.y) * (ROAD_HW + 0.45)
			var outer_mid : Vector3 = Vector3(inner_mid.x + ow.x * run, 0.0, inner_mid.z + ow.y * run)
			var slope_vec : Vector3 = outer_mid - inner_mid
			var slope_len : float = slope_vec.length()
			if slope_len < 0.05:
				continue
			var seg_len : float = a.distance_to(b)
			# orthonormal frame: Z along the segment, X down the slope, Y the surface normal
			var zf : Vector3 = seg.normalized()
			var xf : Vector3 = slope_vec.normalized()
			var yf : Vector3 = zf.cross(xf).normalized()
			if yf.y < 0.0:
				yf = -yf
			xf = yf.cross(zf).normalized()               # re-orthogonalize, keep Z exact
			var basis := Basis(xf, yf, zf)
			var slope_mid : Vector3 = (inner_mid + outer_mid) * 0.5
			# buffer ONLY the downhill end + the segment length — never extend up-slope
			# past the road edge, or the slab pokes above the road and blocks the climb.
			var out_buf : float = 0.8
			var sz := Vector3(slope_len + out_buf, EMB_THICK, seg_len + 1.2)
			var body := StaticBody3D.new()
			body.collision_layer = 1
			body.collision_mask = 0
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = sz
			cs.shape = bx
			body.add_child(cs)
			var mi := MeshInstance3D.new()
			var bmesh := BoxMesh.new()
			bmesh.size = sz
			mi.mesh = bmesh
			mi.material_override = gmat
			body.add_child(mi)
			# center shifted downhill by half the buffer so the inner (top) edge stays put
			var center : Vector3 = slope_mid + xf * (out_buf * 0.5) - yf * (EMB_THICK * 0.5)
			body.transform = Transform3D(basis, center)
			add_child(body)
			_n_emb += 1
			_h_lo = minf(_h_lo, h)
			_h_hi = maxf(_h_hi, h)
	print("[CrystalOasis] embankments = %d  (edge height %.2f..%.2f m)" % [_n_emb, _h_lo, _h_hi])


# ── the Turn 9 tunnel: a promenade deck slab spanning over a road stretch ────
func _build_tunnel() -> void:
	# cover the samples around the harbor-straight/roundabout area (index ~1..2)
	var i0 := int(RES * 1)
	var i1 := int(RES * 2)
	if i1 >= _cl.size():
		return
	var a : Vector3 = _cl[i0]
	var b : Vector3 = _cl[i1]
	var mid : Vector3 = (a + b) * 0.5
	var length : float = a.distance_to(b)
	var deck := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3((2.0 * ROAD_HW) + 6.0, 0.6, length)
	deck.mesh = bm
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.80, 0.78, 0.68)      # pale promenade stone
	deck.material_override = dmat
	deck.position = Vector3(mid.x, mid.y + 4.2, mid.z)   # ~4 m clearance over the road
	var ddir := Vector2(b.x - a.x, b.z - a.z).normalized()
	deck.rotation.y = atan2(ddir.x, ddir.y)
	add_child(deck)
	# a few columns
	for tt in [0.2, 0.5, 0.8]:
		var p : Vector3 = a.lerp(b, tt)
		for sx in [-(ROAD_HW + 1.5), (ROAD_HW + 1.5)]:
			var pr = Vector2(-ddir.y, ddir.x) * sx
			var colm := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.5; cyl.bottom_radius = 0.5; cyl.height = 4.2
			colm.mesh = cyl
			colm.material_override = dmat
			colm.position = Vector3(p.x + pr.x, p.y + 2.1, p.z + pr.y)
			add_child(colm)


# ── placeholder POIs (labelled blocks at their map positions) ────────────────
func _build_pois() -> void:
	var pois := [
		["Country Club",   Vector3(-14, 16.0, -150), Color(0.70,0.66,0.52)],
		["The Reserve",    Vector3(70,  15.0, -110), Color(0.55,0.48,0.42)],
		["Fine Dining",    Vector3(150, 12.0, -70),  Color(0.62,0.40,0.36)],
		["Lakeview Resort",Vector3(240, 6.0,  -10),  Color(0.72,0.70,0.66)],
		["Marina",         Vector3(60,  1.0,  195),  Color(0.60,0.66,0.70)],
		["The Fountain",   Vector3(-232,3.0,  118),  Color(0.66,0.68,0.72)],
		["Oasis Provisions",Vector3(-250,4.0, 40),   Color(0.58,0.55,0.45)],
		["The Vault",      Vector3(-190,6.0, -10),   Color(0.40,0.34,0.30)],
	]
	for p in pois:
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var h : float = 8.0
		bm.size = Vector3(14, h, 14)
		b.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = p[2]
		b.material_override = mat
		var pos : Vector3 = _sw(p[1])
		b.position = Vector3(pos.x, pos.y + h * 0.5, pos.z)
		add_child(b)
		var l := Label3D.new()
		l.text = p[0]
		l.font_size = 48
		l.pixel_size = 0.02
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.modulate = Color(0.1, 0.1, 0.12)
		l.outline_size = 8
		l.outline_modulate = Color(1, 1, 1, 0.9)
		l.position = Vector3(pos.x, pos.y + h + 2.5, pos.z)
		add_child(l)


func _speckle_texture(base: Color, palette: Array, count: int, cell: int = 2, size: int = 256) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	img.fill(base)
	var rng := RandomNumberGenerator.new()
	rng.seed = 700 + count
	for i in count:
		var col : Color = palette[rng.randi() % palette.size()]
		var x := rng.randi() % size
		var y := rng.randi() % size
		var cs : int = cell + (rng.randi() % 2)
		for dx in cs:
			for dy in cs:
				img.set_pixel((x + dx) % size, (y + dy) % size, col)
	return ImageTexture.create_from_image(img)


# ── van + HUD + lap timing ───────────────────────────────────────────────────
func _spawn_van() -> void:
	var vt = VDB.at(0)                                  # Velvet Bubble (was Chevalier '55 Camino)
	var dv = load("res://scripts/logistics/delivery_vehicle.gd").new(vt.display_name)
	_van = load("res://scripts/logistics/delivery_van_3d.gd").new()
	_van.vehicle = dv
	for p in _loaded_pallets:
		dv.add_pallet(p)                               # before the van builds, so a 2-pallet car lays out both spots
	_van.position = _start + Vector3(0, 1.5, 0)
	_van.rotation.y = atan2(-_sf_normal.x, -_sf_normal.y)   # face along the track
	_van.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_van)
	for i in mini(_loaded_pallets.size(), dv.slots()):
		_van.render_cargo(_loaded_pallets[i], _brand_map, i)

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(22, 18)
	_hud.add_theme_font_size_override("font_size", 20)
	layer.add_child(_hud)

func _process(delta: float) -> void:
	if _van == null or not is_instance_valid(_van):
		return
	# fell off the circuit → respawn at the start
	if _van.position.y < -20.0:
		_reset_van()
		return
	var px : float = _van.position.x
	var pz : float = _van.position.z
	# surface: distance to the road CENTRELINE SEGMENTS (not just points) so being
	# between samples on the road still counts as road
	var on_road : bool = _dist_to_track_xz(px, pz) < ROAD_HW + 2.0
	_van.on_grass = not on_road
	_van.on_dirt = false

	# lap timing: signed side of the start/finish line (crossing forward = new lap)
	var rel := Vector2(px - _sf_point.x, pz - _sf_point.y)
	var side : float = rel.dot(_sf_normal)
	var near : bool = rel.length() < ROAD_HW + 4.0
	if _lap_running:
		_lap_t += delta
	if near and _prev_side < 0.0 and side >= 0.0:      # crossed the line going forward
		if _lap_running:
			_best = _lap_t if _best < 0.0 else minf(_best, _lap_t)
		_lap_running = true
		_lap_t = 0.0
	_prev_side = side

	var mph : float = Vector3(_van.velocity.x, 0, _van.velocity.z).length() * 2.23694
	_hud.text = "CRYSTAL OASIS · Street Circuit\nLap %s   Best %s\n%.0f mph\n[R / Y] reset   START/Esc pause" % [
		_fmt(_lap_t if _lap_running else 0.0), (_fmt(_best) if _best >= 0.0 else "--:--"), mph]

	if Input.is_physical_key_pressed(KEY_R) or _pad_y_pressed():
		_reset_van()

func _pad_y_pressed() -> bool:
	for pad in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_Y):
			return true
	return false

func _reset_van() -> void:
	_van.position = _start + Vector3(0, 1.5, 0)
	_van.rotation = Vector3(0, atan2(-_sf_normal.x, -_sf_normal.y), 0)
	_van.velocity = Vector3.ZERO
	_lap_running = false
	_lap_t = 0.0

## Min distance (XZ) from a point to the closed centre-line polyline.
func _dist_to_track_xz(px: float, pz: float) -> float:
	var best : float = INF
	var m := _cl.size()
	for i in m:
		var a : Vector3 = _cl[i]
		var b : Vector3 = _cl[(i + 1) % m]
		var dx : float = b.x - a.x
		var dz : float = b.z - a.z
		var len2 : float = dx * dx + dz * dz
		var t : float = 0.0
		if len2 > 0.0001:
			t = clampf(((px - a.x) * dx + (pz - a.z) * dz) / len2, 0.0, 1.0)
		var cx : float = a.x + dx * t
		var cz : float = a.z + dz * t
		var d : float = (px - cx) * (px - cx) + (pz - cz) * (pz - cz)
		best = minf(best, d)
	return sqrt(best)

func _fmt(t: float) -> String:
	var mm := int(t) / 60
	var ss := int(t) % 60
	var cs := int((t - int(t)) * 100.0)
	return "%d:%02d.%02d" % [mm, ss, cs]
