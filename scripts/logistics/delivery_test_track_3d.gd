# delivery_test_track_3d.gd — 3D driving-feel playground (Sega blue-sky look).
# Builds a bright lit ground, boundary + obstacle walls, and a jump ramp, spawns
# a DeliveryVan3D with a chase cam, and lets you hot-swap fleet / load / upgrades.
#
#   W/S throttle · A/D steer
#   1-7 swap vehicle   L cycle load   U cycle upgrade   R reset
# ─────────────────────────────────────────────────────────────────────────────
extends Node3D

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

const BRANDS := preload("res://scripts/data/beer_brand_database.gd")

var _van : DeliveryVan3D = null
var _load_mode : int = 3          # fallback load if nothing was packed
var _cargo_stack = null           # branded PalletStack currently loaded (or null)
var _loaded_pallets : Array = []  # pallets the player packed on the loading screen
var _pack_view = null             # the loading screen while it's open
var _brand_map : Dictionary = {}  # brand visuals from the loading screen
var _upgrade   : int = 0
var _vehicle_index : int = 0
var _start := Vector3(0, 1.0, 68)   # spawn on the straight pave road, facing down it (-Z)
var _start_yaw : float = 0.0                # heading at the spawn point (the handling pad stations set it)
var _pad : HandlingPad = null               # turning test area ([H])
var _hud : Label = null
var _cl : Array = []   # circuit centerline points (Vector2 x,z)
var _dr : Array = []   # heading (Vector2) at each centerline point

# drift bar widgets
var _bar_bg     : ColorRect = null
var _bar_green  : ColorRect = null
var _bar_marker : ColorRect = null
var _bar_lbl    : Label = null
const BAR_X : float = 460.0
const BAR_W : float = 360.0
const BAR_Y : float = 648.0
const BAR_RANGE : float = 60.0   # degrees across the bar

# dirt zone (centre + half-extents on the X/Z plane)
const DIRT_CENTER := Vector2(92.0, -88.0)   # SE offroad patch, clear of the circuit
const DIRT_HALF   := Vector2(22.0, 24.0)


var _paused : bool = false
var _pause_layer : CanvasLayer = null
var _resume_btn : Button = null
var _last_joy_btn : int = -1   # controller diagnostics: last pad button index seen


const PACKVIEW := preload("res://scripts/ui/pallet_stack_view.gd")

func _drive_smooth() -> bool:
	var gs = get_node_or_null("/root/GraphicsSettings")
	return gs == null or bool(gs.smooth_motion)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # so pause input still reaches us
	if _drive_smooth():
		get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		get_tree().physics_interpolation = true
	_open_packing()                           # load the truck BEFORE you can drive

func _exit_tree() -> void:
	if _drive_smooth():
		get_tree().physics_interpolation = false

## Step 1 — pack the pallet(s). Nothing to drive until the truck is loaded.
func _open_packing() -> void:
	_pack_view = PACKVIEW.new()
	_pack_view.vehicle_name = VDB.at(_vehicle_index).display_name   # per-car packing advice
	add_child(_pack_view)
	_pack_view.loaded_truck.connect(_on_truck_loaded)
	_pack_view.cancelled.connect(_on_pack_cancelled)

func _on_truck_loaded(pallets: Array) -> void:
	_loaded_pallets = pallets.duplicate()
	if _pack_view != null and is_instance_valid(_pack_view):
		_brand_map = _pack_view.brand_map()    # brand colors/logos for the cargo render
	_begin_drive()

func _on_pack_cancelled() -> void:
	_loaded_pallets = []          # backed out → drive empty (test convenience)
	_begin_drive()

## Step 2 — build the world and put the packed load on the van.
func _begin_drive() -> void:
	_build_environment()
	_build_track()
	_circuit_start = _start
	_build_drag_strip()
	_pad = HandlingPad.new()
	add_child(_pad)
	_build_speckle_samples()
	_build_hud()
	_build_pause_menu()
	_spawn_van()


# ── ground-speckle samples: 2 styles each of road / grass / dirt to compare ──
# Small scattered colour spots break up the flat surfaces so passing them reads as
# SPEED (motion reference) and adds texture. Each pad is baked into one cheap mesh.
const GRAVEL_PALETTE := [Color(0.52,0.50,0.46), Color(0.34,0.32,0.29), Color(0.60,0.58,0.54), Color(0.28,0.26,0.24)]
const ROAD_PALETTE   := [Color(0.12,0.12,0.14), Color(0.03,0.03,0.04), Color(0.17,0.17,0.19)]

func _build_speckle_samples() -> void:
	# GRAVEL lane (-X): loose crushed-stone, fine fleck — drive it to feel gravel
	_speckle_strip(Vector3(-15, 0.02, 15.0), 12.0, 150.0, "GRAVEL  (loose · drive it)",
		Color(0.44, 0.42, 0.38), GRAVEL_PALETTE, 6500, 0.05, 500)
	# ROAD lane (+X): BLACK asphalt, fine speckle for speed — full-speed road physics
	_speckle_strip(Vector3(15, 0.02, 15.0), 12.0, 150.0, "ROAD  (asphalt · fast)",
		Color(0.06, 0.06, 0.07), ROAD_PALETTE, 6000, 0.06, 700)

	# the remaining comparison pads
	var pads := [
		["GRASS · A  mixed blades",  Color(0.42, 0.55, 0.38),
			[Color(0.34,0.49,0.30), Color(0.52,0.64,0.44), Color(0.28,0.43,0.26)], 260, 0.16],
		["GRASS · B  wild/dry",      Color(0.42, 0.55, 0.38),
			[Color(0.34,0.49,0.30), Color(0.82,0.78,0.34), Color(0.56,0.46,0.28)], 130, 0.20],
		["DIRT · A  pebbles",        Color(0.45, 0.33, 0.20),
			[Color(0.53,0.41,0.27), Color(0.37,0.27,0.17), Color(0.62,0.60,0.55)], 250, 0.15],
		["DIRT · B  mud/sand",       Color(0.45, 0.33, 0.20),
			[Color(0.30,0.22,0.14), Color(0.73,0.63,0.43)], 110, 0.30],
	]
	var x0 := 12.0
	for i in pads.size():
		var p = pads[i]
		var center := Vector3(x0 + i * 14.0, 0.02, 100.0)
		_speckle_pad(center, p[0], p[1], p[2], p[3], p[4], i)


## A long, wide drivable strip with baked speckle — to feel a surface at speed.
func _speckle_strip(center: Vector3, w: float, length: float, label: String, base: Color, palette: Array, count: int, spot: float, seed_i: int) -> void:
	var strip := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.05, length)
	strip.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_texture = _speckle_texture(base, palette, 1400)   # ONE textured layer (no z-fight)
	bmat.uv1_scale = Vector3(w / 2.0, length / 2.0, 1.0)
	strip.material_override = bmat
	strip.position = center
	add_child(strip)
	var lbl := Label3D.new()
	lbl.text = label
	lbl.font_size = 40
	lbl.pixel_size = 0.012
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate = Color(0.95, 0.95, 1.0)
	lbl.outline_size = 8
	lbl.outline_modulate = Color(0, 0, 0, 0.8)
	lbl.position = center + Vector3(0, 1.6, length * 0.5 - 4.0)
	add_child(lbl)


func _speckle_pad(center: Vector3, label: String, base: Color, palette: Array, count: int, spot: float, seed_i: int) -> void:
	var pad := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(10, 0.04, 10)
	pad.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_texture = _speckle_texture(base, palette, 1400)
	bmat.uv1_scale = Vector3(5.0, 5.0, 1.0)
	pad.material_override = bmat
	pad.position = center
	add_child(pad)

	var lbl := Label3D.new()
	lbl.text = label
	lbl.font_size = 40
	lbl.pixel_size = 0.01
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate = Color(0.1, 0.1, 0.12)
	lbl.outline_size = 8
	lbl.outline_modulate = Color(1, 1, 1, 0.9)
	lbl.position = center + Vector3(0, 1.4, 0)
	add_child(lbl)

## Bake `count` small colour spots (from `palette`) over a w×d area into one mesh.
func _speckle_mesh(w: float, d: float, palette: Array, count: int, spot: float, seed_i: int) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + seed_i
	for i in count:
		var px := rng.randf_range(-w * 0.5, w * 0.5)
		var pz := rng.randf_range(-d * 0.5, d * 0.5)
		var col : Color = palette[rng.randi() % palette.size()]
		var s : float = spot * rng.randf_range(0.6, 1.5)
		var a := Vector3(px - s, 0, pz - s)
		var b := Vector3(px + s, 0, pz - s)
		var c := Vector3(px + s, 0, pz + s)
		var e := Vector3(px - s, 0, pz + s)
		for vtx in [a, b, c, a, c, e]:
			st.set_color(col)
			st.set_normal(Vector3.UP)
			st.add_vertex(vtx)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


# (controller bindings are applied globally by the InputSetup autoload)


# ── Sky, sun, ground ─────────────────────────────────────────────────────────

func _build_environment() -> void:
	var we = WorldEnvironment.new()
	var env = Environment.new()
	var sky = Sky.new()
	var sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.20, 0.50, 0.90)      # Sega blue
	sky_mat.sky_horizon_color = Color(0.75, 0.88, 0.98)
	sky_mat.ground_horizon_color = Color(0.75, 0.88, 0.98)
	sky_mat.ground_bottom_color = Color(0.55, 0.70, 0.60)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	we.environment = env
	add_child(we)

	var sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(40), 0)
	sun.light_energy = 1.2
	add_child(sun)


func _build_track() -> void:
	# ground (big)
	var ground = StaticBody3D.new()
	var gm = MeshInstance3D.new()
	var plane = BoxMesh.new()
	plane.size = Vector3(240, 1, 240)
	gm.mesh = plane
	var gmat = StandardMaterial3D.new()
	gmat.albedo_color = Color(0.42, 0.55, 0.38)   # sunlit grass-grey
	gm.material_override = gmat
	gm.position.y = -0.03   # drop the grass VISUAL 3 cm (collision stays at road level) so the
	                        # flat circuit ribbon has a clear depth gap and can't z-fight the ground
	ground.add_child(gm)
	var gcol = CollisionShape3D.new()
	var gbox = BoxShape3D.new()
	gbox.size = Vector3(240, 1, 240)
	gcol.shape = gbox
	ground.add_child(gcol)
	ground.position = Vector3(0, -0.5, 0)
	add_child(ground)

	# a paved strip for contrast (the "road" — right-hand traffic wrong-side test)
	var pave = MeshInstance3D.new()
	var pm = BoxMesh.new()
	pm.size = Vector3(16, 0.05, 150)
	pave.mesh = pm
	var pmat = StandardMaterial3D.new()
	pmat.albedo_texture = _speckle_texture(Color(0.06, 0.06, 0.07), ROAD_PALETTE, 1400)  # ONE textured layer
	pmat.uv1_scale = Vector3(16.0 / 4.0, 150.0 / 4.0, 1.0)
	pave.material_override = pmat
	pave.position = Vector3(0, 0.03, 0)
	add_child(pave)

	# ── OFFROAD DIRT PATCH (+X side): BUMPY noise terrain — mounds & dips the
	#    wheels ride over so you feel the car bouncing. on_dirt is set by ZONE. ──
	_build_dirt_terrain()

	# boundary walls (big)
	_wall(Vector3(0, 1.5, -118), Vector3(240, 3, 2))
	_wall(Vector3(0, 1.5, 118),  Vector3(240, 3, 2))
	_wall(Vector3(-118, 1.5, 0), Vector3(2, 3, 240))
	_wall(Vector3(118, 1.5, 0),  Vector3(2, 3, 240))

	# the closed asphalt circuit (restored) — a flat ribbon on the grass, alongside
	# the straight pave strip. Spawns you on the circuit start line.
	_build_circuit()

	# ── CURBS / BUMPS to test clearance (low = drive over, tall = blocked) ──
	# a row of rising curbs on the +X (right) lane, at z ~ 40 heading down
	_curb(Vector3(-100, 0.06, -40), Vector3(12, 0.12, 1.2))   # 12 cm — anything clears
	_curb(Vector3(-100, 0.11, -52), Vector3(12, 0.22, 1.2))   # 22 cm — most clear
	_curb(Vector3(-100, 0.16, -64), Vector3(12, 0.32, 1.2))   # 32 cm — only tall trucks
	_curb(Vector3(-100, 0.30, -76), Vector3(12, 0.60, 1.4))   # 60 cm — a wall, blocks all
	# a wide speed bump
	_curb(Vector3(-100, 0.08, -90), Vector3(16, 0.16, 3.0))


## A low obstacle: the car climbs it if it's under the vehicle's clearance,
## otherwise the raised body collider blocks it.
func _curb(pos: Vector3, size: Vector3, color := Color(0.6, 0.6, 0.62)) -> void:
	var body = StaticBody3D.new()
	var mesh = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	var mat = StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material_override = mat
	body.add_child(mesh)
	var col = CollisionShape3D.new()
	var shape = BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.position = pos
	add_child(body)

	# jump ramp — a shallow wedge whose NEAR (+Z, van-side) edge is buried at
	# ground level, rising toward -Z to a launch lip. 12 deg climbs easily
	# (floor_max_angle is 50). Driving off the top + the boost trigger = a jump.
	var ramp = StaticBody3D.new()
	var rmesh = MeshInstance3D.new()
	var rbox = BoxMesh.new()
	rbox.size = Vector3(10, 0.5, 10)
	rmesh.mesh = rbox
	var rmat = StandardMaterial3D.new()
	rmat.albedo_color = Color(0.55, 0.45, 0.22)
	rmesh.material_override = rmat
	ramp.add_child(rmesh)
	var rcol = CollisionShape3D.new()
	var rcbox = BoxShape3D.new()
	rcbox.size = Vector3(10, 0.5, 10)
	rcol.shape = rcbox
	ramp.add_child(rcol)
	# y=0.7 buries the near edge so the top surface emerges FROM the ground (no
	# step to smack into); the far lip ends up ~2 m high to launch off.
	ramp.position = Vector3(0, 0.7, -20)
	ramp.rotation = Vector3(deg_to_rad(12), 0, 0)   # +Z side buried, -Z side up
	add_child(ramp)

	# boost trigger at the top lip (~z -25, y 2)
	var area = Area3D.new()
	area.add_to_group("ramp")
	var acol = CollisionShape3D.new()
	var abox = BoxShape3D.new()
	abox.size = Vector3(10, 4, 4)
	acol.shape = abox
	area.add_child(acol)
	area.position = Vector3(0, 2.2, -25)
	add_child(area)
	area.body_entered.connect(_on_ramp)

	# HILL — two gentle 7-deg slopes meeting at a ridge (drive up one side, down
	# the other) to feel how grade saps/builds speed. Off on the -X side.
	# y=1.33 buries each leading edge so the surface emerges from the ground.
	_slope(Vector3(-32, 1.33, 15), Vector3(28, 1, 30), 7.0)    # up toward -Z
	_slope(Vector3(-32, 1.33, -15), Vector3(28, 1, 30), -7.0)  # down toward -Z


## A closed ASPHALT race circuit with a mix of corner types — no barriers, just
## pavement on the grass. Built from a smooth closed Catmull-Rom spline through
## hand-placed waypoints (tight clusters = hairpins, wide = sweepers).
func _build_circuit() -> void:
	var wp := [
		Vector2(-50, 78),   # main-straight start
		Vector2(-50, 8),    # main straight (long, down the west side)
		Vector2(-42, -35),  # gentle entry
		Vector2(-15, -58),  # sweeper
		Vector2(25, -55),   # short straight
		Vector2(48, -30),   # fast right
		Vector2(50, 5),
		Vector2(35, 20),    # hairpin in
		Vector2(52, 38),    # hairpin tip (tight U)
		Vector2(28, 45),    # hairpin out
		Vector2(5, 30),     # esses
		Vector2(-15, 52),   # esses
		Vector2(-38, 42),
		Vector2(-38, 68),   # sweep back to the straight
	]
	_cl = []; _dr = []
	var n := wp.size()
	var res := 10
	for i in range(n):
		var p0 : Vector2 = wp[(i - 1 + n) % n]
		var p1 : Vector2 = wp[i]
		var p2 : Vector2 = wp[(i + 1) % n]
		var p3 : Vector2 = wp[(i + 2) % n]
		for s in range(res):
			_cl.append(_catmull(p0, p1, p2, p3, float(s) / res))
	var m := _cl.size()
	for i in range(m):
		_dr.append((_cl[(i + 1) % m] - _cl[i]).normalized())
	_generate_track(11.0)   # wider road (was 8.5) — more room through the long bend
	_start = Vector3(_cl[0].x, 1.0, _cl[0].y)   # spawn on the start line

func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t \
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 \
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

## Min distance (x,z) from a point to the closed circuit centre-line polyline, so
## being anywhere on the ribbon (not just near a sample point) counts as road.
func _dist_to_circuit_xz(px: float, pz: float) -> float:
	var best : float = INF
	var m : int = _cl.size()
	for i in range(m):
		var a : Vector2 = _cl[i]
		var b : Vector2 = _cl[(i + 1) % m]
		var dx : float = b.x - a.x
		var dz : float = b.y - a.y
		var len2 : float = dx * dx + dz * dz
		var t : float = 0.0
		if len2 > 0.0001:
			t = clampf(((px - a.x) * dx + (pz - a.y) * dz) / len2, 0.0, 1.0)
		var cx : float = a.x + dx * t
		var cz : float = a.y + dz * t
		best = minf(best, (px - cx) * (px - cx) + (pz - cz) * (pz - cz))
	return sqrt(best)

## Lay the asphalt ribbon (closed) + white edge lines from the centerline.
func _generate_track(hw: float) -> void:
	var m := _cl.size()
	var L := []; var R := []
	for i in range(m):
		var pr := Vector2(-_dr[i].y, _dr[i].x)   # right perpendicular
		R.append(_cl[i] + pr * hw)
		L.append(_cl[i] - pr * hw)
	# cumulative distance along the loop → texture V (so the speckle tiles down the road)
	var dist := []
	dist.resize(m)
	dist[0] = 0.0
	for i in range(1, m):
		dist[i] = dist[i - 1] + _cl[i].distance_to(_cl[i - 1])
	var tile : float = 4.0                       # texture repeats every 4 m
	var u_r : float = (2.0 * hw) / tile
	# asphalt surface (closed loop) — ONE textured mesh, no hovering speckle layer
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(m):
		var j := (i + 1) % m
		var vi : float = dist[i] / tile
		var vj : float = (dist[i] + _cl[i].distance_to(_cl[j])) / tile
		var l0 := Vector3(L[i].x, 0.05, L[i].y)
		var r0 := Vector3(R[i].x, 0.05, R[i].y)
		var l1 := Vector3(L[j].x, 0.05, L[j].y)
		var r1 := Vector3(R[j].x, 0.05, R[j].y)
		st.set_uv(Vector2(0.0, vi));  st.add_vertex(l0)
		st.set_uv(Vector2(u_r, vi));  st.add_vertex(r0)
		st.set_uv(Vector2(u_r, vj));  st.add_vertex(r1)
		st.set_uv(Vector2(0.0, vi));  st.add_vertex(l0)
		st.set_uv(Vector2(u_r, vj));  st.add_vertex(r1)
		st.set_uv(Vector2(0.0, vj));  st.add_vertex(l1)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _speckle_texture(Color(0.06, 0.06, 0.07), ROAD_PALETTE, 1400)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)
	# white edge lines (raised well clear of the road so they don't z-fight)
	_line_ribbon(L, 0.4, Color(0.95, 0.95, 0.95))
	_line_ribbon(R, 0.4, Color(0.95, 0.95, 0.95))

## A tileable asphalt/ground texture: a base colour flecked with small palette spots.
## Baked once into an image so surfaces need only ONE material — no z-fighting overlays.
func _speckle_texture(base: Color, palette: Array, count: int, cell: int = 2, size: int = 256) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	img.fill(base)
	var rng := RandomNumberGenerator.new()
	rng.seed = 700 + int(base.r * 500.0) + int(base.g * 130.0) + int(base.b * 970.0) + count
	for i in count:
		var col : Color = palette[rng.randi() % palette.size()]
		var x := rng.randi() % size
		var y := rng.randi() % size
		var cs : int = cell + (rng.randi() % 2)
		for dx in cs:
			for dy in cs:
				img.set_pixel((x + dx) % size, (y + dy) % size, col)   # wrap → tileable
	return ImageTexture.create_from_image(img)

## A thin flat ribbon centred on a loop of points (edge/centre lines).
func _line_ribbon(pts: Array, halfw: float, color: Color) -> void:
	var m := pts.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(m):
		var j := (i + 1) % m
		var dir : Vector2 = (pts[j] - pts[i]).normalized()
		var pr := Vector2(-dir.y, dir.x) * halfw
		var a0 := Vector3(pts[i].x + pr.x, 0.08, pts[i].y + pr.y)
		var b0 := Vector3(pts[i].x - pr.x, 0.08, pts[i].y - pr.y)
		var a1 := Vector3(pts[j].x + pr.x, 0.08, pts[j].y + pr.y)
		var b1 := Vector3(pts[j].x - pr.x, 0.08, pts[j].y - pr.y)
		st.add_vertex(b0); st.add_vertex(a0); st.add_vertex(a1)
		st.add_vertex(b0); st.add_vertex(a1); st.add_vertex(b1)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	add_child(mi)


## Build the dirt as an undulating heightmap: small mounds and dips all over, so
## the raycast suspension bounces the car around. Collision (HeightMapShape3D)
## for the wheels + a matching visual mesh. Edges taper to flat so you can drive
## on/off it seamlessly, and all heights stay >= 0 (above the flat ground).
func _build_dirt_terrain() -> void:
	var w : int = int(DIRT_HALF.x * 2.0)      # points in X (1 m spacing)
	var d : int = int(DIRT_HALF.y * 2.0)      # points in Z
	var n1 := FastNoiseLite.new()
	n1.seed = 1337; n1.frequency = 0.14
	var n2 := FastNoiseLite.new()
	n2.seed = 99; n2.frequency = 0.42
	var margin : float = 8.0                   # edge taper width
	var heights := PackedFloat32Array()
	heights.resize(w * d)
	for z in range(d):
		for x in range(w):
			# taper to 0 near the patch edges
			var ex : float = clampf(minf(x, w - 1 - x) / margin, 0.0, 1.0)
			var ez : float = clampf(minf(z, d - 1 - z) / margin, 0.0, 1.0)
			var fall : float = ex * ez
			var bump : float = 0.15 + n1.get_noise_2d(x, z) * 0.15 + n2.get_noise_2d(x, z) * 0.05
			heights[z * w + x] = maxf(bump, 0.0) * fall

	# collision
	var shape := HeightMapShape3D.new()
	shape.map_width = w
	shape.map_depth = d
	shape.map_data = heights
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	body.position = Vector3(DIRT_CENTER.x, 0.0, DIRT_CENTER.y)
	add_child(body)

	# matching visual mesh
	var cx : float = (w - 1) / 2.0
	var cz : float = (d - 1) / 2.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in range(d - 1):
		for x in range(w - 1):
			var p00 := Vector3(x - cx,        heights[z * w + x],             z - cz)
			var p10 := Vector3(x + 1 - cx,    heights[z * w + x + 1],         z - cz)
			var p01 := Vector3(x - cx,        heights[(z + 1) * w + x],       z + 1 - cz)
			var p11 := Vector3(x + 1 - cx,    heights[(z + 1) * w + x + 1],   z + 1 - cz)
			st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.46, 0.34, 0.20)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.position = Vector3(DIRT_CENTER.x, 0.0, DIRT_CENTER.y)
	add_child(mi)


## A tilted static platform (a slope). Its low edge should be buried at ground.
func _slope(pos: Vector3, size: Vector3, x_deg: float) -> void:
	var body = StaticBody3D.new()
	var mesh = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.38, 0.50, 0.34)
	mesh.material_override = mat
	body.add_child(mesh)
	var col = CollisionShape3D.new()
	var shape = BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.position = pos
	body.rotation = Vector3(deg_to_rad(x_deg), 0, 0)
	add_child(body)


func _wall(pos: Vector3, size: Vector3) -> void:
	var body = StaticBody3D.new()
	body.collision_layer = 1 | 4          # bit3 = wall layer, for the near-miss sensor
	body.add_to_group("wall")
	var mesh = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.35, 0.30)
	mesh.material_override = mat
	body.add_child(mesh)
	var col = CollisionShape3D.new()
	var shape = BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.position = pos
	add_child(body)


func _on_ramp(b: Node) -> void:
	if b is DeliveryVan3D:
		b.launch(1.0)


# ── Van spawn / config ───────────────────────────────────────────────────────

func _spawn_van() -> void:
	if _van and is_instance_valid(_van):
		_van.queue_free()
	var vt = VDB.at(_vehicle_index)
	var dv = DeliveryVehicle.new(vt.display_name)
	dv.power_level = _upgrade
	dv.steer_level = _upgrade
	dv.brake_level = _upgrade
	_apply_load(dv)

	_van = DeliveryVan3D.new()
	_van.vehicle = dv
	_van.position = _start
	_van.rotation.y = _start_yaw
	_van.process_mode = Node.PROCESS_MODE_PAUSABLE   # freeze the van while paused
	add_child(_van)
	if _pad:
		_pad.set_van(_van)
		_pad.reset_station()
	if not _loaded_pallets.is_empty():
		# draw EVERY pallet the car actually took (a 2-pallet car carrying two puts them in its two spots)
		for i in mini(_loaded_pallets.size(), dv.slots()):
			_van.render_cargo(_loaded_pallets[i], _brand_map, i)
	elif _cargo_stack != null:
		_van.render_cargo(_cargo_stack, _brand_map)  # draw the beer brands on the bed


func _apply_load(dv: DeliveryVehicle) -> void:
	dv.pallets.clear()
	_cargo_stack = null
	# What the player packed on the loading screen wins over the test load modes.
	if not _loaded_pallets.is_empty():
		for p in _loaded_pallets:
			dv.add_pallet(p)                  # add_pallet() ignores extras past capacity
		_cargo_stack = _loaded_pallets[0]     # first pallet (all of them get drawn in _spawn_van)
		return
	match _load_mode:
		3:
			# BEER PALLET — a real packed PalletStack of the beer brands. It exposes
			# total_weight()/center_of_mass(), so the vehicle carries it directly.
			_cargo_stack = _build_beer_pallet()
			dv.add_pallet(_cargo_stack)
		1:
			var b = DeliveryLoad.new()
			b.place("keg_half_full", 0, 0, 0); b.place("keg_half_full", 6, 0, 0)
			b.place("keg_half_full", 0, 3, 0); b.place("keg_half_full", 6, 3, 0)
			dv.add_pallet(b)
		2:
			var l = DeliveryLoad.new()
			for layer in [0, 5]:
				for xx in [0, 2, 4, 6]:
					l.place("keg_half_full", xx, 0, layer)   # all on the y=0 side = lopsided AND genuinely heavy
			dv.add_pallet(l)
			if dv.slots() >= 2:
				var l2 = DeliveryLoad.new()
				for layer in [0, 5]:
					l2.place("keg_half_full", 0, 0, layer)
				dv.add_pallet(l2)
		_:
			pass


## A packed pallet of the beer brands: a can-case layer + a bottle-case layer,
## brands rotating per position, so the delivery hauls real branded cargo.
func _build_beer_pallet():
	var PS = load("res://scripts/logistics/pallet_stack.gd")
	var s = PS.new()
	var ids := []
	for b in BRANDS.all():
		ids.append(b.id)
	var n := 0
	for layer in 2:
		var cargo := "can_case_full" if layer == 0 else "bottle_case_full"
		for p in s.layer_pattern(cargo, layer):
			s.add_dropped(cargo, p["pos"], "up", p["rot"], ids[n % ids.size()])
			n += 1
	return s


# ── Input ────────────────────────────────────────────────────────────────────

func _unhandled_input(e: InputEvent) -> void:
	# controller diagnostics: remember the last pad button pressed
	if e is InputEventJoypadButton and e.pressed:
		_last_joy_btn = e.button_index
	# pause works on keyboard (Esc) AND controller (Start) — handle it first
	if e.is_action_pressed("pause"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if _paused:
		return
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	match e.keycode:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			_vehicle_index = clampi(e.keycode - KEY_1, 0, VDB.all_types().size() - 1)
			_spawn_van()
		KEY_0:                                                   # 0 = vehicle #10 (after 1-9)
			_vehicle_index = clampi(9, 0, VDB.all_types().size() - 1)
			_spawn_van()
		KEY_V:                                                   # V = next vehicle (reaches #11+; "-"/"=" are the camera)
			_vehicle_index = (_vehicle_index + 1) % VDB.all_types().size()
			_spawn_van()
		KEY_L:
			_load_mode = (_load_mode + 1) % 4
			_spawn_van()
		KEY_U:
			_upgrade = (_upgrade + 1) % (VDB.MAX_UPGRADE + 1)
			_spawn_van()
		KEY_H:
			_cycle_pad()
		KEY_T:
			_toggle_drag()
		KEY_R:
			if _van:
				_van.position = _start
				if _pad: _pad.reset_station()
				_van.velocity = Vector3.ZERO
				_van.rotation = Vector3(0.0, _start_yaw, 0.0)


# ── PAUSE MENU ────────────────────────────────────────────────────────────────

func _build_pause_menu() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 10
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS   # works while the tree is paused
	_pause_layer.visible = false
	add_child(_pause_layer)

	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	_pause_layer.add_child(dim)

	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.anchor_left = 0.5
	box.anchor_top = 0.5
	box.anchor_right = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -140
	box.offset_top = -120
	box.offset_right = 140
	_pause_layer.add_child(box)

	var title = Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	box.add_child(title)

	_resume_btn = _menu_button("Resume", box)
	_resume_btn.pressed.connect(_toggle_pause)
	_menu_button("📷  Camera  (K)", box).pressed.connect(func():
		_toggle_pause()
		if PhotoCamera3D.car_available(get_tree()):
			PhotoCamera3D.open_car(get_tree()))
	_menu_button("Reset Car", box).pressed.connect(func():
		_reset_car()
		_toggle_pause())
	_menu_button("Custom Gauges", box).pressed.connect(func(): _open_gauge_style(box))
	_menu_button("Restart Scene", box).pressed.connect(func():
		get_tree().paused = false
		get_tree().reload_current_scene())
	# other driving TEST ZONES
	_menu_button("Drive: Bluffside College", box).pressed.connect(func():
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/heights_campus.tscn"))
	_menu_button("Drive: New Heights", box).pressed.connect(func():
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/new_heights.tscn"))
	_menu_button("Drive: The New Heights 2.0 Remake", box).pressed.connect(func():
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/heights2.tscn"))
	_menu_button("Drive: Crystal Oasis", box).pressed.connect(func():
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/crystal_oasis.tscn"))
	_menu_button("Exit to Parking Lot", box).pressed.connect(_exit_to_outside)

	var hint = Label.new()
	hint.text = "Start / Esc to resume   ·   A / Enter to select"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.modulate = Color(0.8, 0.8, 0.8)
	box.add_child(hint)


func _menu_button(text: String, parent: Node) -> Button:
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(260, 44)
	b.add_theme_font_size_override("font_size", 20)
	parent.add_child(b)
	return b


func _toggle_pause() -> void:
	_paused = not _paused
	get_tree().paused = _paused
	_pause_layer.visible = _paused
	if _paused and _resume_btn:
		_resume_btn.grab_focus()


## Leave the driving scene and return to the homestead parking lot on foot.
func _exit_to_outside() -> void:
	get_tree().paused = false
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.has_method("go_to"):
		pm.go_to("res://scenes/outside.tscn", Vector2(1750, 1180))
	else:
		get_tree().change_scene_to_file("res://scenes/outside.tscn")


func _reset_car() -> void:
	if _van:
		_van.position = _start
		_van.velocity = Vector3.ZERO
		_van.rotation = Vector3(0.0, _start_yaw, 0.0)
		if _pad: _pad.reset_station()
		_van.boost = 0.0


# ── HUD ──────────────────────────────────────────────────────────────────────

func _build_hud() -> void:
	var layer = CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 15)
	_hud.add_theme_color_override("font_color", Color.WHITE)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(_hud)

	# ── DRIFT BAR: current slide angle (marker) vs the ideal green zone ──
	_bar_bg = ColorRect.new()
	_bar_bg.color = Color(0, 0, 0, 0.55)
	_bar_bg.position = Vector2(BAR_X - 4, BAR_Y - 4)
	_bar_bg.size = Vector2(BAR_W + 8, 30)
	layer.add_child(_bar_bg)

	_bar_green = ColorRect.new()      # the sweet-spot zone (moves with speed/turn)
	_bar_green.color = Color(0.2, 0.85, 0.3, 0.6)
	_bar_green.position = Vector2(BAR_X, BAR_Y)
	_bar_green.size = Vector2(60, 22)
	layer.add_child(_bar_green)

	_bar_marker = ColorRect.new()     # where the back of the car actually is
	_bar_marker.color = Color.WHITE
	_bar_marker.position = Vector2(BAR_X, BAR_Y - 4)
	_bar_marker.size = Vector2(6, 30)
	layer.add_child(_bar_marker)

	_bar_lbl = Label.new()
	_bar_lbl.position = Vector2(BAR_X, BAR_Y - 26)
	_bar_lbl.add_theme_font_size_override("font_size", 14)
	_bar_lbl.add_theme_color_override("font_color", Color.WHITE)
	_bar_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	_bar_lbl.add_theme_constant_override("outline_size", 4)
	_bar_lbl.text = "DRIFT ANGLE"
	layer.add_child(_bar_lbl)

	# ── DRAG STRIP timing board (top right, only near the strip) ──
	_drag_lbl = Label.new()
	_drag_lbl.position = Vector2(860, 12)
	_drag_lbl.add_theme_font_size_override("font_size", 16)
	_drag_lbl.add_theme_color_override("font_color", Color(1.0, 0.95, 0.6))
	_drag_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	_drag_lbl.add_theme_constant_override("outline_size", 4)
	_drag_lbl.visible = false
	layer.add_child(_drag_lbl)


func _process(_delta: float) -> void:
	if _van == null or not is_instance_valid(_van) or _van.vehicle == null:
		return

	# wrong-side detection (right-hand traffic): on the paved strip (|x|<8),
	# moving, but on the left relative to travel direction = wrong side = boost.
	var vz : float = _van.velocity.z
	var px : float = _van.position.x
	var on_road : bool = absf(px) < 8.0
	var ws : bool = on_road and ((vz < -1.0 and px < -0.6) or (vz > 1.0 and px > 0.6))
	_van.wrong_side_active = ws

	var vz2 : float = _van.position.z
	# ROAD = the straight pave strip (x≈0) + the sample ROAD lane (+X); loose GRAVEL lane (-X)
	var in_pave : bool = absf(px) < 8.0 and absf(vz2) < 75.0
	var in_road : bool = absf(px - 15.0) < 6.0 and absf(vz2 - 15.0) < 75.0
	var in_gravel : bool = absf(px + 15.0) < 6.0 and absf(vz2 - 15.0) < 75.0
	# the restored circuit ribbon (half-width 8.5) also counts as full-speed asphalt
	var in_circuit : bool = not _cl.is_empty() and _dist_to_circuit_xz(px, vz2) < 11.5
	# dirt is a zone (flush surface, no collider) — set the van's flag by position
	_van.on_dirt = absf(px - DIRT_CENTER.x) < DIRT_HALF.x and absf(_van.position.z - DIRT_CENTER.y) < DIRT_HALF.y

	var in_drag : bool = _in_drag_zone(px, vz2)
	var in_pad : bool = _pad != null and _pad.in_zone(px, vz2)
	if not _paused:
		_drag_update(_delta)
		if _pad:
			_pad.update(_delta)

	if in_pave or in_road or in_circuit or in_drag or in_pad:   # asphalt = full-speed road
		_van.on_grass = false
		_van.on_dirt = false
	elif in_gravel:                            # gravel lane = loose (reuse dirt feel)
		_van.on_dirt = true
		_van.on_grass = false
	else:                                      # everywhere else off the roads = grass (slow)
		_van.on_grass = not _van.on_dirt

	var v = _van.vehicle.spec()
	var h = _van.vehicle.final_handling()
	var load_names = ["EMPTY", "BALANCED", "HEAVY LOPSIDED", "BEER PALLET"]
	var mph = Vector3(_van.velocity.x, 0, _van.velocity.z).length() * 2.23694

	# boost meter bar + live style flags
	var filled : int = int(round(_van.boost * 12.0))
	var bar : String = "█".repeat(filled) + "░".repeat(12 - filled)
	var flags : Array = []
	if _van.drifting: flags.append("DRIFT")
	if _van.near_missing: flags.append("NEAR MISS")
	if ws: flags.append("WRONG SIDE")
	if _van.on_dirt: flags.append("DIRT")
	if _van.on_grass: flags.append("OFF-TRACK")
	if _van.spill_flash > 0.0:
		flags.append("LOAD SPILLED!")
	elif _van.tip_risk > DeliveryVan3D.TIP_LIGHT_AT:
		flags.append("TIPPING %d%%" % int(_van.tip_risk * 100.0))
	var flag_str : String = ("  >> " + "  ".join(flags)) if not flags.is_empty() else ""

	# controller diagnostics
	var pads : Array = Input.get_connected_joypads()
	var pad_str : String
	if pads.is_empty():
		pad_str = "PAD: none detected (plug in / press a button)"
	else:
		pad_str = "PAD: %s   last button = %s" % [Input.get_joy_name(pads[0]),
			(str(_last_joy_btn) if _last_joy_btn >= 0 else "-")]

	_hud.text = "%s   [%s %s]\nLoad: %s   Upgrade: L%d\nSPEED: %.0f mph  (top %.0f, 0-60 %.1fs)\nBOOST %s %d%%%s\nLAST LANDING: %s\n%s\n%s\n\n[1-9,0] or [V] vehicle  [-/=] or D-pad camera  [L] load  [U] upgrade  [R] reset  [T] drag strip  [H] handling pad\nRT/W gas  LT/S brake  stick/A,D steer  A/SPACE handbrake  START/Esc pause\nAIR: stick/A,D spin" % [
		v.display_name, v.drivetrain, v.pallet_mount,
		load_names[_load_mode], _upgrade, mph,
		h["top_mph"], h["zero_to_sixty"],
		bar, int(_van.boost * 100.0), flag_str,
		(("%s  %s" % [_van.last_air_result, ", ".join(_van.last_air_tricks)]) if _van.last_air_result != "" else "-"),
		_van.vehicle.handling_summary() + "\nCG %.2f m (bed %.2f m) · stability %.2f · tip %d%% · lat %.0f m/s²" % [
			h.get("cg_m", 0.0), h.get("bed_m", 0.0), h.get("ssf", 0.0), int(_van.tip_risk * 100.0), _van.lat_accel], pad_str]

	# ── drift bar: only visible while actually drifting ──
	var show_bar : bool = _van.drifting
	_bar_bg.visible = show_bar
	_bar_green.visible = show_bar
	_bar_marker.visible = show_bar
	_bar_lbl.visible = show_bar
	if not show_bar:
		return

	var lo : float = clampf((_van.target_slip_deg - _van.slip_tol_deg) / BAR_RANGE, 0.0, 1.0)
	var hi : float = clampf((_van.target_slip_deg + _van.slip_tol_deg) / BAR_RANGE, 0.0, 1.0)
	_bar_green.position = Vector2(BAR_X + lo * BAR_W, BAR_Y)
	_bar_green.size = Vector2(maxf((hi - lo) * BAR_W, 4.0), 22)
	var m : float = clampf(_van.slip_deg / BAR_RANGE, 0.0, 1.0)
	_bar_marker.position = Vector2(BAR_X + m * BAR_W - 3.0, BAR_Y - 4)
	if _van.in_sweet_spot:
		_bar_green.color = Color(0.3, 1.0, 0.4, 0.95)
		_bar_marker.color = Color(1.0, 0.95, 0.2)
		_bar_lbl.text = "PERFECT DRIFT!"
	else:
		_bar_green.color = Color(0.2, 0.75, 0.3, 0.55)
		_bar_marker.color = Color.WHITE
		_bar_lbl.text = "DRIFT ANGLE  (line up the marker with green)"


# ── DRAG STRIP: 1/4 mile (1320 ft) straight, marked every 10 ft ──────────────
# Sits OFF the arena's east side (its own ground). Runs toward -Z like the spawn
# heading. [T] teleports between the circuit and the strip. Stop the car behind
# the start line to STAGE; the clock starts the moment you roll. Splits at
# 60/330/660/1000/1320 ft + 0-60 / 0-100 mph. Braking is timed any time you hit
# the brake above ~5 mph: distance + time to a stop, and 60-0 ft when it applies.
const FT : float = 0.3048
const DRAG_X : float = 175.0                 # strip centre-line x
const DRAG_Z0 : float = 330.0                # start line z (distance runs toward -Z)
const DRAG_FT : float = 1320.0               # 1/4 mile
const DRAG_HW : float = 8.0                  # asphalt half-width (16 m wide)
const DRAG_STAGE_M : float = 40.0            # paved staging area behind the line
const DRAG_SHUTDOWN_M : float = 320.0        # braking run-off past the finish
const DRAG_SPLITS := [60.0, 330.0, 660.0, 1000.0, 1320.0]
var _on_drag : bool = false
var _circuit_start := Vector3.ZERO
var _drag_lbl : Label = null
var _drag_state : int = 0                    # 0 idle, 1 staged, 2 running, 3 finished
var _drag_t : float = 0.0
var _drag_prev_d : float = 0.0
var _drag_prev_v : float = 0.0
var _drag_d0 : float = 0.0                   # front-bumper distance at launch
var _drag_split_t : Dictionary = {}          # ft -> seconds
var _drag_split_v : Dictionary = {}          # ft -> mph at that mark
var _drag_t60 : float = -1.0
var _drag_t100 : float = -1.0
var _brk_on : bool = false
var _brk_p0 := Vector3.ZERO                  # where braking began
var _brk_v0 : float = 0.0
var _brk_t : float = 0.0
var _brk_p60 := Vector3.INF                  # where speed passed down through 60 mph
var _brk_result : String = "-"

func _drag_end_z() -> float:
	return DRAG_Z0 - DRAG_FT * FT - DRAG_SHUTDOWN_M

func _drag_spawn() -> Vector3:
	return Vector3(DRAG_X, 1.0, DRAG_Z0 + 3.2)   # front bumper just behind the start line, facing -Z

func _in_drag_zone(px: float, pz: float) -> bool:
	return absf(px - DRAG_X) < DRAG_HW + 1.0 and pz < DRAG_Z0 + DRAG_STAGE_M and pz > _drag_end_z()

func _build_drag_strip() -> void:
	var z_top : float = DRAG_Z0 + DRAG_STAGE_M + 10.0
	var z_bot : float = _drag_end_z() - 30.0
	var len_z : float = z_top - z_bot
	var mid_z : float = (z_top + z_bot) * 0.5
	# its own grass ground (collision top at y=0, like the arena)
	var ground = StaticBody3D.new()
	var gm = MeshInstance3D.new()
	var gb = BoxMesh.new()
	gb.size = Vector3(90, 1, len_z)
	gm.mesh = gb
	var gmat = StandardMaterial3D.new()
	gmat.albedo_color = Color(0.42, 0.55, 0.38)
	gm.material_override = gmat
	gm.position.y = -0.03
	ground.add_child(gm)
	var gcol = CollisionShape3D.new()
	var gshape = BoxShape3D.new()
	gshape.size = Vector3(90, 1, len_z)
	gcol.shape = gshape
	ground.add_child(gcol)
	ground.position = Vector3(DRAG_X, -0.5, mid_z)
	add_child(ground)

	# asphalt (ONE textured mesh, visual only — the ground box is the drive surface)
	var a_top : float = DRAG_Z0 + DRAG_STAGE_M
	var a_bot : float = _drag_end_z()
	var a_len : float = a_top - a_bot
	var pave = MeshInstance3D.new()
	var pm = BoxMesh.new()
	pm.size = Vector3(DRAG_HW * 2.0, 0.05, a_len)
	pave.mesh = pm
	var pmat = StandardMaterial3D.new()
	pmat.albedo_texture = _speckle_texture(Color(0.06, 0.06, 0.07), ROAD_PALETTE, 1400)
	pmat.uv1_scale = Vector3(DRAG_HW * 2.0 / 4.0, a_len / 4.0, 1.0)
	pave.material_override = pmat
	pave.position = Vector3(DRAG_X, 0.005, (a_top + a_bot) * 0.5)
	add_child(pave)

	# ── markings: every 10 ft a tick, every 50 ft a full white line, every 100 ft yellow + number ──
	var white := SurfaceTool.new()
	white.begin(Mesh.PRIMITIVE_TRIANGLES)
	var yellow := SurfaceTool.new()
	yellow.begin(Mesh.PRIMITIVE_TRIANGLES)
	var green := SurfaceTool.new()
	green.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grey := SurfaceTool.new()
	grey.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw : float = DRAG_HW - 0.3
	var ft : int = 0
	while ft <= int(DRAG_FT):
		var z : float = DRAG_Z0 - float(ft) * FT
		if ft == 0:
			_drag_quad(green, z, 0.25, hw)                    # START line
		elif ft == int(DRAG_FT):
			pass                                              # finish = checker below
		elif ft % 100 == 0:
			_drag_quad(yellow, z, 0.15, hw)
		elif ft % 50 == 0:
			_drag_quad(white, z, 0.09, hw)
		else:
			_drag_quad(white, z, 0.04, hw * 0.55)             # 10 ft tick, centre of the lane
		if ft % 100 == 0 and ft > 0 and ft < int(DRAG_FT):
			_drag_text("%d" % ft, Vector3(DRAG_X, 0.07, z + 1.1), 0.035, Color(1, 0.85, 0.2))
			_drag_sign("%d ft" % ft, z)
		ft += 10
	# key timing marks get a side sign even when not on a 100
	_drag_sign("60 ft", DRAG_Z0 - 60.0 * FT)
	_drag_sign("330 ft", DRAG_Z0 - 330.0 * FT)
	_drag_sign("1/8 MILE  660 ft", DRAG_Z0 - 660.0 * FT)
	_drag_sign("START", DRAG_Z0)
	_drag_text("START", Vector3(DRAG_X, 0.07, DRAG_Z0 + 1.6), 0.05, Color(0.3, 1.0, 0.4))
	# FINISH: 2-row checker band across the strip + big text
	var fz : float = DRAG_Z0 - DRAG_FT * FT
	var sq : float = 1.0
	var cx : float = -hw
	var col_i : int = 0
	while cx < hw - 0.01:
		var w : float = minf(sq, hw - cx)
		for row in 2:
			if (col_i + row) % 2 == 0:
				var zc : float = fz + (0.5 - float(row)) * sq
				_drag_rect(white, DRAG_X + cx, DRAG_X + cx + w, zc - sq * 0.5, zc + sq * 0.5)
		cx += sq
		col_i += 1
	_drag_text("FINISH  1/4 MILE", Vector3(DRAG_X, 0.07, fz + 2.6), 0.05, Color.WHITE)
	_drag_sign("FINISH 1320 ft", fz)
	# shutdown area: grey line every 50 ft past the finish (braking reference)
	ft = 50
	while float(ft) * FT < DRAG_SHUTDOWN_M - 2.0:
		var z2 : float = fz - float(ft) * FT
		_drag_quad(grey, z2, 0.06 if ft % 100 != 0 else 0.12, hw)
		if ft % 100 == 0:
			_drag_text("+%d" % ft, Vector3(DRAG_X, 0.07, z2 + 1.0), 0.03, Color(0.7, 0.7, 0.72))
		ft += 50
	# solid edge lines the whole length
	_drag_rect(white, DRAG_X - DRAG_HW + 0.1, DRAG_X - DRAG_HW + 0.3, a_bot, a_top)
	_drag_rect(white, DRAG_X + DRAG_HW - 0.3, DRAG_X + DRAG_HW - 0.1, a_bot, a_top)
	_drag_commit(white, Color(0.95, 0.95, 0.95))
	_drag_commit(yellow, Color(1.0, 0.82, 0.15))
	_drag_commit(green, Color(0.25, 0.95, 0.35))
	_drag_commit(grey, Color(0.55, 0.55, 0.58))

	# low concrete walls down both sides + a sand trap and end wall after the shutdown
	var wall_len : float = a_len + 20.0
	var wall_z : float = (a_top + a_bot) * 0.5 - 10.0
	_wall(Vector3(DRAG_X - DRAG_HW - 3.0, 0.5, wall_z), Vector3(0.6, 1.0, wall_len))
	_wall(Vector3(DRAG_X + DRAG_HW + 3.0, 0.5, wall_z), Vector3(0.6, 1.0, wall_len))
	var sand = MeshInstance3D.new()
	var sb = BoxMesh.new()
	sb.size = Vector3(DRAG_HW * 2.0 + 5.4, 0.04, 18.0)
	sand.mesh = sb
	var smat = StandardMaterial3D.new()
	smat.albedo_color = Color(0.82, 0.70, 0.45)
	sand.material_override = smat
	sand.position = Vector3(DRAG_X, 0.01, a_bot - 9.0)
	add_child(sand)
	_wall(Vector3(DRAG_X, 1.0, a_bot - 19.0), Vector3(DRAG_HW * 2.0 + 6.6, 2.0, 1.0))

## A full-width line across the strip at z (half-depth d along the strip).
func _drag_quad(st: SurfaceTool, z: float, d: float, hw: float) -> void:
	_drag_rect(st, DRAG_X - hw, DRAG_X + hw, z - d, z + d)

func _drag_rect(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float) -> void:
	var y : float = 0.06
	st.add_vertex(Vector3(x0, y, z0))
	st.add_vertex(Vector3(x1, y, z0))
	st.add_vertex(Vector3(x1, y, z1))
	st.add_vertex(Vector3(x0, y, z0))
	st.add_vertex(Vector3(x1, y, z1))
	st.add_vertex(Vector3(x0, y, z1))

func _drag_commit(st: SurfaceTool, color: Color) -> void:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	add_child(mi)

## Big painted number lying flat on the asphalt, readable while driving toward -Z.
func _drag_text(text: String, pos: Vector3, px: float, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = px
	l.font_size = 64
	l.modulate = color
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.rotation = Vector3(-PI * 0.5, 0, 0)
	l.position = pos
	add_child(l)

## Roadside distance board (both sides) — always faces the camera.
func _drag_sign(text: String, z: float) -> void:
	for side in [-1.0, 1.0]:
		var sx : float = DRAG_X + float(side) * (DRAG_HW + 5.0)
		var l := Label3D.new()
		l.text = text
		l.pixel_size = 0.03
		l.font_size = 48
		l.outline_size = 12
		l.modulate = Color(1, 1, 1)
		l.outline_modulate = Color(0, 0, 0)
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		l.position = Vector3(sx, 2.6, z)
		add_child(l)
		var post := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.12, 2.0, 0.12)
		post.mesh = pb
		post.position = Vector3(sx, 1.0, z)
		add_child(post)

## [H] cycles the handling-pad stations: skidpad → slalom → lane change → hairpin → back to the circuit.
func _cycle_pad() -> void:
	if _pad == null:
		return
	_on_drag = false
	_pad.select((_pad.station + 1) % HandlingPad.NAMES.size())
	if _pad.station == 0:
		_start = _circuit_start
		_start_yaw = 0.0
	else:
		var sp : Dictionary = _pad.spawn_for(_pad.station)
		_start = sp["pos"]
		_start_yaw = sp["yaw"]
	_reset_car()

func _toggle_drag() -> void:
	_on_drag = not _on_drag
	_start_yaw = 0.0
	if _pad:
		_pad.station = 0
	_start = _drag_spawn() if _on_drag else _circuit_start
	_drag_state = 0
	_brk_on = false
	_reset_car()

func _drag_reset_run() -> void:
	_drag_t = 0.0
	_drag_split_t = {}
	_drag_split_v = {}
	_drag_t60 = -1.0
	_drag_t100 = -1.0

## Per-frame drag timing + brake-distance measurement (interpolates the exact
## crossing moment between frames so splits aren't frame-quantised).
func _drag_update(delta: float) -> void:
	var p : Vector3 = _van.position
	var v : float = Vector3(_van.velocity.x, 0, _van.velocity.z).length()
	# FRONT BUMPER metres past the start line (like a real staging beam)
	var d : float = DRAG_Z0 - p.z + VDB.at(_vehicle_index).length_m * 0.5
	var in_zone : bool = _in_drag_zone(p.x, p.z)
	if not in_zone:
		_drag_state = 0
	elif _drag_state != 2 and v < 0.3 and d <= 0.3 and d > -3.0:
		if _drag_state != 1:
			_drag_reset_run()
		_drag_state = 1                                 # staged: waiting at the line
	elif _drag_state == 1 and v >= 0.3:
		_drag_state = 2                                 # launch — clock starts on the first roll
		_drag_t = 0.0
		_drag_prev_d = d
		_drag_prev_v = 0.0
		_drag_d0 = d
	elif _drag_state == 2:
		var mph0 : float = _drag_prev_v * 2.23694
		var mph1 : float = v * 2.23694
		if _drag_t60 < 0.0 and mph0 < 60.0 and mph1 >= 60.0:
			_drag_t60 = _drag_t + delta * (60.0 - mph0) / maxf(mph1 - mph0, 0.0001)
		if _drag_t100 < 0.0 and mph0 < 100.0 and mph1 >= 100.0:
			_drag_t100 = _drag_t + delta * (100.0 - mph0) / maxf(mph1 - mph0, 0.0001)
		for sft in DRAG_SPLITS:
			var sm : float = float(sft) * FT
			if not _drag_split_t.has(sft) and _drag_prev_d < sm and d >= sm:
				var k : float = (sm - _drag_prev_d) / maxf(d - _drag_prev_d, 0.0001)
				_drag_split_t[sft] = _drag_t + delta * k
				_drag_split_v[sft] = lerpf(mph0, mph1, k)
		_drag_t += delta
		_drag_prev_d = d
		_drag_prev_v = v
		if _drag_split_t.has(DRAG_FT):
			_drag_state = 3
		elif d < _drag_d0 - 1.0:
			_drag_state = 0                             # backed up — abort the run

	# ── braking: works anywhere, but it's what the shutdown area is for ──
	var axis : float = Input.get_axis("brake", "gas")
	var mph : float = v * 2.23694
	if not _brk_on:
		if axis < -0.05 and v > 2.2 and _van.velocity.dot(-_van.global_transform.basis.z) > 0.0:
			_brk_on = true
			_brk_p0 = p
			_brk_v0 = v
			_brk_t = 0.0
			_brk_p60 = p if absf(mph - 60.0) < 1.0 else Vector3.INF
			_brk_result = "braking from %.0f mph..." % mph
	else:
		_brk_t += delta
		if _brk_p60 == Vector3.INF and mph <= 60.0 and _brk_v0 * 2.23694 > 60.0:
			_brk_p60 = p
		if axis > 0.05 or Input.is_action_pressed("handbrake"):
			_brk_on = false
			_brk_result = "(cancelled - gas/handbrake during the stop)"
		elif v < 0.3 or _van.velocity.dot(-_van.global_transform.basis.z) < 0.5:
			# stopped (forward speed ~1 mph — holding brake past here turns into reverse)
			_brk_on = false
			var dist_ft : float = Vector2(p.x - _brk_p0.x, p.z - _brk_p0.z).length() / FT
			_brk_result = "%.0f mph -> 0 in %.0f ft  (%.2f s)" % [_brk_v0 * 2.23694, dist_ft, _brk_t]
			if _brk_p60 != Vector3.INF:
				var d60 : float = Vector2(p.x - _brk_p60.x, p.z - _brk_p60.z).length() / FT
				_brk_result += "\n         60-0: %.0f ft" % d60

	# ── readout ──
	_drag_lbl.visible = _on_drag or in_zone
	if not _drag_lbl.visible:
		return
	var state_s : String = [("too far - back up behind the line" if d > 0.3 and d < 15.0 and v < 0.3 else "pull up to the START line and stop to stage"),
		"STAGED - launch when ready", "RUNNING", "FINISHED"][_drag_state]
	var lines : Array = ["DRAG STRIP  -  %s" % state_s,
		"distance: %.0f ft    speed: %.0f mph" % [d / FT, mph],
		("time: %.3f s" % _drag_t) if _drag_state >= 2 else "time: -"]
	for sft in DRAG_SPLITS:
		var nm : String = "1/4 mile" if sft == DRAG_FT else ("1/8 mile" if sft == 660.0 else "%d ft" % int(sft))
		if _drag_split_t.has(sft):
			lines.append("%-9s %6.3f s  @ %.1f mph" % [nm, _drag_split_t[sft], _drag_split_v[sft]])
		else:
			lines.append("%-9s    -" % nm)
	lines.append("0-60 mph  %s" % (("%.2f s" % _drag_t60) if _drag_t60 >= 0.0 else "-"))
	lines.append("0-100 mph %s" % (("%.2f s" % _drag_t100) if _drag_t100 >= 0.0 else "-"))
	lines.append("")
	lines.append("BRAKING: " + _brk_result)
	lines.append("[T] back to circuit   [R] back to the line")
	_drag_lbl.text = "\n".join(lines)

## NFSU2-style gauge customization (GaugeStylePanel) over the pause menu.
func _open_gauge_style(menu: Control) -> void:
	menu.visible = false
	var panel := GaugeStylePanel.new()
	_pause_layer.add_child(panel)
	panel.closed.connect(func():
		menu.visible = true
		if _resume_btn:
			_resume_btn.grab_focus())
