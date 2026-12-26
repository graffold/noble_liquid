# heights_campus.gd — DRIVING TEST ZONE: Bluffside College (The Heights), the campus only.
# Built at runtime from the campus map export (data/campus/heights_campus_drive.json, from the college-town map
# generator): the campus HILL as a HeightMapShape terrain you drive on, the ring road + campus loop/paths as asphalt
# draped over it, and the FINAL Blender buildings (assets/heights_campus/*.glb, placed by their exported map
# transforms) sitting on flattened pads, with wall colliders round their footprints. Same van, chase cam and
# drift/boost brain as the other test zones; [1-9] swaps vehicles, [R] resets, START/Esc pauses (menu can jump to the
# other test zones or back to the parking lot).
extends Node3D

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")
const DATA_PATH := "res://data/campus/heights_campus_drive.json"
const MODEL_DIR := "res://assets/heights_campus/"
const M_PER_UNIT : float = 3.0          # map units -> metres
const HEIGHT_SCALE : float = 2.2        # map height units -> metres (the campus hill rises ~22 m)
const ROAD_HW := {"main": 7.0, "major": 7.0, "minor": 4.5, "street": 5.5, "ring": 6.0}   # street / ring: the 2026-11 re-layout (a road may also carry its own "hw")
const ROAD_LIFT : float = 0.06          # default ribbon lift above the terrain; the Road Visibility Bot tunes it (TUNING_PATH)
## Road / ground z-fight tuning, written by the Road Visibility Bot (tools/road_vis_bot.gd) — 2026-11-01
const TUNING_PATH := "res://data/campus/road_render_tuning.json"
var road_lift : float = ROAD_LIFT       # road ribbons + plan drapes above the terrain
var decal_lift : float = 0.0            # the street districts + re-layout areas (lots, plazas) lifted off the ground sheets
var ground_drop : float = 0.01          # the flat ground sheets outside the terrain sit this far below 0
var cam_near : float = 0.05             # the chase camera's near / far clip (depth precision!)
var cam_far : float = 4000.0
const ROAD_STRIP : float = 1.0          # road mesh grid spacing (along and across), metres
const ROAD_HUG : float = 0.55           # each road vertex sits on the highest ground within this radius
const WALL_H : float = 14.0
const BUILT := {
	"University Hall": "university_hall", "History Hall": "history_hall", "Library": "library",
	"Science Center": "science_center", "Student Union": "student_union", "Arts & Humanities": "arts_humanities",
	"West Residence Hall": "west_residence_hall", "North Residence Hall": "north_residence_hall",
	"South Residence Hall": "south_residence_hall", "Dining Commons": "dining_commons",
	"Theatre & Music Hall": "theatre_music_hall", "Chapel": "chapel",
	"Engineering & Labs": "engineering_labs", "Observatory": "observatory", "Fieldhouse": "fieldhouse",
	"Admissions": "welcome_center",
	"Lakeside Boathouse Café": "boathouse_cafe",
	"Central Quad": "central_quad",
}
# modelled hills that are BUILT UP on the site (the pad is the ground the hill stands on), not dug into the slope
const POND_LEVEL : float = -1.6        # map height of the campus pond's surface (college.js POND_LEVEL)
const POND_C := Vector2(611.0, 325.0)  # the pond, map units
const POND_KEEP := ["Lakeside Boathouse Café"]   # buildings whose pads must not fill the pond (their docks stand in it)
const RAISED_HILLS := ["observatory"]
const ROAD_PALETTE := [Color(0.12,0.12,0.14), Color(0.03,0.03,0.04), Color(0.17,0.17,0.19)]
const PATH_PALETTE := [Color(0.30,0.29,0.28), Color(0.20,0.19,0.19), Color(0.38,0.37,0.35)]
const GRASS_PALETTE := [Color(0.36,0.44,0.24), Color(0.30,0.40,0.20), Color(0.46,0.52,0.32)]

var _data : Dictionary = {}
var _grass_mat : Material = null          # the terrain's grass (the Mill District's ground sheet reuses it)
var mill : Node3D = null                     # the Mill District (scenes/mill_district.tscn), north of campus
var main_st : Node3D = null                  # Main Street (scenes/main_district.tscn), south of campus
@export var with_mill : bool = true
## physics runs at a fixed 60 Hz; whenever a frame takes a little longer the car would jump two physics steps at once
## (the "janky at top speed" judder). Physics interpolation draws the car + chase camera smoothly between steps.
@export var smooth_motion : bool = true
var _cx : float = 0.0
var _cy : float = 0.0
var _x0 : float = 0.0
var _y0 : float = 0.0
var _step : float = 2.0
var _n : int = 0
var _H := PackedFloat32Array()          # terrain heights (metres) on the map grid, after building pads
var _segs : Array = []                  # [Vector2 a, Vector2 b, float hw] in world xz — for the on-road test
var _seg_grid : Dictionary = {}         # Vector2i cell -> Array of seg indices (20 m cells) so the test stays cheap
const SEG_CELL : float = 20.0
var _start := Vector3.ZERO
var _start_yaw : float = 0.0
var _van = null
var _vehicle_index : int = 0
var _hud : Label = null
var _paused : bool = false
var _pause_layer : CanvasLayer = null
var _resume_btn : Button = null
## the 2026-11 re-layout (user-approved): Union Hill, the stadium, campus pocket features, new roads, the tight edge
const PLAN_PATH := "res://data/campus/heights_plan.json"
var _plan : Dictionary = {}
var plan_areas : Array = []                  # heights_plan_area.gd nodes (the delivery driver treats them as districts)


func _exit_tree() -> void:
	if smooth_motion:
		get_tree().physics_interpolation = false       # only this zone opts in

func _sync_smooth_setting() -> void:
	var gs = get_node_or_null("/root/GraphicsSettings")
	if gs != null:
		smooth_motion = bool(gs.smooth_motion)

func _ready() -> void:
	_sync_smooth_setting()
	if smooth_motion:
		get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		get_tree().physics_interpolation = true
	get_tree().paused = false                        # a drive never starts paused (a menu left open on the way in would freeze the car)
	process_mode = Node.PROCESS_MODE_ALWAYS          # pause input still reaches us
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("[HeightsCampus] missing %s" % DATA_PATH)
		return
	_data = JSON.parse_string(f.get_as_text())
	_cx = _data["centre"][0]
	_cy = _data["centre"][1]
	var hg : Dictionary = _data["height_grid"]
	_x0 = hg["x0"]; _y0 = hg["y0"]; _step = hg["step"]; _n = int(hg["n"])
	_H.resize(_n * _n)
	var rows : Array = hg["h"]
	for j in _n:
		var row : Array = rows[j]
		for i in _n:
			_H[j * _n + i] = float(row[i]) * HEIGHT_SCALE
	_load_tuning()
	_load_plan()
	_drop_stubs()
	_connect_dead_ends()
	_build_environment()
	_flatten_pads()
	_grade_roads()
	_build_terrain()
	_build_pond()
	_build_roads()
	_index_segments()
	_build_buildings()
	_build_keepout()
	_wall_prepare()
	if not skip_dressing:                           # tests can drive the bare terrain
		_build_groves()
		_build_path_dressing()
	_build_campus_wall()
	if with_mill:
		mill = _build_district("res://scenes/mill_district.tscn", "res://assets/heights_campus/mill/mill_district.json")
		main_st = _build_district("res://scenes/main_district.tscn", "res://assets/heights_campus/main/main_district.json")
		_build_plan_areas()
		_apply_decal_lift()
	_build_bounds()
	if not skip_dressing:
		_build_empty_fill()
	_split_multimeshes()
	_build_hud()
	_build_pause_menu()
	# deliveries: start in the car you last delivered in
	var dr0 = get_node_or_null("/root/DeliveryRoutes")
	if dr0 and dr0.get("van_vehicle") != null:
		_vehicle_index = clampi(int(dr0.van_vehicle), 0, VDB.all_types().size() - 1)
	_spawn_van()
	_start_delivery_route()
	warm_up()

## Today's loaded delivery stops in The Heights → stop markers at the venues' curbs
## (DeliveryRouteDriver). Nothing loaded = a plain drive.
func _start_delivery_route() -> void:
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr == null or not dr.has_method("drivable_stops") or dr.drivable_stops("the_heights").is_empty():
		return
	var rd = load("res://scripts/logistics/delivery_route_driver.gd").new()
	rd.name = "DeliveryRoute"
	rd.campus = self
	add_child(rd)


# ── coordinates ──────────────────────────────────────────────────────────────
func _w(mx: float, my: float) -> Vector2:          # map units -> world xz (metres, campus centre at the origin)
	return Vector2((mx - _cx) * M_PER_UNIT, (my - _cy) * M_PER_UNIT)

func _hmap(mx: float, my: float) -> float:         # bilinear terrain height at a map point (metres)
	var fx : float = clampf((mx - _x0) / _step, 0.0, _n - 1.001)
	var fy : float = clampf((my - _y0) / _step, 0.0, _n - 1.001)
	var i : int = int(fx)
	var j : int = int(fy)
	var tx : float = fx - i
	var ty : float = fy - j
	# HeightMapShape3D splits every cell on the (1,0)-(0,1) diagonal — use the SAME triangles (not bilinear),
	# so roads, spawns and the visible grass sit exactly on the surface the wheels ride on
	var h00 : float = _H[j * _n + i]
	var h10 : float = _H[j * _n + i + 1]
	var h01 : float = _H[(j + 1) * _n + i]
	var h11 : float = _H[(j + 1) * _n + i + 1]
	if tx + ty <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * ty
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - ty)

func _hworld(wx: float, wz: float) -> float:
	return _hmap(wx / M_PER_UNIT + _cx, wz / M_PER_UNIT + _cy)


# ── environment ──────────────────────────────────────────────────────────────
func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.30, 0.50, 0.80)
	sm.sky_horizon_color = Color(0.82, 0.80, 0.74)
	sm.ground_horizon_color = Color(0.62, 0.64, 0.52)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.78, 0.80, 0.80)
	env.fog_density = 0.00035
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48), deg_to_rad(32), 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0                # perf: shadows only near the car (default 100 m x 4 splits of everything)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)


# ── building footprints (map polygons) + flattened pads ──────────────────────
func _part_polys(parts: Array) -> Array:
	var out : Array = []
	for p in parts:
		if p.has("poly"):
			var poly : Array = []
			for q in p["poly"]:
				poly.append(Vector2(q[0], q[1]))
			out.append(poly)
		elif p.has("r"):
			var c := Vector2(p["c"][0], p["c"][1])
			var circ : Array = []
			for k in 14:
				var a : float = TAU * k / 14.0
				circ.append(c + Vector2(cos(a), sin(a)) * float(p["r"]))
			out.append(circ)
		else:
			var c2 := Vector2(p["c"][0], p["c"][1])
			var hw : float = float(p["w"]) * 0.5
			var hh : float = float(p["h"]) * 0.5
			var ang : float = deg_to_rad(float(p.get("a", 0.0)))
			var rect : Array = []
			for v in [Vector2(-hw, -hh), Vector2(hw, -hh), Vector2(hw, hh), Vector2(-hw, hh)]:
				rect.append(c2 + v.rotated(ang))
			out.append(rect)
	return out

func _point_in_poly(pt: Vector2, poly: Array) -> bool:
	var inside := false
	var m := poly.size()
	for i in m:
		var a : Vector2 = poly[i]
		var b : Vector2 = poly[(i + m - 1) % m]
		if (a.y > pt.y) != (b.y > pt.y) and pt.x < (b.x - a.x) * (pt.y - a.y) / (b.y - a.y) + a.x:
			inside = not inside
	return inside

func _dist_to_polys(pt: Vector2, polys: Array) -> float:
	var best : float = INF
	for poly in polys:
		if _point_in_poly(pt, poly):
			return 0.0
		var m : int = poly.size()
		for i in m:
			var a : Vector2 = poly[i]
			var b : Vector2 = poly[(i + 1) % m]
			var ab : Vector2 = b - a
			var t : float = clampf((pt - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			best = minf(best, pt.distance_to(a + ab * t))
	return best

var _pads : Dictionary = {}              # building name -> {polys, zone_polys, h}
var _models : Dictionary = {}            # building name -> its placed GLB instance
var _owner : Dictionary = {}             # grid node -> building name that shaped it (debug)
var _pad_d := PackedFloat32Array()      # grid node -> how strongly a building pad owns it (<= -0.4 = pinned under a model)
var _model_cache : Dictionary = {}       # slug -> GLB instance made while reading its ground contact (reused to place it)

## Built-in slopes of the hillside buildings, in their Blender DESIGN frame (metres): their courtyards, terraces,
## trees and stepped paths were modelled on these, so the game terrain under them must follow the same slope.
func _model_hill(slug: String, X: float, Y: float) -> float:
	match slug:
		"arts_humanities":                              # hb_arts.hill_h: grade 0 at the pond face -> 8.6 uphill
			return 8.6 * _smooth((Y + 22.5) / 42.0)
		"south_residence_hall":                         # hb_dorm_south.hill_h: 0 at the low tip -> 7.4 at the upper arm
			return 7.4 * _smooth((Y + 58.0) / 88.0)
		"chapel":                                       # hb_chapel.hill_h: the amphitheatre bowl climbing away from the stage
			var v := Vector2(X, Y + 4.5)
			var dist : float = v.length()
			if dist < 1e-4:
				return 0.0
			var w : float = clampf(-(v.y / dist) * 2.2, 0.0, 1.0)
			return 6.5 * w * _smooth((dist - 12.0) / 42.0)
		"observatory":                                  # hb_observatory.hill_h: the knoll, 3.5 m flat top (r 14) easing out to r 50
			return 3.5 * _smooth((50.0 - Vector2(X, Y).length()) / 36.0)
	return 0.0

func _smooth(t: float) -> float:
	var c : float = clampf(t, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)

func _flatten_pads() -> void:
	# PASS 1: every building's pad, measured on the ORIGINAL hill (so no building's pad depends on another's)
	var orig := _H.duplicate()
	var jobs : Array = []
	for b in _data["buildings"]:
		var polys : Array = _part_polys(b["parts"])
		if polys.is_empty():
			continue
		var all_polys : Array = polys.duplicate()
		var zone_polys : Array = []
		for z in b.get("zones", []):
			var zp : Array = []
			for q in z["poly"]:
				zp.append(Vector2(q[0], q[1]))
			all_polys.append(zp)
			zone_polys.append(zp)
		# a built model ships its courtyards / trees / patios inside the GLB: cover its whole bounding box too, and
		# keep the map -> model transform so the hillside buildings carry their own modelled slope
		var slug : String = BUILT.get(b["name"], "")
		var job := {"name": b["name"], "polys": polys, "zones": zone_polys, "all": all_polys, "slug": slug, "has_model": false,
			"O": Vector2.ZERO, "inv": Transform2D.IDENTITY, "built": b.get("built", false)}
		if slug != "":
			var mf := FileAccess.open(MODEL_DIR + slug + ".json", FileAccess.READ)
			if mf != null:
				var meta : Dictionary = JSON.parse_string(mf.get_as_text())
				var bb : Array = meta["bbox_model"]
				var O := Vector2(meta["O"][0], meta["O"][1])
				var ex := Vector2(meta["ex"][0], meta["ex"][1])
				var ey := Vector2(meta["ey"][0], meta["ey"][1])
				job["O"] = O
				job["inv"] = Transform2D(ex, ey, Vector2.ZERO).affine_inverse()   # (map - O) -> model (X, Y)
				job["has_model"] = true
				var box_poly : Array = []
				for c in [[bb[0], bb[2]], [bb[1], bb[2]], [bb[1], bb[3]], [bb[0], bb[3]]]:
					box_poly.append(O + ex * float(c[0]) + ey * float(c[1]))
				all_polys.append(box_poly)
				job["contact"] = _contact_cells(slug, O, ex, ey)
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for poly in all_polys:
			for q in poly:
				lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y))
				hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
		job["i0"] = maxi(0, int((lo.x - 10.0 - _x0) / _step))
		job["i1"] = mini(_n - 1, int((hi.x + 10.0 - _x0) / _step) + 1)
		job["j0"] = maxi(0, int((lo.y - 10.0 - _y0) / _step))
		job["j1"] = mini(_n - 1, int((hi.y + 10.0 - _y0) / _step) + 1)
		var s : float = 0.0
		var cnt : int = 0
		for j in range(job["j0"], job["j1"] + 1):
			for i in range(job["i0"], job["i1"] + 1):
				var pt := Vector2(_x0 + i * _step, _y0 + j * _step)
				for poly in polys:
					if _point_in_poly(pt, poly):
						s += orig[j * _n + i] - (0.0 if RAISED_HILLS.has(slug) else _job_hill(job, pt)); cnt += 1
						break
		job["pad"] = (s / cnt) if cnt > 0 else orig[int((lo.y + hi.y) * 0.5 - _y0) / int(_step) * _n + int((lo.x + hi.x) * 0.5 - _x0) / int(_step)]
		jobs.append(job)
	# PASS 2: each grid node belongs to the NEAREST building region only — overlapping aprons can no longer pull the
	# ground out from under a neighbour (that is what left the chapel floating)
	var best_d := PackedFloat32Array(); best_d.resize(_n * _n); best_d.fill(1e9)
	var best_t := PackedFloat32Array(); best_t.resize(_n * _n)
	var best_job := PackedStringArray(); best_job.resize(_n * _n)
	for job in jobs:
		for j in range(job["j0"], job["j1"] + 1):
			for i in range(job["i0"], job["i1"] + 1):
				var pt2 := Vector2(_x0 + i * _step, _y0 + j * _step)
				var d : float = _dist_to_polys(pt2, job["all"])
				# who owns this patch of ground:  own walls + apron  >  own mapped yards (lawn / patio / amphitheatre)
				#                                >  the rough bounding box of the model's outdoor bits
				#   own walls  >  ground its own model stands on  >  own apron  >  own mapped yards  >  rough model box
				var d_own : float = _dist_to_polys(pt2, job["polys"])
				if d_own <= 1.5:
					d = -1.0 + d_own * 0.01                    # walls + the strip right round them (front beds, walks)
				elif job.has("contact") and job["contact"].get(k_node(i, j), 9) == 0:
					d = -0.8
				elif d_own <= 2.5:
					d = -0.7 + d_own * 0.04
				elif d <= 0.0 and not job["zones"].is_empty() and _dist_to_polys(pt2, job["zones"]) <= 0.0:
					d = -0.5
				elif job.has("contact") and job["contact"].get(k_node(i, j), 9) == 1:
					d = -0.4                                   # right next to where its model touches down (weak claim)
				var k : int = j * _n + i
				if d < 8.0 and d < best_d[k]:
					best_d[k] = d
					_owner[k] = "%s (%.2f)" % [job["name"], d]
					best_t[k] = job["pad"] + _job_hill(job, pt2)
					best_job[k] = job["name"]
	var pond_y : float = POND_LEVEL * HEIGHT_SCALE
	for k in _n * _n:
		var d2 : float = best_d[k]
		if orig[k] < pond_y + 0.3 and d2 > -0.9 and POND_KEEP.has(best_job[k]):
			continue                                # the pond basin stays a basin (the boathouse pier + dock stand in it)
		if d2 <= 2.0:
			_H[k] = best_t[k]                       # flat pad (+ the model's own slope), 2-unit apron
		elif d2 < 8.0:
			_H[k] = lerpf(best_t[k], orig[k], (d2 - 2.0) / 6.0)   # blend back to the hill
	_pad_d = best_d
	for job in jobs:
		_pads[job["name"]] = {"polys": job["polys"], "h": job["pad"], "built": job["built"]}

func k_node(i: int, j: int) -> int:
	return j * _n + i

## Grid nodes under the parts of a model that were BUILT ON THE GROUND (vertices within 0.6 m of the model's own
## ground: z = 0, or its modelled slope) — trees, steps, slabs, paths, lamp bases… plus their 8 neighbours. Those
## nodes then belong to this building, so the terrain is shaped exactly where the model touches down.
func _contact_cells(slug: String, O: Vector2, ex: Vector2, ey: Vector2) -> Dictionary:
	var out := {}
	var res = load(MODEL_DIR + slug + ".glb")
	if res == null:
		return out
	var inst : Node3D = res.instantiate()
	_model_cache[slug] = inst
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var xf : Transform3D = Transform3D.IDENTITY
		var nd : Node = mi
		while nd != null and nd != inst:                        # transform within the glTF scene
			if nd is Node3D:
				xf = (nd as Node3D).transform * xf
			nd = nd.get_parent()
		for si in mi.mesh.get_surface_count():
			var verts : PackedVector3Array = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var l : Vector3 = xf * v                        # model local (X, Z, -Y)
				var X : float = l.x
				var Y : float = -l.z
				if l.y - _model_hill(slug, X, Y) > 0.6:
					continue
				var mp : Vector2 = O + ex * X + ey * Y
				var ci : int = int(round((mp.x - _x0) / _step))
				var cj : int = int(round((mp.y - _y0) / _step))
				for dj in [-1, 0, 1]:                           # the node itself = a strong claim, its 8 neighbours = weak
					for di in [-1, 0, 1]:
						var ii : int = ci + di
						var jj : int = cj + dj
						if ii >= 0 and jj >= 0 and ii < _n and jj < _n:
							var kk : int = jj * _n + ii
							if di == 0 and dj == 0:
								out[kk] = 0
							elif not out.has(kk):
								out[kk] = 1
	return out

func _job_hill(job: Dictionary, pt: Vector2) -> float:
	if not job["has_model"]:
		return 0.0
	var m : Vector2 = job["inv"] * (pt - job["O"])
	return _model_hill(job["slug"], m.x, m.y)


# ── road grading (2026-10-27, user: "a car can not go up it or down"): the map's hill + the building pads left some
# walks at 30-100 % (a straight bank by the Observatory). Every road corridor is cut-and-filled to at most ROAD_GRADE:
# U = the terrain cut down to a ROAD_GRADE cone under every node, L = filled up to one; their mean keeps the grade
# and balances cut against fill. Ground under a building model is pinned (it never moves), so walks ramp up to it.
const ROAD_GRADE : float = 0.12          # max rise / run along (and across) a graded road
const GRADE_BAND : float = 3.0           # map units of grass beyond the corridor that ease back to the hill
func _grade_roads() -> void:
	var t0 : int = Time.get_ticks_msec()
	var nn : int = _n * _n
	var rd := PackedFloat32Array(); rd.resize(nn); rd.fill(1e9)       # map units from the road edge (<= 0 = on it)
	var reach : float = _step * 1.5 + GRADE_BAND
	for r in _data["roads"]:
		var hw_u : float = float(r.get("hw", ROAD_HW.get(r["kind"], 4.5))) / M_PER_UNIT
		var raw : Array = r["pts"]
		for k in range(raw.size() - 1):
			var a := Vector2(raw[k][0], raw[k][1])
			var b := Vector2(raw[k + 1][0], raw[k + 1][1])
			var ab : Vector2 = b - a
			var pad_u : float = hw_u + reach
			var i0 : int = maxi(0, int((minf(a.x, b.x) - pad_u - _x0) / _step))
			var i1 : int = mini(_n - 1, int((maxf(a.x, b.x) + pad_u - _x0) / _step) + 1)
			var j0 : int = maxi(0, int((minf(a.y, b.y) - pad_u - _y0) / _step))
			var j1 : int = mini(_n - 1, int((maxf(a.y, b.y) + pad_u - _y0) / _step) + 1)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var pt := Vector2(_x0 + i * _step, _y0 + j * _step)
					var t : float = clampf((pt - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
					var d : float = pt.distance_to(a + ab * t) - hw_u
					var kk : int = j * _n + i
					if d < rd[kk]:
						rd[kk] = d
	# every node of a cell the ribbon can touch is graded fully (corridor); the band eases back to the hill
	var core : float = _step * 1.5
	var pond_y : float = POND_LEVEL * HEIGHT_SCALE
	var region := PackedByteArray(); region.resize(nn)               # 0 = untouched, 1 = free, 2 = pinned
	for kk in nn:
		if rd[kk] > core + GRADE_BAND:
			continue
		var pinned : bool = (_pad_d.size() == nn and _pad_d[kk] <= -0.75) or _H[kk] < pond_y + 0.3
		region[kk] = 2 if pinned else 1
	var free := PackedInt32Array()                                   # free nodes in scan order
	for kk in nn:
		if region[kk] == 1:
			free.append(kk)
	# f = the cut/fill mean of the corridor itself; then clamp it between the pads' own cones (Lp..Up) so every
	# walk ramps onto a pinned pad at ROAD_GRADE too — min/max of grade-limited fields stay grade-limited
	var U := _cone(_H.duplicate(), region, free, true)
	var L := _cone(_H.duplicate(), region, free, false)
	var Up := _H.duplicate()
	var Lp := _H.duplicate()
	for kk in free:
		Up[kk] = 1e6; Lp[kk] = -1e6
	Up = _cone(Up, region, free, true)
	Lp = _cone(Lp, region, free, false)
	var moved : int = 0
	for kk in free:
		var g : float = (U[kk] + L[kk]) * 0.5
		if Lp[kk] <= Up[kk]:
			g = clampf(g, Lp[kk], Up[kk])
		elif Up[kk] < 1e5 and Lp[kk] > -1e5:
			g = (Lp[kk] + Up[kk]) * 0.5                              # two pads disagree: split the difference
		var w : float = 1.0 - _smooth((rd[kk] - core) / GRADE_BAND)
		var h : float = lerpf(_H[kk], g, w)
		if absf(h - _H[kk]) > 0.05:
			moved += 1
		_H[kk] = h
	print("[campus] graded roads: %d nodes moved (max grade %.0f%%) in %d ms" % [moved, ROAD_GRADE * 100.0, Time.get_ticks_msec() - t0])

## grade-limited envelope over the region graph (8-neighbour chamfer sweeps until settled): down = cut every free
## node to the lowest cone under it (U), else fill to the highest (L). Pinned nodes (region 2) are seeds, never moved.
func _cone(V: PackedFloat32Array, region: PackedByteArray, free: PackedInt32Array, down: bool) -> PackedFloat32Array:
	var lim0 : float = ROAD_GRADE * _step * M_PER_UNIT
	var nb := [[-1, 0, 1.0], [-1, -1, 1.41421], [0, -1, 1.0], [1, -1, 1.41421]]   # half of the 8-neighbourhood
	for it in 60:
		var changed := false
		for pass_ in 2:
			var fwd : bool = pass_ == 0
			var sgn : int = 1 if fwd else -1
			for q in free.size():
				var kk : int = free[q] if fwd else free[free.size() - 1 - q]
				var i : int = kk % _n
				var j : int = kk / _n
				for o in nb:
					var ni : int = i + o[0] * sgn
					var nj : int = j + o[1] * sgn
					if ni < 0 or nj < 0 or ni >= _n or nj >= _n:
						continue
					var nk : int = nj * _n + ni
					if region[nk] == 0:
						continue
					var lim : float = lim0 * o[2]
					if down:
						if V[nk] + lim < V[kk] - 0.001:
							V[kk] = V[nk] + lim; changed = true
					elif V[nk] - lim > V[kk] + 0.001:
						V[kk] = V[nk] - lim; changed = true
		if not changed:
			break
	return V


# ── terrain: HeightMapShape (6 m cells, uniformly scaled) + matching grass mesh ─
func _build_terrain() -> void:
	var sp : float = _step * M_PER_UNIT                   # metres between grid nodes
	var heights := PackedFloat32Array()
	heights.resize(_n * _n)
	for k in _n * _n:
		heights[k] = _H[k] / sp                            # shape is scaled by sp (uniform), so pre-divide
	var shape := HeightMapShape3D.new()
	shape.map_width = _n
	shape.map_depth = _n
	shape.map_data = heights
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(sp, sp, sp)
	body.add_child(cs)
	var c0 := _w(_x0 + (_n - 1) * 0.5 * _step, _y0 + (_n - 1) * 0.5 * _step)
	body.position = Vector3(c0.x, 0.0, c0.y)
	add_child(body)
	# visual mesh on the same grid
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var uvs : float = 1.0 / 4.0
	for j in range(_n - 1):
		for i in range(_n - 1):
			var q : Array = []
			for d in [[0, 0], [1, 0], [1, 1], [0, 1]]:
				var ii : int = i + d[0]
				var jj : int = j + d[1]
				var wp := _w(_x0 + ii * _step, _y0 + jj * _step)
				q.append(Vector3(wp.x, _H[jj * _n + ii], wp.y))
			for idx in [0, 1, 3, 1, 2, 3]:                 # q = 00,10,11,01 — split on 10-01 like the physics
				var v : Vector3 = q[idx]
				st.set_uv(Vector2(v.x, v.z) * uvs * 0.25)
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _speckle_texture(Color(0.33, 0.41, 0.22), GRASS_PALETTE, 900)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	_grass_mat = mat
	add_child(mi)


# ── the campus pond: a flat water sheet over every grid cell that dips below the pond level (visual only) ──
func _build_pond() -> void:
	var wy : float = POND_LEVEL * HEIGHT_SCALE
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cells := 0
	for j in range(_n - 1):
		for i in range(_n - 1):
			var mx : float = _x0 + (i + 0.5) * _step
			var my : float = _y0 + (j + 0.5) * _step
			if Vector2(mx, my).distance_to(POND_C) > 45.0:
				continue
			var lo : float = minf(minf(_H[j * _n + i], _H[j * _n + i + 1]), minf(_H[(j + 1) * _n + i], _H[(j + 1) * _n + i + 1]))
			if lo >= wy:
				continue
			var q : Array = []
			for d in [[0, 0], [1, 0], [1, 1], [0, 1]]:
				var wp := _w(_x0 + (i + d[0]) * _step, _y0 + (j + d[1]) * _step)
				q.append(Vector3(wp.x, wy, wp.y))
			for idx in [0, 1, 3, 1, 2, 3]:
				st.add_vertex(q[idx])
			cells += 1
	if cells == 0:
		return
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Pond"
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.10, 0.36, 0.48, 0.82)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.08
	mat.metallic_specular = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)


# ── roads: the ring road + campus loop/paths draped over the terrain ─────────
func _road_y(p: Vector2) -> float:
	var y : float = _hworld(p.x, p.y)
	for o in [Vector2(ROAD_HUG, 0), Vector2(-ROAD_HUG, 0), Vector2(0, ROAD_HUG), Vector2(0, -ROAD_HUG), Vector2(0.7, 0.7) * ROAD_HUG, Vector2(-0.7, 0.7) * ROAD_HUG, Vector2(0.7, -0.7) * ROAD_HUG, Vector2(-0.7, -0.7) * ROAD_HUG]:
		y = maxf(y, _hworld(p.x + o.x, p.y + o.y))
	return y + road_lift

func _build_roads() -> void:
	var meshes := {"road": SurfaceTool.new(), "path": SurfaceTool.new()}
	for k in meshes:
		meshes[k].begin(Mesh.PRIMITIVE_TRIANGLES)
	var first_major := true
	for r in _data["roads"]:
		var kind : String = r["kind"]
		var hw : float = float(r.get("hw", ROAD_HW.get(kind, 4.5)))
		# densify to ~1.5 m
		var pts : Array = []
		var raw : Array = r["pts"]
		for k in range(raw.size()):
			var a := _w(raw[k][0], raw[k][1])
			pts.append(a)
			if k + 1 < raw.size():
				var b := _w(raw[k + 1][0], raw[k + 1][1])
				var n_sub : int = int(a.distance_to(b) / ROAD_STRIP)
				for s in range(1, n_sub):
					pts.append(a.lerp(b, float(s) / n_sub))
		if pts.size() < 2:
			continue
		var st : SurfaceTool = meshes["road" if kind != "minor" else "path"]
		var dist : float = 0.0
		for k in range(pts.size() - 1):
			var p0 : Vector2 = pts[k]
			var p1 : Vector2 = pts[k + 1]
			var d0 : Vector2 = (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
			var d1 : Vector2 = (pts[mini(k + 2, pts.size() - 1)] - pts[k]).normalized()
			var n0 := Vector2(-d0.y, d0.x) * hw
			var n1 := Vector2(-d1.y, d1.x) * hw
			var l0 := p0 + n0; var r0 := p0 - n0; var l1 := p1 + n1; var r1 := p1 - n1
			var seglen : float = p0.distance_to(p1)
			var v0 : float = dist / 4.0
			var v1 : float = (dist + seglen) / 4.0
			dist += seglen
			# the ribbon is a fine grid ACROSS its width too (a strip only sampled at its two edges sagged into the
			# hill between them and the grass showed through); every vertex sits on the highest ground within
			# ROAD_HUG of it, so the flat bits between vertices also clear the terrain's creases
			var m : int = maxi(2, int(ceil(2.0 * hw / ROAD_STRIP)))
			var u_w : float = (2.0 * hw) / 4.0
			for j in m:
				var f0 : float = float(j) / m
				var f1 : float = float(j + 1) / m
				var a0 : Vector2 = l0.lerp(r0, f0); var b0 : Vector2 = l0.lerp(r0, f1)
				var a1 : Vector2 = l1.lerp(r1, f0); var b1 : Vector2 = l1.lerp(r1, f1)
				var A0 := Vector3(a0.x, _road_y(a0), a0.y); var B0 := Vector3(b0.x, _road_y(b0), b0.y)
				var A1 := Vector3(a1.x, _road_y(a1), a1.y); var B1 := Vector3(b1.x, _road_y(b1), b1.y)
				st.set_uv(Vector2(u_w * f0, v0)); st.add_vertex(A0)
				st.set_uv(Vector2(u_w * f1, v0)); st.add_vertex(B0)
				st.set_uv(Vector2(u_w * f1, v1)); st.add_vertex(B1)
				st.set_uv(Vector2(u_w * f0, v0)); st.add_vertex(A0)
				st.set_uv(Vector2(u_w * f1, v1)); st.add_vertex(B1)
				st.set_uv(Vector2(u_w * f0, v1)); st.add_vertex(A1)
			_segs.append([p0, p1, hw])
		if kind != "minor" and first_major:
			first_major = false
			var s0 : Vector2 = pts[0]
			var s1 : Vector2 = pts[mini(6, pts.size() - 1)]
			_start = Vector3(s0.x, _hworld(s0.x, s0.y), s0.y)
			var dd : Vector2 = (s1 - s0).normalized()
			_start_yaw = atan2(-dd.x, -dd.y)
	var best_d : float = INF
	for sg in _segs:
		var mid : Vector2 = (sg[0] + sg[1]) * 0.5
		var dd : float = mid.distance_to(_w(470.0, 335.0))           # between University Hall and the Library
		if float(sg[2]) < 5.0 and dd < best_d:
			best_d = dd
			var a_ : Vector2 = sg[0]
			var b_ : Vector2 = sg[1]
			_start = Vector3(a_.x, _hworld(a_.x, a_.y), a_.y)
			var d_ : Vector2 = (b_ - a_).normalized()
			_start_yaw = atan2(-d_.x, -d_.y)
	if _start == Vector3.ZERO and not _segs.is_empty():
		var a0 : Vector2 = _segs[0][0]
		var a1 : Vector2 = _segs[0][1]
		_start = Vector3(a0.x, _hworld(a0.x, a0.y), a0.y)
		var dd2 : Vector2 = (a1 - a0).normalized()
		_start_yaw = atan2(-dd2.x, -dd2.y)
	for k in meshes:
		var st2 : SurfaceTool = meshes[k]
		st2.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = "Roads_" + k
		mi.mesh = st2.commit()
		var mat := StandardMaterial3D.new()
		# user 2026-11-02: the campus roads must match the outer road at the gates — one asphalt for both
		mat.albedo_texture = _speckle_texture(Color(0.06, 0.06, 0.07),
			ROAD_PALETTE, 1400)
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = mat
		add_child(mi)


## user 2026-11-02 ("that light green is the problem, not sure what it is but it's not grass"): seven campus models
## carry a flat lawn sheet (material hb_lawn, pale mint) from their Blender site plans. In the game it lies on the
## terrain right where the road ribbons run, so the two fought over the pixels (mint patches across the road by
## Admissions + Dining Commons). The terrain already is the grass: don't draw the sheets.
var _no_draw : StandardMaterial3D = null
func _hide_lawn_sheets(inst: Node) -> void:
	if _no_draw == null:
		_no_draw = StandardMaterial3D.new()
		_no_draw.resource_name = "hb_lawn_hidden"
		_no_draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_no_draw.albedo_color = Color(0, 0, 0, 0)
		_no_draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_no_draw.cull_mode = BaseMaterial3D.CULL_DISABLED
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m : Mesh = (mi as MeshInstance3D).mesh
		if m == null:
			continue
		for i in m.get_surface_count():
			var mat = m.surface_get_material(i)
			if mat != null and str(mat.resource_name).begins_with("hb_lawn"):
				(mi as MeshInstance3D).set_surface_override_material(i, _no_draw)

# ── buildings: FINAL Blender models on their pads + footprint wall colliders ─
func _build_buildings() -> void:
	for name in _pads:
		var pad : Dictionary = _pads[name]
		var h : float = pad["h"]
		if BUILT.has(name):
			var slug : String = BUILT[name]
			var meta_f := FileAccess.open(MODEL_DIR + slug + ".json", FileAccess.READ)
			var res = load(MODEL_DIR + slug + ".glb") if ResourceLoader.exists(MODEL_DIR + slug + ".glb") else null
			if meta_f != null and res != null:
				var meta : Dictionary = JSON.parse_string(meta_f.get_as_text())
				var O := Vector2(meta["O"][0], meta["O"][1])
				var ex := Vector2(meta["ex"][0], meta["ex"][1]) * M_PER_UNIT
				var ey := Vector2(meta["ey"][0], meta["ey"][1]) * M_PER_UNIT
				var wo := _w(O.x, O.y)
				# glTF is Y-up: a Blender model point (X, Y, Z) arrives as local (X, Z, -Y)
				var basis := Basis(Vector3(ex.x, 0, ex.y), Vector3(0, 1, 0), -Vector3(ey.x, 0, ey.y))
				var inst : Node3D = _model_cache[slug] if _model_cache.has(slug) else res.instantiate()
				inst.transform = Transform3D(basis, Vector3(wo.x, h, wo.y))
				add_child(inst)
				_models[name] = inst
				_hide_lawn_sheets(inst)
			else:
				_placeholder_block(name, pad, 12.0, Color(0.70, 0.66, 0.58))
		else:
			_placeholder_block(name + " (planned)", pad, 9.0, Color(0.78, 0.76, 0.70))
		# collision: a wall ring round every footprint polygon (drive round the buildings, not through), reaching
		# down to the terrain so nothing can be driven under; plus a stone SKIRT so no gap ever shows
		for poly in pad["polys"]:
			var m : int = poly.size()
			var low : float = h
			for q in poly:
				var wq := _w(q.x, q.y)
				low = minf(low, _hworld(wq.x, wq.y))
			for i in m:
				var a := _w(poly[i].x, poly[i].y)
				var b := _w(poly[(i + 1) % m].x, poly[(i + 1) % m].y)
				_wall(a, b, low - 1.0, (h - low) + WALL_H + 1.0)
			_skirt(poly, low - 1.5, h + 0.3)
		# name tag
		var c := Vector2.ZERO
		var cnt : int = 0
		for poly in pad["polys"]:
			for q in poly:
				c += q; cnt += 1
		c /= maxf(cnt, 1)
		var wc := _w(c.x, c.y)
		var l := Label3D.new()
		l.text = name
		l.font_size = 64
		l.pixel_size = 0.03
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.modulate = Color(0.1, 0.1, 0.12)
		l.outline_size = 10
		l.outline_modulate = Color(1, 1, 1, 0.9)
		l.position = Vector3(wc.x, h + 32.0, wc.y)
		add_child(l)

func _skirt(poly: Array, y0: float, y1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m : int = poly.size()
	for i in m:
		var a := _w(poly[i].x, poly[i].y)
		var b := _w(poly[(i + 1) % m].x, poly[(i + 1) % m].y)
		var A0 := Vector3(a.x, y0, a.y); var B0 := Vector3(b.x, y0, b.y)
		var A1 := Vector3(a.x, y1, a.y); var B1 := Vector3(b.x, y1, b.y)
		for v in [A0, B0, B1, A0, B1, A1]:
			st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.46, 0.44, 0.40)                   # stone foundation
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)

func _placeholder_block(label: String, pad: Dictionary, height: float, col: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	for poly in pad["polys"]:
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for q in poly:
			var w := _w(q.x, q.y)
			lo = Vector2(minf(lo.x, w.x), minf(lo.y, w.y)); hi = Vector2(maxf(hi.x, w.x), maxf(hi.y, w.y))
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(hi.x - lo.x, height, hi.y - lo.y)
		mi.mesh = bm
		mi.material_override = mat
		mi.position = Vector3((lo.x + hi.x) * 0.5, pad["h"] + height * 0.5, (lo.y + hi.y) * 0.5)
		add_child(mi)

func _wall(a: Vector2, b: Vector2, base_y: float, height: float) -> void:
	var seg : Vector2 = b - a
	var slen : float = seg.length()
	if slen < 0.2:
		return
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 4                         # layer 4 = "wall" (near-miss boost bubble)
	body.collision_mask = 0
	body.add_to_group("wall")
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(0.8, height, slen + 0.6)
	cs.shape = bx
	body.add_child(cs)
	var mid : Vector2 = (a + b) * 0.5
	body.position = Vector3(mid.x, base_y + height * 0.5 - 1.0, mid.y)
	body.rotation.y = atan2(seg.x, seg.y)
	add_child(body)

# ── tree belts ('grove' zones, 2026-10-06 re-layout): set the residence halls apart from the rest of the campus ──
# Trees stand on the terrain (no floating), skip the paths, and have trunk collision so the van can't drive through.
func _build_groves() -> void:
	var spots : Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for b in _data["buildings"]:
		for z in b.get("zones", []):
			if not (str(z["type"]) in ["grove", "forest"]):
				continue
			var poly : Array = []
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for q in z["poly"]:
				var v := Vector2(float(q[0]), float(q[1]))
				poly.append(v); lo = lo.min(v); hi = hi.max(v)
			var y : float = lo.y
			while y <= hi.y:
				var x : float = lo.x
				while x <= hi.x:
					var mp := Vector2(x + rng.randf_range(-0.7, 0.7), y + rng.randf_range(-0.7, 0.7))
					if _point_in_poly(mp, poly) and _point_in_poly(mp, _wall_inner):   # trees stay inside the wall
						var wp := _w(mp.x, mp.y)
						var clear := true
						for off in [Vector2.ZERO, Vector2(3, 0), Vector2(-3, 0), Vector2(0, 3), Vector2(0, -3)]:
							if _on_road(wp + off):
								clear = false
						if clear:
							spots.append(Vector3(wp.x, _hworld(wp.x, wp.y), wp.y))
					x += 2.3
				y += 2.3
	spots.append_array(_scatter_tree_spots(rng))
	if spots.is_empty():
		return
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.22; trunk.bottom_radius = 0.34; trunk.height = 3.2
	trunk.radial_segments = 6; trunk.rings = 0                  # perf: the default 64 segments x 1600 trunks = 1.2M tris
	var leaf := SphereMesh.new()
	leaf.radius = 2.5; leaf.height = 4.6; leaf.radial_segments = 9; leaf.rings = 5
	var pine := CylinderMesh.new()
	pine.top_radius = 0.0; pine.bottom_radius = 2.3; pine.height = 6.5; pine.radial_segments = 8; pine.rings = 0
	var mats := [Color(0.30, 0.18, 0.08), Color(0.17, 0.42, 0.14), Color(0.07, 0.30, 0.12)]
	var mm_list : Array = []
	for k in 3:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = [trunk, leaf, pine][k]
		mm_list.append(mm)
	var leafy : Array = []
	var pines : Array = []
	for i in spots.size():
		(pines if i % 3 == 0 else leafy).append(spots[i])
	mm_list[0].instance_count = spots.size()
	mm_list[1].instance_count = leafy.size()
	mm_list[2].instance_count = pines.size()
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	for i in spots.size():
		var s : Vector3 = spots[i]
		var sc : float = rng.randf_range(0.85, 1.25)
		mm_list[0].set_instance_transform(i, Transform3D(Basis().scaled(Vector3(sc, sc, sc)), s + Vector3(0, 1.5 * sc, 0)))
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.45; cyl.height = 4.0
		cs.shape = cyl
		cs.position = s + Vector3(0, 2.0, 0)
		body.add_child(cs)
	for i in leafy.size():
		var s : Vector3 = leafy[i]
		var sc : float = rng.randf_range(0.85, 1.3)
		mm_list[1].set_instance_transform(i, Transform3D(Basis().scaled(Vector3(sc, sc, sc)), s + Vector3(0, 4.6 * sc, 0)))
	for i in pines.size():
		var s : Vector3 = pines[i]
		var sc : float = rng.randf_range(0.9, 1.35)
		mm_list[2].set_instance_transform(i, Transform3D(Basis().scaled(Vector3(sc, sc, sc)), s + Vector3(0, 5.0 * sc, 0)))
	for k in 3:
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm_list[k]
		var mat := StandardMaterial3D.new()
		mat.albedo_color = mats[k]
		mi.material_override = mat
		add_child(mi)


# ── campus dressing (2026-10-06): tree clumps on the open lawns; along the walks light poles, low stone seat walls and
# big boulders. Everything stands on (or sinks a little into) the terrain; poles, walls and rocks have collision.
var skip_dressing : bool = false            # set before adding the scene: no trees / poles / walls / boulders
var _keepout : Array = []                  # map-unit polygons nothing is scattered into (buildings, yards, models' boxes)
var _bound_poly : Array = []

func _build_keepout() -> void:
	for q in _data["boundary"]:
		_bound_poly.append(Vector2(float(q[0]), float(q[1])))
	for b in _data["buildings"]:
		for poly in _part_polys(b["parts"]):
			_keepout.append(poly)
		for z in b.get("zones", []):
			var zp : Array = []
			for q in z["poly"]:
				zp.append(Vector2(float(q[0]), float(q[1])))
			_keepout.append(zp)
		var slug : String = BUILT.get(b["name"], "")
		if slug != "" and FileAccess.file_exists(MODEL_DIR + slug + ".json"):      # the model's whole box (courtyards, patios...)
			var meta = JSON.parse_string(FileAccess.get_file_as_string(MODEL_DIR + slug + ".json"))
			var O := Vector2(meta["O"][0], meta["O"][1])
			var ex := Vector2(meta["ex"][0], meta["ex"][1])
			var ey := Vector2(meta["ey"][0], meta["ey"][1])
			var bb : Array = meta["bbox_model"]
			var box : Array = []
			for c in [[bb[0], bb[2]], [bb[1], bb[2]], [bb[1], bb[3]], [bb[0], bb[3]]]:
				box.append(O + ex * float(c[0]) + ey * float(c[1]))
			_keepout.append(box)

func _scatter_ok(mp: Vector2, wp: Vector2, road_clear: float, bld_clear: float) -> bool:
	if not _point_in_poly(mp, _bound_poly):
		return false
	var cdir : Vector2 = (mp - Vector2(_cx, _cy)).normalized()
	if not _point_in_poly(mp + cdir * 6.0, _bound_poly):                           # keep off the campus edge
		return false
	for off in [Vector2.ZERO, Vector2(road_clear, 0), Vector2(-road_clear, 0), Vector2(0, road_clear), Vector2(0, -road_clear)]:
		if _on_road(wp + off):
			return false
	for off in [Vector2.ZERO, Vector2(bld_clear, 0), Vector2(-bld_clear, 0), Vector2(0, bld_clear), Vector2(0, -bld_clear)]:
		for poly in _keepout:
			if _point_in_poly(mp + off, poly):
				return false
	if _hworld(wp.x, wp.y) < POND_LEVEL * HEIGHT_SCALE + 0.6:
		return false
	return true

func _scatter_tree_spots(rng: RandomNumberGenerator) -> Array:
	var out : Array = []
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in _bound_poly:
		lo = lo.min(v)
		hi = hi.max(v)
	var y : float = lo.y
	while y <= hi.y:
		var x : float = lo.x
		while x <= hi.x:
			var mp := Vector2(x + rng.randf_range(-1.2, 1.2), y + rng.randf_range(-1.2, 1.2))
			var n : float = sin(mp.x * 0.11) + sin(mp.y * 0.13 + mp.x * 0.05) + cos(mp.x * 0.07 - mp.y * 0.09)
			if (n > 1.2 and rng.randf() < 0.6) or rng.randf() < 0.035:                 # clumps + the odd lone tree
				var wp := _w(mp.x, mp.y)
				if _scatter_ok(mp, wp, 2.5, 2.0):
					out.append(Vector3(wp.x, _hworld(wp.x, wp.y), wp.y))
			x += 3.4
		y += 3.4
	return out

func _to_map(wp: Vector2) -> Vector2:
	return Vector2(wp.x / M_PER_UNIT + _cx, wp.y / M_PER_UNIT + _cy)

func _build_path_dressing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var poles : Array = []       # Vector3 base
	var walls : Array = []       # [Vector3 a, Vector3 b]
	var rocks : Array = []       # [Vector3 base, Vector3 scale, float yaw]
	var hw : float = ROAD_HW["minor"]
	for r in _data["roads"]:
		if str(r["kind"]) != "minor":
			continue
		var pts : Array = []
		var raw : Array = r["pts"]
		for k in range(raw.size()):
			var a := _w(raw[k][0], raw[k][1])
			pts.append(a)
			if k + 1 < raw.size():
				var b := _w(raw[k + 1][0], raw[k + 1][1])
				var n_sub : int = int(a.distance_to(b) / 1.5)
				for sub in range(1, n_sub):
					pts.append(a.lerp(b, float(sub) / n_sub))
		if pts.size() < 3:
			continue
		var s : float = 0.0
		var next_pole : float = rng.randf_range(4.0, 14.0)
		var next_wall : float = rng.randf_range(10.0, 30.0)
		var next_rock : float = rng.randf_range(8.0, 20.0)
		var side : float = 1.0
		for k in range(1, pts.size() - 1):
			var p : Vector2 = pts[k]
			s += p.distance_to(pts[k - 1])
			var t : Vector2 = (pts[k + 1] - pts[k - 1]).normalized()
			var nrm := Vector2(-t.y, t.x)
			if s >= next_pole:                                                       # light poles, swapping sides
				var wp : Vector2 = p + nrm * side * (hw + 2.2)
				if _scatter_ok(_to_map(wp), wp, 0.0, 0.5):
					poles.append(Vector3(wp.x, _hworld(wp.x, wp.y), wp.y))
				side = -side
				next_pole = s + rng.randf_range(24.0, 32.0)
			if s >= next_wall:                                                       # a low stone seat wall, 7-12 m long
				var L : float = rng.randf_range(7.0, 12.0)
				var sd : float = 1.0 if rng.randf() < 0.5 else -1.0
				var wa : Vector2 = p + nrm * sd * (hw + 2.0)
				var wb : Vector2 = wa + t * L
				if rng.randf() < 0.5 and _scatter_ok(_to_map(wa), wa, 0.3, 1.0) and _scatter_ok(_to_map(wb), wb, 0.3, 1.0):
					walls.append([Vector3(wa.x, _hworld(wa.x, wa.y), wa.y), Vector3(wb.x, _hworld(wb.x, wb.y), wb.y)])
				next_wall = s + rng.randf_range(30.0, 60.0)
			if s >= next_rock:                                                       # a cluster of 1-3 big boulders
				var sd2 : float = 1.0 if rng.randf() < 0.5 else -1.0
				if rng.randf() < 0.4:
					for j in rng.randi_range(1, 3):
						var off : float = hw + rng.randf_range(2.5, 6.0)
						var wp2 : Vector2 = p + nrm * sd2 * off + t * rng.randf_range(-3.0, 3.0)
						if _scatter_ok(_to_map(wp2), wp2, 1.0, 1.0):
							var sc := Vector3(rng.randf_range(1.1, 2.2), rng.randf_range(0.7, 1.3), rng.randf_range(1.0, 2.0))
							rocks.append([Vector3(wp2.x, _hworld(wp2.x, wp2.y), wp2.y), sc, rng.randf_range(0.0, TAU)])
				next_rock = s + rng.randf_range(14.0, 30.0)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	# light poles: dark post + warm globe
	var post := CylinderMesh.new()
	post.top_radius = 0.09
	post.bottom_radius = 0.14
	post.height = 5.4
	post.radial_segments = 8; post.rings = 0
	var globe := SphereMesh.new()
	globe.radius = 0.38
	globe.height = 0.76
	globe.radial_segments = 10; globe.rings = 6
	var mm_post := _mm(post, poles.size())
	var mm_globe := _mm(globe, poles.size())
	for i in poles.size():
		var b3 : Vector3 = poles[i]
		mm_post.set_instance_transform(i, Transform3D(Basis(), b3 + Vector3(0, 2.6, 0)))
		mm_globe.set_instance_transform(i, Transform3D(Basis(), b3 + Vector3(0, 5.6, 0)))
		_add_shape(body, CylinderShape3D.new(), Transform3D(Basis(), b3 + Vector3(0, 2.5, 0)), {"radius": 0.22, "height": 5.0})
	_mm_node(mm_post, Color(0.06, 0.06, 0.07))
	_mm_node(mm_globe, Color(1.0, 0.86, 0.55), true)
	# seat walls: follow the slope (tilted along their length), base sunk so no end floats
	var wall := BoxMesh.new()
	wall.size = Vector3(1.0, 0.9, 0.6)
	var cap := BoxMesh.new()
	cap.size = Vector3(1.0, 0.12, 0.75)
	var mm_wall := _mm(wall, walls.size())
	var mm_cap := _mm(cap, walls.size())
	for i in walls.size():
		var a3 : Vector3 = walls[i][0]
		var b3 : Vector3 = walls[i][1]
		var xa : Vector3 = b3 - a3
		var L : float = xa.length()
		xa = xa / L
		var za : Vector3 = xa.cross(Vector3.UP).normalized()
		var ya : Vector3 = za.cross(xa).normalized()
		var mid : Vector3 = (a3 + b3) * 0.5
		mm_wall.set_instance_transform(i, Transform3D(Basis(xa * L, ya, za), mid + ya * 0.2))
		mm_cap.set_instance_transform(i, Transform3D(Basis(xa * (L + 0.1), ya, za), mid + ya * 0.71))
		_add_shape(body, BoxShape3D.new(), Transform3D(Basis(xa, ya, za), mid + ya * 0.3), {"size": Vector3(L, 0.9, 0.6)})
	_mm_node(mm_wall, Color(0.70, 0.62, 0.48))
	_mm_node(mm_cap, Color(0.82, 0.75, 0.62))
	# boulders: squashed, turned, a third sunk into the ground
	var rock := SphereMesh.new()
	rock.radius = 1.0
	rock.height = 2.0
	rock.radial_segments = 7
	rock.rings = 4
	var mm_rock := _mm(rock, rocks.size())
	for i in rocks.size():
		var base : Vector3 = rocks[i][0]
		var sc : Vector3 = rocks[i][1]
		var basis := Basis(Vector3.UP, rocks[i][2]).scaled(sc)
		mm_rock.set_instance_transform(i, Transform3D(basis, base + Vector3(0, sc.y * 0.35, 0)))
		_add_shape(body, SphereShape3D.new(), Transform3D(Basis(), base + Vector3(0, sc.y * 0.35, 0)), {"radius": minf(sc.x, sc.z) * 0.85})
	_mm_node(mm_rock, Color(0.44, 0.43, 0.41))
	print("[campus] dressing: %d light poles, %d seat walls, %d boulders" % [poles.size(), walls.size(), rocks.size()])

func _mm(mesh: Mesh, n: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = n
	return mm

func _mm_node(mm: MultiMesh, col: Color, glow: bool = false) -> void:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if glow:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 1.4
	mi.material_override = mat
	add_child(mi)

func _add_shape(body: StaticBody3D, shape: Shape3D, xf: Transform3D, props: Dictionary) -> void:
	for k in props:
		shape.set(k, props[k])
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	body.add_child(cs)


# ── the CAMPUS WALL (2026-10-07): brick + iron kit (art work/buildings 3d/hb_campus_wall.py, export_wall_pieces.py)
# run round the campus just inside the ring road, opened wherever a road / walk crosses it (lantern piers either side).
# Every piece sits on the HIGHEST ground under it; its brick foundation runs 2.5 m down, so on a slope the wall steps
# and nothing floats. Bays: lattice / solid / walk gate (closed, solid) — all with collision.
const WALL_OUT : float = 2.0          # map units outside the campus edge (the ring road's inner edge is ~4.7 out)
const WALL_KINDS := ["bay_window", "bay_solid", "bay_gate", "pier", "gate_pillar", "gate_arch_14", "gate_arch_20"]
const WALL_LEN := {"bay_window": 5.0, "bay_solid": 5.0, "bay_gate": 5.0, "pier": 0.8, "gate_pillar": 1.4, "gate_arch_14": 14.0, "gate_arch_20": 20.0}
const GP_W : float = 1.4               # gateway pillar width along the wall
var wall_arches : Array = []          # [Vector3 base at the left pillar face, Vector2 dir, float span] (tests)
var _wall_line : Array = []           # world xz points of the wall's centre line (closed loop, X x UP = outward)
var _wall_inner : Array = []          # map-unit polygon a few units inside the wall: trees stay inside it
var wall_gaps : Array = []            # [s_from, s_to] metres along the loop (tests read these)
var wall_pieces : Array = []          # [kind, Vector3 origin, Vector2 dir, float length] (tests read these)

func _wall_prepare() -> void:
	var cen := Vector2(_cx, _cy)
	var pts : Array = []
	for q in _data["boundary"]:
		var p := Vector2(float(q[0]), float(q[1]))
		var r : Vector2 = p - cen
		pts.append(cen + r * (1.0 + WALL_OUT / r.length()))
		_wall_inner.append(cen + r * (1.0 - 4.0 / r.length()))
	var W : Array = pts.map(func(p): return _w(p.x, p.y))
	var d : Vector2 = (W[1] - W[0]).normalized()
	var outward : Vector2 = (W[0] - _w(_cx, _cy)).normalized()
	if Vector2(-d.y, d.x).dot(outward) < 0.0:            # walk the loop so that X x UP points OUT of the campus
		W.reverse()
	_wall_line = W

func _wall_point(cum: Array, s: float) -> Vector2:
	var total : float = cum[cum.size() - 1]
	s = fposmod(s, total)
	var i : int = 0
	while i < cum.size() - 2 and cum[i + 1] < s:
		i += 1
	var a : Vector2 = _wall_line[i]
	var b : Vector2 = _wall_line[(i + 1) % _wall_line.size()]
	return a.lerp(b, (s - cum[i]) / maxf(cum[i + 1] - cum[i], 1e-4))

func _build_campus_wall() -> void:
	var n : int = _wall_line.size()
	var cum : Array = [0.0]
	for i in n:
		cum.append(cum[i] + (_wall_line[(i + 1) % n] - _wall_line[i]).length())
	var total : float = cum[n]
	# 1) openings: every road / walk that crosses the wall line
	var gaps : Array = []
	for r in _data["roads"]:
		var hw : float = float(r.get("hw", ROAD_HW.get(str(r["kind"]), 4.5)))
		var raw : Array = r["pts"]
		for k in range(raw.size() - 1):
			var a := _w(raw[k][0], raw[k][1])
			var b := _w(raw[k + 1][0], raw[k + 1][1])
			for i in n:
				var c : Vector2 = _wall_line[i]
				var dd : Vector2 = _wall_line[(i + 1) % n]
				var hit = Geometry2D.segment_intersects_segment(a, b, c, dd)
				if hit == null:
					continue
				var sn : float = absf((b - a).normalized().cross((dd - c).normalized()))
				var half : float = (hw + 2.2) / maxf(sn, 0.4)
				var s : float = cum[i] + (hit as Vector2).distance_to(c)
				gaps.append([s - half, s + half])
	gaps.sort_custom(func(p, q): return p[0] < q[0])
	var merged : Array = []
	for g in gaps:
		if not merged.is_empty() and g[0] <= merged[merged.size() - 1][1] + 6.0:
			merged[merged.size() - 1][1] = maxf(merged[merged.size() - 1][1], g[1])
		else:
			merged.append([g[0], g[1]])
	wall_gaps = merged
	# 2) the solid runs between openings: lantern pier | bays ... | closing pier | lantern pier
	var runs : Array = []
	if merged.is_empty():
		runs.append([0.0, total])
	else:
		for gi in merged.size():
			var s0 : float = merged[gi][1]
			var s1 : float = merged[(gi + 1) % merged.size()][0] + (total if gi == merged.size() - 1 else 0.0)
			if s1 - s0 > 3.0:
				runs.append([s0, s1])
	var placed := {}
	for kname in WALL_KINDS:
		placed[kname] = []
	# GATEWAYS: a tall pillar either side of every opening + a high arch over the road. Both pillars and the arch
	# share one base (the highest ground under either pillar) so the arch sits level; the foundations cover the rest.
	wall_arches = []
	for g in merged:
		var gy : float = -INF
		for s in [g[0] - GP_W, g[0] - GP_W * 0.5, g[0], g[1], g[1] + GP_W * 0.5, g[1] + GP_W]:
			var p : Vector2 = _wall_point(cum, s)
			for side in [-0.7, 0.7]:
				var dd : Vector2 = (_wall_point(cum, s + 0.5) - _wall_point(cum, s - 0.5)).normalized()
				var q : Vector2 = p + Vector2(-dd.y, dd.x) * side
				gy = maxf(gy, _hworld(q.x, q.y))
		placed["gate_pillar"].append([g[0] - GP_W, g[0], gy])
		placed["gate_pillar"].append([g[1], g[1] + GP_W, gy])
		var span : float = (_wall_point(cum, g[1]) - _wall_point(cum, g[0])).length()
		placed["gate_arch_14" if span < 17.0 else "gate_arch_20"].append([g[0], g[1], gy])
	var bay_i : int = 0
	for run in runs:
		var s0 : float = run[0] + GP_W
		var s1 : float = run[1] - GP_W
		var span : float = s1 - s0 - 0.8
		if span < 2.0:
			continue
		var nb : int = maxi(1, int(round(span / 5.0)))
		var bl : float = span / nb
		for k in nb:
			var kind : String = "bay_gate" if bay_i % 9 == 4 else ("bay_window" if bay_i % 2 == 0 else "bay_solid")
			placed[kind].append([s0 + k * bl, s0 + (k + 1) * bl])
			bay_i += 1
		placed["pier"].append([s1 - 0.8, s1])
	# 3) instance them: one MultiMesh per kind, each piece on the highest ground under it, + a collision box
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 4
	body.add_to_group("wall")
	add_child(body)
	wall_pieces = []
	for kname in WALL_KINDS:
		var spans : Array = placed[kname]
		if spans.is_empty():
			continue
		var res = load(MODEL_DIR + "wall_" + kname + ".glb")
		if res == null:
			push_warning("campus wall: missing wall_%s.glb" % kname)
			continue
		var inst : Node3D = res.instantiate()
		var mesh : Mesh = null
		var mxf := Transform3D.IDENTITY
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			mesh = mi.mesh
			mxf = mi.transform
			var par : Node = mi.get_parent()
			while par != null and par != inst:
				mxf = (par as Node3D).transform * mxf
				par = par.get_parent()
			break
		inst.free()
		if mesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = spans.size()
		for i in spans.size():
			var a2 : Vector2 = _wall_point(cum, spans[i][0])
			var b2 : Vector2 = _wall_point(cum, spans[i][1])
			var dir : Vector2 = b2 - a2
			var L : float = dir.length()
			dir = dir / maxf(L, 1e-4)
			var gy : float = -INF
			if spans[i].size() > 2:
				gy = float(spans[i][2])                              # gateway: the shared level base
			else:
				for t in [0.0, 0.25, 0.5, 0.75, 1.0]:
					var p : Vector2 = a2.lerp(b2, t)
					for side in [-0.5, 0.5]:
						var q : Vector2 = p + Vector2(-dir.y, dir.x) * side
						gy = maxf(gy, _hworld(q.x, q.y))
			var xa := Vector3(dir.x, 0.0, dir.y)
			var sx : float = L / float(WALL_LEN[kname])
			var basis := Basis(xa * sx, Vector3.UP, xa.cross(Vector3.UP))   # +Z of the piece = the wall's outside
			var org := Vector3(a2.x, gy, a2.y)
			mm.set_instance_transform(i, Transform3D(basis, org) * mxf)
			if kname.begins_with("gate_arch"):
				wall_arches.append([org, dir, L])
				continue                                              # the arch is overhead: no collision needed
			wall_pieces.append([kname, org, dir, L])
			# collision: the wall slab / pier, from below ground to the cap
			var hh : float = 8.0 if kname == "gate_pillar" else 2.1
			var th : float = 1.4 if kname == "gate_pillar" else (0.8 if kname == "pier" else 0.55)
			var cs := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = Vector3(L, hh + 1.0, th)
			cs.shape = bx
			cs.transform = Transform3D(Basis(xa, Vector3.UP, xa.cross(Vector3.UP)), org + xa * (L * 0.5) + Vector3(0, (hh - 1.0) * 0.5, 0))
			body.add_child(cs)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Wall_" + kname
		mmi.multimesh = mm
		add_child(mmi)
	print("[campus] wall: %.0f m loop, %d openings, %d pieces" % [total, merged.size(), wall_pieces.size()])


## the Mill District sits at its map position: its exported origin is a map point, its local axes are world axes
func _build_district(scene: String, json: String) -> Node3D:
	var f := FileAccess.open(json, FileAccess.READ)
	var ps = load(scene)
	if f == null or ps == null:
		push_warning("[campus] no export yet for %s" % scene)
		return null
	var d : Node3D = ps.instantiate()
	d.grass_material = _grass_mat
	d.build_ground = false                          # the campus lays the ground round its own terrain (see _build_bounds)
	var md : Dictionary = JSON.parse_string(f.get_as_text())
	var o := _w(float(md["origin_map"][0]), float(md["origin_map"][1]))
	d.position = Vector3(o.x, 0.0, o.y)
	add_child(d)
	return d


## The re-layout's new roads (world metres in the plan) join the map's roads BEFORE grading / ribbons / wall gates,
## so they are graded, drawn, on-road-tested and open the campus wall where they cross it like any exported road.
func _load_plan() -> void:
	var f := FileAccess.open(PLAN_PATH, FileAccess.READ)
	if f == null:
		return
	_plan = JSON.parse_string(f.get_as_text())
	for r in _plan.get("roads", []):
		var pts : Array = []
		for p in r["pts"]:
			pts.append([float(p[0]) / M_PER_UNIT + _cx, float(p[1]) / M_PER_UNIT + _cy])
		var road := {"kind": str(r["kind"]), "pts": pts}
		if r.has("hw"):
			road["hw"] = float(r["hw"])
		_data["roads"].append(road)

func _load_tuning() -> void:
	var f := FileAccess.open(TUNING_PATH, FileAccess.READ)
	if f == null:
		return
	var t = JSON.parse_string(f.get_as_text())
	if not (t is Dictionary):
		return
	road_lift = float(t.get("road_lift", road_lift))
	decal_lift = float(t.get("decal_lift", decal_lift))
	ground_drop = float(t.get("ground_drop", ground_drop))
	cam_near = float(t.get("cam_near", cam_near))
	cam_far = float(t.get("cam_far", cam_far))

## the street districts + re-layout areas (their streets, lots, plazas) stand decal_lift above the ground sheets
func _apply_decal_lift() -> void:
	for d in [mill, main_st] + plan_areas:
		if d != null and is_instance_valid(d):
			d.position.y += decal_lift

func _apply_camera_tuning() -> void:
	if _van == null or not is_instance_valid(_van):
		return
	var cam = _van.get("_camera")
	if cam is Camera3D:
		(cam as Camera3D).near = cam_near
		(cam as Camera3D).far = cam_far

## The Empty Space Bot's fill (tools/empty_space_bot.gd -> data/campus/empty_fill.json, user 2026-11-02 "make the
## empty spaces feel less empty"): groves, shrubs, flower patches, rock groups, picnic tables + benches. One
## low-poly MultiMesh per part (chunked by _split_multimeshes); trunks, rocks, tables and benches are solid.
const FILL_PATH := "res://data/campus/empty_fill.json"
func _build_empty_fill() -> void:
	var f := FileAccess.open(FILL_PATH, FileAccess.READ)
	if f == null:
		return
	var props : Array = (JSON.parse_string(f.get_as_text()) as Dictionary).get("props", [])
	if props.is_empty():
		return
	var mat := func(c: Color) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		return m
	var cyl := func(r0: float, r1: float, h: float, seg: int) -> CylinderMesh:
		var cm := CylinderMesh.new()
		cm.top_radius = r0; cm.bottom_radius = r1; cm.height = h; cm.radial_segments = seg; cm.rings = 0
		return cm
	var sph := func(r: float, h: float, seg: int) -> SphereMesh:
		var sm := SphereMesh.new()
		sm.radius = r; sm.height = h; sm.radial_segments = seg; sm.rings = maxi(3, seg / 2)
		return sm
	var box := func(s: Vector3) -> BoxMesh:
		var bm := BoxMesh.new()
		bm.size = s
		return bm
	# part = [mesh, colour, local offset]; one MultiMesh per (kind, part)
	var wood : Color = Color(0.42, 0.27, 0.13)
	var parts := {
		"tree_leafy": [[cyl.call(0.2, 0.3, 3.0, 6), Color(0.30, 0.18, 0.08), Vector3(0, 1.5, 0)], [sph.call(2.5, 4.6, 9), Color(0.18, 0.43, 0.15), Vector3(0, 4.4, 0)]],
		"tree_pine": [[cyl.call(0.18, 0.26, 2.6, 6), Color(0.30, 0.18, 0.08), Vector3(0, 1.3, 0)], [cyl.call(0.0, 2.2, 6.5, 8), Color(0.07, 0.30, 0.12), Vector3(0, 5.0, 0)]],
		"shrub": [[sph.call(0.9, 1.2, 7), Color(0.20, 0.38, 0.14), Vector3(0, 0.45, 0)]],
		"flowers": [[sph.call(0.55, 0.45, 6), Color(0.22, 0.45, 0.16), Vector3(0, 0.15, 0)], [sph.call(0.38, 0.3, 6), Color(0.92, 0.35, 0.55), Vector3(0.15, 0.35, 0.1)], [sph.call(0.28, 0.25, 6), Color(0.98, 0.82, 0.20), Vector3(-0.25, 0.32, -0.15)]],
		"rock": [[sph.call(1.0, 1.1, 7), Color(0.52, 0.51, 0.48), Vector3(0, 0.25, 0)]],
		"picnic": [[box.call(Vector3(1.9, 0.08, 0.8)), wood, Vector3(0, 0.75, 0)], [box.call(Vector3(1.9, 0.06, 0.3)), wood, Vector3(0, 0.45, 0.6)],
			[box.call(Vector3(1.9, 0.06, 0.3)), wood, Vector3(0, 0.45, -0.6)], [box.call(Vector3(0.1, 0.75, 1.5)), wood, Vector3(0.75, 0.37, 0)], [box.call(Vector3(0.1, 0.75, 1.5)), wood, Vector3(-0.75, 0.37, 0)]],
		"bench": [[box.call(Vector3(1.8, 0.06, 0.45)), wood, Vector3(0, 0.45, 0)], [box.call(Vector3(1.8, 0.4, 0.05)), wood, Vector3(0, 0.75, -0.2)], [box.call(Vector3(0.08, 0.45, 0.45)), Color(0.1, 0.1, 0.1), Vector3(0.8, 0.22, 0)], [box.call(Vector3(0.08, 0.45, 0.45)), Color(0.1, 0.1, 0.1), Vector3(-0.8, 0.22, 0)]],
	}
	var xfs := {}
	for k in parts:
		xfs[k] = []
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for p in props:
		var k : String = p["k"]
		if not parts.has(k):
			continue
		var w := Vector2(p["p"][0], p["p"][1])
		if _on_road(w):
			continue                                   # roads may have moved since the bot ran
		var s : float = float(p["s"])
		var y := _hworld(w.x, w.y)
		var xf := Transform3D(Basis(Vector3.UP, float(p["yaw"])).scaled(Vector3(s, s, s)), Vector3(w.x, y - 0.05, w.y))
		xfs[k].append(xf)
		var shape : Shape3D = null
		var at := Vector3(w.x, y + 1.0, w.y)
		match k:
			"tree_leafy", "tree_pine":
				var c := CylinderShape3D.new(); c.radius = 0.4 * s; c.height = 3.0; shape = c; at.y = y + 1.5
			"rock":
				var c2 := SphereShape3D.new(); c2.radius = 0.9 * s; shape = c2; at.y = y + 0.2
			"picnic", "bench":
				var b := BoxShape3D.new(); b.size = Vector3(1.9, 0.9, 1.5 if k == "picnic" else 0.5); shape = b; at.y = y + 0.45
		if shape != null:
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.transform = Transform3D(Basis(Vector3.UP, float(p["yaw"])), at)
			body.add_child(cs)
	var count := 0
	for k in parts:
		var lst : Array = xfs[k]
		if lst.is_empty():
			continue
		for part in parts[k]:
			var mm := _mm(part[0], lst.size())
			for i in lst.size():
				mm.set_instance_transform(i, (lst[i] as Transform3D) * Transform3D(Basis(), part[2]))
			var mi := MultiMeshInstance3D.new()
			mi.name = "Fill_" + k
			mi.multimesh = mm
			mi.material_override = mat.call(part[1])
			add_child(mi)
		count += lst.size()
	print("[campus] empty-space fill: %d props" % count)

## Road ends (world xz) that don't meet another road — for the probe + _connect_dead_ends (user 2026-11-02).
func dead_ends() -> Array:
	var polys : Array = []
	for r in _data["roads"]:
		var pts : Array = []
		for p in r["pts"]:
			pts.append(_w(float(p[0]), float(p[1])))
		polys.append([pts, float(r.get("hw", ROAD_HW.get(str(r["kind"]), 4.5))), str(r["kind"])])
	var bparts : Array = []
	for b in _data["buildings"]:
		for poly in _part_polys(b.get("parts", [])):
			var w : PackedVector2Array = []
			for q in poly:
				w.append(_w(q.x, q.y))
			bparts.append([w, str(b["name"])])
	var wall : Array = []
	for p in _data["boundary"]:
		wall.append(_w(float(p[0]), float(p[1])))
	var out : Array = []
	for i in polys.size():
		var pts : Array = polys[i][0]
		if pts.size() < 2:
			continue
		if (pts[0] as Vector2).distance_to(pts.back()) < 1.0:
			continue                                  # a closed walkway loop round a building, not a dead end
		for e in [pts[0], pts.back()]:
			var joined := false
			for j in polys.size():
				if j == i:
					continue
				var pj : Array = polys[j][0]
				for k in range(pj.size() - 1):
					if Geometry2D.get_closest_point_to_segment(e, pj[k], pj[k + 1]).distance_to(e) < float(polys[j][1]) + 3.0:
						joined = true
						break
				if joined:
					break
			if joined:
				continue
			var wall_d := INF
			for k in wall.size():
				wall_d = minf(wall_d, Geometry2D.get_closest_point_to_segment(e, wall[k], wall[(k + 1) % wall.size()]).distance_to(e))
			var major_d := INF
			var major_p := Vector2.ZERO
			for j in polys.size():
				if not (polys[j][2] in ["main", "major"]):
					continue
				var pj : Array = polys[j][0]
				for k in range(pj.size() - 1):
					var q := Geometry2D.get_closest_point_to_segment(e, pj[k], pj[k + 1])
					if q.distance_to(e) < major_d:
						major_d = q.distance_to(e)
						major_p = q
			var near_b := ""
			for bp in bparts:
				var poly : PackedVector2Array = bp[0]
				for k in poly.size():
					if Geometry2D.get_closest_point_to_segment(e, poly[k], poly[(k + 1) % poly.size()]).distance_to(e) < 15.0:
						near_b = bp[1]
						break
				if near_b != "":
					break
			var any_d := INF
			var any_p := Vector2.ZERO
			for j in polys.size():
				if j == i: continue
				var pj2 : Array = polys[j][0]
				for k in range(pj2.size() - 1):
					var q2 := Geometry2D.get_closest_point_to_segment(e, pj2[k], pj2[k + 1])
					if q2.distance_to(e) < any_d:
						any_d = q2.distance_to(e)
						any_p = q2
			out.append({"w": e, "kind": polys[i][2], "wall_d": wall_d, "major_d": major_d, "major_p": major_p, "any_d": any_d, "any_p": any_p, "building": near_b})
	return out

## The map export left a few 2-point 'main'/'major' STUBS out past the ring road — bits of roads that once ran off
## the map, now cut off by the tight edge and joined to nothing at either end (the road map showed them as
## islands, 2026-11-02). Drop them.
func _drop_stubs() -> void:
	var ends : Dictionary = {}
	for e in dead_ends():
		ends[Vector2i(roundi((e["w"] as Vector2).x), roundi((e["w"] as Vector2).y))] = true
	var keep : Array = []
	var dropped := 0
	for r in _data["roads"]:
		var pts : Array = r["pts"]
		if str(r["kind"]) in ["main", "major"] and pts.size() == 2:
			var a := _w(float(pts[0][0]), float(pts[0][1]))
			var b := _w(float(pts[1][0]), float(pts[1][1]))
			if a.distance_to(b) < 60.0 and ends.has(Vector2i(roundi(a.x), roundi(a.y))) and ends.has(Vector2i(roundi(b.x), roundi(b.y))):
				dropped += 1
				continue
		keep.append(r)
	_data["roads"] = keep
	if dropped > 0:
		print("[campus] dropped %d orphan road stubs" % dropped)

## Campus walks that stop at the wall (the generator clipped them just inside) carry on through to the ring road;
## crossing the wall line opens a gateway there like any road does.
func _connect_dead_ends() -> void:
	var n := 0
	for e in dead_ends():
		if not (str(e["kind"]) in ["minor", "street"]) or str(e["building"]) != "":
			continue
		var a : Vector2 = e["w"]
		var b : Vector2
		if float(e["wall_d"]) <= 60.0 and float(e["major_d"]) <= 90.0:
			b = e["major_p"]                              # by the wall: on through to the ring road
		elif float(e["any_d"]) <= (70.0 if str(e["kind"]) == "minor" else 40.0):
			b = e["any_p"]                                # a walk that stopped on a lawn: join the nearest road
		else:
			continue
		_data["roads"].append({"kind": str(e["kind"]), "pts": [[a.x / M_PER_UNIT + _cx, a.y / M_PER_UNIT + _cy], [b.x / M_PER_UNIT + _cx, b.y / M_PER_UNIT + _cy]]})
		n += 1
	if n > 0:
		print("[campus] joined %d dead-end walks to the road network" % n)

## user 2026-11-02 "the roundabout needs things in the middle to drive around": every ring road in the plan gets a
## raised island — a stone kerb, a lawn, a brick planter with a lamp-post cluster and a flag — and it's solid.
func _build_roundabout_islands() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.62, 0.60, 0.56)
	var lawn := StandardMaterial3D.new()
	lawn.albedo_color = Color(0.22, 0.42, 0.17)
	var brick := StandardMaterial3D.new()
	brick.albedo_color = Color(0.52, 0.20, 0.13)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.06, 0.06, 0.07)
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(1.0, 0.92, 0.7)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.85, 0.5)
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color(0.17, 0.42, 0.14)
	var n := 0
	for r in _plan.get("roads", []):
		if str(r["kind"]) != "ring" or not r.has("island"):
			continue
		var c := Vector2(r["island"][0], r["island"][1])
		var ri : float = float(r["island_r"]) - 0.4
		var y := _hworld(c.x, c.y)
		var root := Node3D.new()
		root.name = "RoundaboutIsland"
		root.position = Vector3(c.x, y, c.y)
		add_child(root)
		var parts := [[ri, 0.30, stone, 0.15], [ri - 0.5, 0.36, lawn, 0.18], [2.6, 0.9, brick, 0.45], [2.4, 0.3, leaf, 0.98]]
		for p in parts:
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = p[0]; cm.bottom_radius = p[0]; cm.height = p[1]; cm.radial_segments = 32; cm.rings = 0
			mi.mesh = cm
			mi.position.y = p[3]
			mi.material_override = p[2]
			root.add_child(mi)
		var tree := MeshInstance3D.new()                       # a round-headed tree in the planter
		var sm := SphereMesh.new()
		sm.radius = 2.3; sm.height = 4.2; sm.radial_segments = 10; sm.rings = 6
		tree.mesh = sm
		tree.position.y = 4.4
		tree.material_override = leaf
		root.add_child(tree)
		var trunk := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.2; tm.bottom_radius = 0.28; tm.height = 2.6; tm.radial_segments = 6; tm.rings = 0
		trunk.mesh = tm
		trunk.position.y = 2.2
		trunk.material_override = brick
		root.add_child(trunk)
		for k in 4:                                             # four lamp posts round the planter
			var a := TAU * k / 4.0 + PI / 4.0
			var lp := Vector3(cos(a), 0, sin(a)) * (ri - 1.4)
			var post := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.top_radius = 0.06; pm.bottom_radius = 0.1; pm.height = 3.4; pm.radial_segments = 6; pm.rings = 0
			post.mesh = pm
			post.position = lp + Vector3(0, 1.7, 0)
			post.material_override = iron
			root.add_child(post)
			var globe := MeshInstance3D.new()
			var gm := SphereMesh.new()
			gm.radius = 0.25; gm.height = 0.5; gm.radial_segments = 8; gm.rings = 4
			globe.mesh = gm
			globe.position = lp + Vector3(0, 3.5, 0)
			globe.material_override = lamp
			root.add_child(globe)
		var body := StaticBody3D.new()                         # solid: you drive AROUND it
		body.collision_layer = 1 | 4
		body.collision_mask = 0
		body.add_to_group("wall")
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = ri; cyl.height = 3.0
		cs.shape = cyl
		cs.position.y = 1.2
		body.add_child(cs)
		root.add_child(body)
		n += 1
	if n > 0:
		print("[campus] %d roundabout islands" % n)

func _build_plan_areas() -> void:
	if _plan.is_empty():
		return
	_build_roundabout_islands()
	var src = load("res://scripts/logistics/heights_plan_area.gd")
	for pair in [["union_hill", "build_union_hill"], ["stadium", "build_stadium"], ["campus", "build_campus"]]:
		if not _plan.has(pair[0]):
			continue
		var a : Node3D = src.new()
		a.campus = self
		add_child(a)
		a.call(pair[1], _plan[pair[0]])
		plan_areas.append(a)

## The tight edge (plan "edge" loops): an invisible wall just outside each loop and a belt of trees beyond it.
func _build_plan_edge() -> void:
	for w in _plan.get("edge_walls", []):
		_wall(Vector2(w[0][0], w[0][1]), Vector2(w[1][0], w[1][1]), -20.0, 80.0)
	var spots : Array = []
	for t in _plan.get("edge_trees", []):
		var p := Vector2(t[0], t[1])
		var on_road := false                       # user 2026-11-02: "by the stadium the road has trees in it"
		for o in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
			if _on_road(p + o):
				on_road = true
		if not on_road:
			spots.append(Vector3(p.x, _hworld(p.x, p.y), p.y))
	_edge_barricades()
	if spots.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var leaf := SphereMesh.new()
	leaf.radius = 2.8; leaf.height = 5.0; leaf.radial_segments = 8; leaf.rings = 4
	var pine := CylinderMesh.new()
	pine.top_radius = 0.0; pine.bottom_radius = 2.6; pine.height = 7.5; pine.radial_segments = 7; pine.rings = 0
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.22; trunk.bottom_radius = 0.34; trunk.height = 3.2; trunk.radial_segments = 5; trunk.rings = 0
	var parts := [[trunk, Color(0.30, 0.18, 0.08), []], [leaf, Color(0.17, 0.42, 0.14), []], [pine, Color(0.07, 0.30, 0.12), []]]
	for i in spots.size():
		var s : Vector3 = spots[i]
		var k := rng.randf_range(0.9, 1.5)
		parts[0][2].append(Transform3D(Basis().scaled(Vector3(k, k, k)), s + Vector3(0, 1.5 * k, 0)))
		if i % 3 == 0:
			parts[2][2].append(Transform3D(Basis().scaled(Vector3(k, k, k)), s + Vector3(0, 5.2 * k, 0)))
		else:
			parts[1][2].append(Transform3D(Basis().scaled(Vector3(k, k, k)), s + Vector3(0, 4.6 * k, 0)))
	for pr in parts:
		var mm := _mm(pr[0], (pr[2] as Array).size())
		for i in (pr[2] as Array).size():
			mm.set_instance_transform(i, pr[2][i])
		var mi := MultiMeshInstance3D.new()
		mi.name = "EdgeTrees"
		mi.multimesh = mm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = pr[1]
		mi.material_override = mat
		add_child(mi)


## Where a road runs out through the tight edge, it ends at a striped ROAD CLOSED barricade (the invisible edge wall
## already stops the car there) instead of running into the tree belt.
func _edge_barricades() -> void:
	var spots : Array = []                         # [Vector2 point, Vector2 wall direction]
	for w in _plan.get("edge_walls", []):
		var a := Vector2(w[0][0], w[0][1])
		var b := Vector2(w[1][0], w[1][1])
		var L := a.distance_to(b)
		var s := 0.0
		while s <= L:
			var p := a.lerp(b, s / maxf(L, 0.01))
			if _on_road(p):
				var dup := false
				for sp in spots:
					if (sp[0] as Vector2).distance_to(p) < 14.0:
						dup = true
				if not dup:
					spots.append([p, (b - a).normalized()])
			s += 2.0
	if spots.is_empty():
		return
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.85, 0.12, 0.08)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.95, 0.95, 0.92)
	var leg := StandardMaterial3D.new()
	leg.albedo_color = Color(0.2, 0.2, 0.22)
	for sp in spots:
		var p : Vector2 = sp[0]
		var dir : Vector2 = sp[1]
		var y := _hworld(p.x, p.y)
		var yaw := atan2(dir.x, dir.y)
		var root := Node3D.new()
		root.name = "RoadClosed"
		root.position = Vector3(p.x, y, p.y)
		root.rotation.y = yaw
		add_child(root)
		var width := 16.0
		for k in 8:                                # striped boards, two rows
			for row in 2:
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.12, 0.28, width / 8.0)
				mi.mesh = bm
				mi.position = Vector3(0, 0.75 + row * 0.42, -width * 0.5 + (k + 0.5) * width / 8.0)
				mi.material_override = red if (k + row) % 2 == 0 else white
				root.add_child(mi)
		for k in 5:
			var lg := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.1, 1.3, 0.1)
			lg.mesh = lm
			lg.position = Vector3(0, 0.65, -width * 0.5 + k * width / 4.0)
			lg.material_override = leg
			root.add_child(lg)
	print("[campus] %d road-closed barricades at the edge" % spots.size())

func _build_bounds() -> void:
	var half : float = (_n - 1) * 0.5 * _step * M_PER_UNIT - 4.0
	var c0 := _w(_x0 + (_n - 1) * 0.5 * _step, _y0 + (_n - 1) * 0.5 * _step)
	var r := Rect2(c0 - Vector2(half, half), Vector2(half, half) * 2.0)
	for d in [mill, main_st]:                                  # the drivable area grows to take in the districts
		if d != null and d.bbox.size != Vector2.ZERO:
			r = r.merge(Rect2(d.bbox.position + Vector2(d.position.x, d.position.z), d.bbox.size).grow(40.0))
	for loop in _plan.get("edge", []):                         # ...and the re-layout's edge (Union Hill, the stadium)
		for p in loop:
			r = r.expand(Vector2(p[0], p[1]))
	if not _plan.get("edge", []).is_empty():
		r = r.grow(60.0)                                       # ground under the edge tree belt
	# flat grass (+ floor collision) everywhere inside the bounds that the terrain square doesn't cover; never laid
	# OVER the terrain, whose pond dips below zero
	var sq := Rect2(c0 - Vector2(half + 4.0, half + 4.0), Vector2(half + 4.0, half + 4.0) * 2.0)
	var strips : Array = [
		Rect2(r.position.x, r.position.y, r.size.x, sq.position.y - r.position.y),
		Rect2(r.position.x, sq.end.y, r.size.x, r.end.y - sq.end.y),
		Rect2(r.position.x, sq.position.y, sq.position.x - r.position.x, sq.size.y),
		Rect2(sq.end.x, sq.position.y, r.end.x - sq.end.x, sq.size.y)]
	for st in strips:
		if st.size.x > 0.5 and st.size.y > 0.5:
			_ground_strip(st)
	_build_plan_edge()
	var a := r.position
	var b := r.end
	_wall(Vector2(a.x, a.y), Vector2(b.x, a.y), -20.0, 80.0)
	_wall(Vector2(a.x, b.y), Vector2(b.x, b.y), -20.0, 80.0)
	_wall(Vector2(a.x, a.y), Vector2(a.x, b.y), -20.0, 80.0)
	_wall(Vector2(b.x, a.y), Vector2(b.x, b.y), -20.0, 80.0)


## perf (2026-10-09): every campus-wide MultiMesh (trees, poles, rocks, seat walls, the wall bays) was ONE node, so
## all 1600 trees / 600 wall bays were drawn every frame wherever the car was. Split each into a grid of chunks that
## drop out beyond MM_RANGE (and give small props no shadow), so only the neighbourhood around the car is drawn.
const MM_CELL : float = 120.0
const MM_RANGE : float = 420.0
func _split_multimeshes() -> void:
	var n_in := 0; var n_out := 0
	for mmi in get_children():
		if not (mmi is MultiMeshInstance3D) or mmi.multimesh == null:
			continue
		var mm : MultiMesh = mmi.multimesh
		if mm.instance_count < 8:
			continue
		var cells := {}
		for i in mm.instance_count:
			var xf := mm.get_instance_transform(i)
			var key := Vector2i(floori(xf.origin.x / MM_CELL), floori(xf.origin.z / MM_CELL))
			if not cells.has(key): cells[key] = []
			cells[key].append(xf)
		var aabb := mm.mesh.get_aabb() if mm.mesh else AABB()
		var small : bool = aabb.size.length() < 3.0
		for key in cells:
			var lst : Array = cells[key]
			var cm := MultiMesh.new()
			cm.transform_format = MultiMesh.TRANSFORM_3D
			cm.mesh = mm.mesh
			cm.instance_count = lst.size()
			for i in lst.size():
				cm.set_instance_transform(i, lst[i])
			var ci := MultiMeshInstance3D.new()
			ci.name = "%s_%d_%d" % [mmi.name, key.x, key.y]
			ci.multimesh = cm
			ci.material_override = mmi.material_override
			ci.visibility_range_end = MM_RANGE
			ci.visibility_range_end_margin = 40.0
			ci.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if small:
				ci.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(ci)
			n_out += 1
		remove_child(mmi)
		mmi.queue_free()
		n_in += 1
	print("[campus] perf: split %d multimeshes into %d chunks" % [n_in, n_out])


## first sight of a district = shaders / brick textures uploaded mid-drive (a 0.1-0.4 s hitch). While loading, aim a
## camera down at each district with draw distances lifted, for a few frames, so it all happens now.
func warm_up() -> void:
	var targets : Array = []
	for d in [mill, main_st]:
		if d != null:
			targets.append(d.to_global(Vector3(d.bbox.get_center().x, 0, d.bbox.get_center().y)))
	if targets.is_empty():
		return
	var saved := {}
	for gi in find_children("*", "GeometryInstance3D", true, false):
		if gi.visibility_range_end > 0.0:
			saved[gi] = gi.visibility_range_end
			gi.visibility_range_end = 0.0
	var prev : Camera3D = get_viewport().get_camera_3d()
	var cam := Camera3D.new()
	cam.far = 3000.0
	add_child(cam)
	for t in targets:
		cam.look_at_from_position(t + Vector3(0, 350, 260), t, Vector3.UP)
		cam.make_current()
		for i in 3:
			await get_tree().process_frame
	for gi in saved:
		if is_instance_valid(gi): gi.visibility_range_end = saved[gi]
	cam.queue_free()
	if prev != null and is_instance_valid(prev):
		prev.make_current()


func _ground_strip(rc: Rect2) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = rc.size + Vector2(0.4, 0.4)                    # a hair of overlap with the terrain edge
	mi.mesh = pm
	mi.position = Vector3(rc.get_center().x, -ground_drop, rc.get_center().y)
	mi.material_override = _grass_mat
	add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(rc.size.x + 0.4, 1.0, rc.size.y + 0.4)
	cs.shape = bx
	cs.position = Vector3(rc.get_center().x, -0.51, rc.get_center().y)
	body.add_child(cs)
	add_child(body)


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


# ── van, HUD, pause ──────────────────────────────────────────────────────────
func _spawn_van(at: Vector3 = Vector3.INF, yaw: float = INF) -> void:
	if _van != null and is_instance_valid(_van):
		_van.queue_free()
	var vt = VDB.at(_vehicle_index)
	var dv = load("res://scripts/logistics/delivery_vehicle.gd").new(vt.display_name)
	var drv = get_node_or_null("/root/DeliveryRoutes")
	if drv:
		drv.van_vehicle = _vehicle_index      # the car you deliver in — remembered for the next drive + packing at the car
	_van = load("res://scripts/logistics/delivery_van_3d.gd").new()
	_van.vehicle = dv
	var p : Vector3 = _start if at == Vector3.INF else at
	_van.position = Vector3(p.x, _hworld(p.x, p.z) + 1.5, p.z)
	_van.rotation.y = _start_yaw if yaw == INF else yaw
	_van.process_mode = Node.PROCESS_MODE_PAUSABLE
	_van.stick_to_ground = true                   # wheels follow the hill instead of floating off crests
	add_child(_van)
	_van.reset_physics_interpolation()            # a spawn is a teleport: don't smear it
	_apply_camera_tuning()

func _reset_van() -> void:
	_spawn_van()

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(22, 18)
	_hud.add_theme_font_size_override("font_size", 20)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hud)

func _process(_delta: float) -> void:
	if _van == null or not is_instance_valid(_van):
		return
	if _van.position.y < -40.0:
		_reset_van()
		return
	var p2 := Vector2(_van.position.x, _van.position.z)
	_van.on_grass = not _on_road(p2)
	_van.on_dirt = false
	var mph : float = Vector3(_van.velocity.x, 0, _van.velocity.z).length() * 2.23694
	var boost : int = int(_van.get("boost") * 100.0) if _van.get("boost") != null else 0
	var flags : String = ""
	if _van.get("drifting"):
		flags += "  DRIFT!"
	_hud.text = "BLUFFSIDE COLLEGE · The Heights test zone\n%s\n%.0f mph   boost %d%%%s\n%s\n[1-9] vehicle   [R] reset   START/Esc pause" % [
		VDB.at(_vehicle_index).display_name, mph, boost, flags, ("on road" if not _van.on_grass else "on grass")]

func _index_segments() -> void:
	for idx in _segs.size():
		var a : Vector2 = _segs[idx][0]
		var b : Vector2 = _segs[idx][1]
		var pad : float = float(_segs[idx][2]) + 2.0
		var c0 := Vector2i(floori((minf(a.x, b.x) - pad) / SEG_CELL), floori((minf(a.y, b.y) - pad) / SEG_CELL))
		var c1 := Vector2i(floori((maxf(a.x, b.x) + pad) / SEG_CELL), floori((maxf(a.y, b.y) + pad) / SEG_CELL))
		for cx in range(c0.x, c1.x + 1):
			for cy in range(c0.y, c1.y + 1):
				var key := Vector2i(cx, cy)
				if not _seg_grid.has(key):
					_seg_grid[key] = []
				_seg_grid[key].append(idx)

var paved : Array = []                       # Rect2s / polygons that drive like road (stadium lots + plaza, campus lot; 2026-11)

func _on_road(p: Vector2) -> bool:
	for r in paved:
		if (r is Rect2 and (r as Rect2).has_point(p)) or (r is PackedVector2Array and Geometry2D.is_point_in_polygon(p, r)):
			return true
	var key := Vector2i(floori(p.x / SEG_CELL), floori(p.y / SEG_CELL))
	for idx in _seg_grid.get(key, []):
		var s : Array = _segs[idx]
		var a : Vector2 = s[0]
		var b : Vector2 = s[1]
		var ab : Vector2 = b - a
		var t : float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if p.distance_to(a + ab * t) < float(s[2]) + 1.5:
			return true
	return false

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if _paused:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_R:
				_reset_van()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
				_vehicle_index = clampi(e.keycode - KEY_1, 0, VDB.all_types().size() - 1)
				var here : Vector3 = _van.position if _van != null and is_instance_valid(_van) else _start
				var yaw : float = _van.rotation.y if _van != null and is_instance_valid(_van) else _start_yaw
				_spawn_van(here, yaw)

func _build_pause_menu() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 10
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_layer.visible = false
	add_child(_pause_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-150, -170)
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 10)
	_pause_layer.add_child(box)
	var title := Label.new()
	title.text = "PAUSED — Bluffside College"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	box.add_child(title)
	_resume_btn = _menu_button("Resume", box)
	_resume_btn.pressed.connect(_toggle_pause)
	_menu_button("📷  Camera  (K)", box).pressed.connect(func():
		_toggle_pause()
		if PhotoCamera3D.car_available(get_tree()):
			PhotoCamera3D.open_car(get_tree()))
	_menu_button("Reset Car", box).pressed.connect(func(): _toggle_pause(); _reset_van())
	_menu_button("Custom Gauges", box).pressed.connect(func(): _open_gauge_style(box))
	if get_node_or_null("DeliveryRoute") != null or (get_node_or_null("/root/DeliveryRoutes") != null and not get_node("/root/DeliveryRoutes").drivable_stops("the_heights").is_empty()):
		_menu_button("🧪 Restart today's deliveries (same load)", box).pressed.connect(func():
			var rd = get_node_or_null("DeliveryRoute")
			if rd and rd.has_method("restart_run"):
				get_tree().paused = false
				rd.restart_run())
	_menu_button("Test Track", box).pressed.connect(func(): _go("res://scenes/delivery_test_track_3d.tscn"))
	_menu_button("New Heights", box).pressed.connect(func(): _go("res://scenes/new_heights.tscn"))
	_menu_button("The New Heights 2.0 Remake", box).pressed.connect(func(): _go("res://scenes/heights2.tscn"))
	_menu_button("Crystal Oasis", box).pressed.connect(func(): _go("res://scenes/crystal_oasis.tscn"))
	_menu_button("Exit to Parking Lot", box).pressed.connect(_exit_to_outside)

func _menu_button(text: String, box: Control) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 44)
	b.add_theme_font_size_override("font_size", 20)
	box.add_child(b)
	return b

func _toggle_pause() -> void:
	_paused = not _paused
	get_tree().paused = _paused
	_pause_layer.visible = _paused
	if _paused and _resume_btn:
		_resume_btn.grab_focus()

func _go(path: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)

func _exit_to_outside() -> void:
	get_tree().paused = false
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.has_method("go_to"):
		pm.go_to("res://scenes/outside.tscn", Vector2(1750, 1180))
	else:
		get_tree().change_scene_to_file("res://scenes/outside.tscn")

## NFSU2-style gauge customization (GaugeStylePanel) over the pause menu.
func _open_gauge_style(menu: Control) -> void:
	menu.visible = false
	var panel := GaugeStylePanel.new()
	_pause_layer.add_child(panel)
	panel.closed.connect(func():
		menu.visible = true
		if _resume_btn:
			_resume_btn.grab_focus())
