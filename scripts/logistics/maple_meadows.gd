# maple_meadows.gd: the Maple Meadows driving map. Red barns, corn and loose dirt roads, built from the same
# data/boroughs.json the Town Map is drawn from, so every street, shortcut and jump on the map is really here.
# The car, menus and daily delivery route are The Heights 2.0's (heights2.gd); this file only builds the place.
extends "res://scripts/logistics/heights2.gd"

const SIZE := Vector2(800, 500)          # from the middle to the edges (m)
const ROAD_Y := {"shortcut": 0.045, "local": 0.06, "main": 0.075}
const VERGE : float = 2.0                # loose dirt beside every road
const CELL : float = 16.0                # the roads are looked up in squares this big
## Shortcuts that aren't plain dirt: [what they're made of, what it is broken up by, every so many metres, for how long]
const GROUND := {
	"Miner's Cut": ["gravel", "", 1.0, 0.0], "Creek Bed": ["gravel", "water", 70.0, 14.0],
	"Piglet Path": ["dirt", "mud", 60.0, 26.0], "Sap Run": ["dirt", "mud", 90.0, 18.0], "Cattle Cut": ["dirt", "mud", 110.0, 16.0],
}
## What stands at each stop: [building, size, its half depth, sign on the wall: where, letter height, width, colour].
const PLACES := {
	"Lonely Cloud Brewing Co": ["BarnBrewery", 0.9, 9.0], "Barn Again Brewing": ["BarnBrewery", 1.0, 9.0], "Odd Chirping Brewing": ["BarnBrewery", 0.75, 9.0],
	"Feed Co-op": ["FeedCoop", 1.0, 8.0, Vector3(0, 4.65, 8.14), 1.0, 7.6, "fbf5f0"], "The Roadhouse": ["Roadhouse", 1.0, 8.0, Vector3(0, 4.5, 7.94), 0.9, 6.0, "fbf5f0"],
	"The Muddy Boot": ["Barn", 0.62, 9.0], "The Loose Gate": ["Barn", 0.7, 9.0], "The Crooked Furrow": ["Farmhouse", 1.0, 6.5],
	"The Hen and Barrel": ["Henhouse", 1.0, 5.0, Vector3(0, 3.6, 4.44), 0.7, 5.8, "a83c2c"], "Griddle and Silo": ["Roadhouse", 1.0, 8.0, Vector3(0, 4.5, 7.94), 0.9, 6.0, "fbf5f0"],
	"Sunday Table": ["Farmhouse", 1.1, 6.5], "The Harvest Stand": ["MarketStand", 1.0, 3.3, Vector3(0, 3.55, 3.33), 0.8, 6.8, "a83c2c"],
	"Maple Sugar Shack": ["SugarShack", 1.0, 4.5], "Grange Hall": ["GrangeHall", 1.0, 7.5],
}
const SIDE_BARNS := ["Lonely Cloud Brewing Co", "Barn Again Brewing", "Griddle and Silo", "Odd Chirping Brewing", "The Loose Gate"]      # they need a bigger yard
const EDGE : float = 4.0                 # the fence round the map is this far in
const HILL_WIDE : float = 66.0           # from the middle of a kit hill to its foot
const JUMP_UP : float = 7.0              # a jump's mound: metres up, along the top, and down
const JUMP_TOP : float = 2.5
const JUMP_DOWN : float = 5.0
const JUMP_HIGH : float = 1.5
const MAZE := Rect2(-263, 138, 96, 84)
const FAIR := Vector2(-375, 395)
const OVAL := Vector2(-660, 400)
const BRIDGE := Vector2(708.5, 52)       # the footbridge from the yard to the cave

var land : FarmLand = null
var ways : Array = []                    # BoroughMap.streets
var _b : Dictionary = {}
var _grid : Dictionary = {}              # square -> [[a, b, half, what it's made of, kind]]
var _keep : Array = []                   # [middle, radius]: no crops or trees here
var _forest : PackedVector2Array
var _yard : PackedVector2Array
var _mountain : PackedVector2Array
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if smooth_motion:
		get_tree().physics_interpolation = true
	get_tree().paused = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	title = "Maple Meadows"
	daily_map = "mm"
	_rng.seed = 12
	_b = BoroughMap.borough("maple_meadows")
	data = BoroughMap.drive_map("maple_meadows")
	ways = BoroughMap.streets(_b)
	_forest = BoroughMap.smooth(BoroughMap.points(_b["land"]["forest"]), true)
	_mountain = BoroughMap.smooth(BoroughMap.points(_b["land"]["mountain"]), true)
	_yard = BoroughMap.points(_b["land"]["yard"])
	_build_environment()
	land = FarmLand.new()
	land.name = "Land"
	land.hilly = true
	land.span = SIZE + Vector2(64, 64)
	land.hills = _b["land"]["hills"]
	add_child(land)
	_build_ground()
	_build_roads()
	for j in _b["jumps"]:
		_build_jump(j)
	_build_yard()
	_build_places()
	_build_fun()
	_build_signs()
	_plant()
	_build_edges()
	land.settle()                                     # everything is where it goes: shape the hills and put it all down
	_build_hud()
	_build_pause_menu()
	_find_start()
	var dr0 = get_node_or_null("/root/DeliveryRoutes")
	if dr0:
		_vehicle_index = clampi(int(dr0.van_vehicle), 0, VDB.all_types().size() - 1)
	_spawn_van()
	_start_route()


# ── ground and roads ─────────────────────────────────────────────────────────

## Late afternoon at harvest time: a low warm sun and a clear sky.
func _build_environment() -> void:
	super()
	for n in get_children():
		if n is WorldEnvironment:
			var sky : ProceduralSkyMaterial = n.environment.sky.sky_material
			sky.sky_top_color = Color(0.33, 0.56, 0.84)
			sky.sky_horizon_color = Color(0.86, 0.84, 0.74)
			sky.ground_horizon_color = Color(0.72, 0.74, 0.55)
			sky.ground_bottom_color = Color(0.62, 0.68, 0.42)
			n.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			n.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			n.environment.ambient_light_color = Color(0.72, 0.80, 0.95)
			n.environment.ambient_light_energy = 0.42
			n.environment.fog_light_color = Color(0.80, 0.80, 0.72)
			n.environment.fog_density = 0.00025
			n.environment.fog_sky_affect = 0.0
		elif n is DirectionalLight3D:
			n.rotation = Vector3(deg_to_rad(-40), deg_to_rad(-38), 0)
			n.light_color = Color(1.0, 0.92, 0.78)
			n.light_energy = 0.74


func _build_ground() -> void:
	for s in [-1.0, 1.0]:                             # the plain beyond the hills
		for box in [Rect2(-1250, -950 if s < 0 else 564, 2500, 386), Rect2(-1250 if s < 0 else 864, -564, 386, 1128)]:
			_plain(box)
	land.patch([_forest], "forest", 0.01)
	land.patch([_yard], "yard", 0.012)
	for w in _b["land"]["water"]:
		var line := BoroughMap.smooth(BoroughMap.points(w))
		land.wet(line, 12.0, 60.0)
		land.ribbon(line, 8.5, "verge", 0.02)
		land.ribbon(line, 6.0, "water", 0.03)
		_map_out(line, 6.0, "water", "water", 0.0)


func _plain(box: Rect2) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = PlaneMesh.new()
	mi.mesh.size = box.size
	mi.material_override = land.ground("grass").duplicate()
	mi.material_override.uv1_scale = Vector3(box.size.x / 6.0, box.size.y / 6.0, 1)
	mi.position = Vector3(box.get_center().x, 0, box.get_center().y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## The car, the beacons and the names over the doors all ask how high the ground is.
func _ground_y(x: float, z: float) -> float:
	return land.height(Vector2(x, z))


func _build_roads() -> void:
	for w in ways:
		var line : PackedVector2Array = w["line"]
		var kind : String = w["kind"]
		var y : float = ROAD_Y[kind]
		land.ribbon(line, w["half"] + VERGE, "verge", 0.035)
		for end in [line[0], line[line.size() - 1]]:
			land.disc(end, w["half"], "main" if kind == "main" else "dirt", y)
		var made : Array = GROUND.get(w["name"], ["main" if kind == "main" else "dirt", "", 1.0, 0.0])
		land.ribbon(line, w["half"], made[0], y)
		_map_out(line, w["half"] + 1.0, "dirt" if made[0] == "main" else made[0], kind, y)
		if kind != "main" and made[0] == "dirt":                  # the two ruts everyone drives in
			for side in [-1.3, 1.3]:
				land.ribbon(line, 0.32, "rut", y + 0.008, side)
		if made[1] != "":
			var at := 0.0
			var bit := PackedVector2Array()
			for i in line.size():
				at += line[i].distance_to(line[i - 1]) if i else 0.0
				if fposmod(at, made[2]) > made[2] - made[3] and i > 6 and i < line.size() - 6:
					bit.append(line[i])
				elif bit.size() > 1:
					land.ribbon(bit, w["half"] + 1.0, made[1], y + 0.012)
					_map_out(bit, w["half"] + 1.0, made[1], kind, y + 0.012)
					bit = PackedVector2Array()
				else:
					bit = PackedVector2Array()


## Remember what is where, so the car can ask what it's on.
func _map_out(line: PackedVector2Array, half: float, made: String, kind: String, over: float) -> void:
	for i in line.size() - 1:
		var bit := [line[i], line[i + 1], half, made, kind, over]
		var box := Rect2(line[i], Vector2.ZERO).expand(line[i + 1]).grow(half)
		var from := Vector2i((box.position / CELL).floor())
		var to := Vector2i((box.end / CELL).floor())
		for x in range(from.x, to.x + 1):
			for z in range(from.y, to.y + 1):
				_grid.get_or_add(Vector2i(x, z), []).append(bit)


## What the ground is made of: "dirt", "gravel", "mud", "water" or "" for grass. Where two cross, the top one counts.
func surface_at(p: Vector2) -> String:
	var best := ""
	var over := -1.0
	for bit in _grid.get(Vector2i((p / CELL).floor()), []):
		if bit[5] > over and p.distance_to(Geometry2D.get_closest_point_to_segment(p, bit[0], bit[1])) < bit[2]:
			best = bit[3]
			over = bit[5]
	return best


## Is it at least `gap` metres (up to 16) from every road and creek?
func clear_of_roads(p: Vector2, gap: float) -> bool:
	var mid := Vector2i((p / CELL).floor())
	for x in [-1, 0, 1]:
		for z in [-1, 0, 1]:
			for bit in _grid.get(mid + Vector2i(x, z), []):
				if p.distance_to(Geometry2D.get_closest_point_to_segment(p, bit[0], bit[1])) < bit[2] + gap:
					return false
	return true


func _feel_ground() -> void:
	var p := Vector2(_van.position.x, _van.position.z)
	var made := surface_at(p)
	_van.on_dirt = made != ""
	_van.on_grass = made == ""
	if made != "":
		_van.loose = made
	elif _van.is_on_floor() or _van.position.y < land.height(p) + 2.0:
		land.flatten(p)


func _ground_word() -> String:
	return "on grass" if _van.on_grass else "on " + _van.loose


func _spawn_van(at: Vector3 = Vector3.INF, yaw: float = INF) -> void:
	super(at, yaw)
	_van.rally = true


## R / Y: back on the nearest road, pointing along it.
func _reset_van() -> void:
	if _van == null or not is_instance_valid(_van):
		return _spawn_van()
	var near := BoroughMap.nearest(ways, Vector2(_van.position.x, _van.position.z))
	var fwd : Vector3 = -_van.global_transform.basis.z
	var way : Vector2 = near[2] * (1.0 if near[2].dot(Vector2(fwd.x, fwd.z)) >= 0.0 else -1.0)
	_spawn_van(Vector3(near[0].x, 0, near[0].y), atan2(-way.x, -way.y))


# ── jumps ────────────────────────────────────────────────────────────────────

## A dirt mound at each end, both ways: whichever you leave from throws you over to the other.
func _build_jump(j: Dictionary) -> void:
	var a := Vector2(j["from"][0], j["from"][1])
	var b := Vector2(j["to"][0], j["to"][1])
	var line : PackedVector2Array = ways.filter(func(w): return w["name"] == j["road"])[0]["line"]
	var gap := a.distance_to(b) - 2.0 * (JUMP_UP + JUMP_TOP)
	var out := (b - a).normalized() * 16.0
	land.level(a - out, 6.0, 65.0, INF, b + out)      # level from run-up to landing, so you always make it over
	for pair in [[a, b], [b, a]]:
		var foot : Vector2 = BoroughMap.nearest([{"line": line}], pair[0])[0]
		var dir : Vector2 = (BoroughMap.nearest([{"line": line}], pair[1])[0] - foot).normalized()
		_mound(foot, dir, gap)


func _mound(foot: Vector2, dir: Vector2, gap: float) -> void:
	var half : float = BoroughMap.HALF["shortcut"] + 1.0
	var side := [Vector2(0, 0), Vector2(JUMP_UP, JUMP_HIGH), Vector2(JUMP_UP + JUMP_TOP, JUMP_HIGH), Vector2(JUMP_UP + JUMP_TOP + JUMP_DOWN, 0)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corner := func(p: Vector3):
		st.set_uv(Vector2(p.x, p.z) / 6.0)
		st.add_vertex(p)
	var pts := PackedVector3Array()
	for i in 4:
		for x in [-half, half]:
			pts.append(Vector3(x, side[i].y + 0.02, -side[i].x))
	for i in 3:
		for k in [0, 2, 3, 0, 3, 1]:
			corner.call(pts[i * 2 + k])
	for x in [0, 1]:                                  # its two flanks
		for tri in [[0, 2, 4], [0, 4, 6]]:
			for k in (tri if x == 0 else [tri[0], tri[2], tri[1]]):
				corner.call(pts[k + x])
	st.generate_normals()
	var body := StaticBody3D.new()
	body.name = "Mound"
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = land.ground("rut")
	body.add_child(mi)
	var col := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	col.shape = shape
	body.add_child(col)
	body.position = Vector3(foot.x, 0, foot.y)
	body.rotation.y = atan2(-dir.x, -dir.y)
	add_child(body)
	land.sit(body)
	var lip := foot + dir * (JUMP_UP + 1.0)
	var area := Area3D.new()
	area.add_to_group("ramp")
	var acol := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(half * 2.0, 4.0, 2.0)
	acol.shape = box
	area.add_child(acol)
	area.position = Vector3(lip.x, 2.4, lip.y)
	area.rotation.y = body.rotation.y
	add_child(area)
	land.sit(area)
	area.body_entered.connect(_take_off.bind(dir, gap))
	for s in [-1.0, 1.0]:                             # bales mark the lip from a distance
		var p : Vector2 = lip + dir.orthogonal() * s * (half + 1.3)
		land.stand("RoundBale", p, body.rotation.y, 0.9)
		_keep.append([p, 6.0])


## Thrown just hard enough to reach the far mound, if you came at it with some speed. Landing on it doesn't count.
func _take_off(b: Node, dir: Vector2, gap: float) -> void:
	if not b.has_method("launch"):
		return
	var speed : float = dir.dot(Vector2(b.velocity.x, b.velocity.z))
	if speed < 6.0:
		return
	var hang : float = 1.0 / b.AIR_GRAVITY_UP + 1.0 / sqrt(b.AIR_GRAVITY_UP * b.AIR_GRAVITY_DOWN)      # seconds in the air for each m/s up
	var up := clampf((gap + 4.0) / (speed * hang), 3.5, 12.5)
	b.launch(1.0)
	b.velocity.y = up
	b._susp_vel = up
	b._jump_lock = up * hang * 0.85                   # or the pull that holds the car to the road drags it down halfway over


# ── buildings ────────────────────────────────────────────────────────────────

static func _facing(out: Vector2) -> float:
	return atan2(out.x, out.y)


func _way(p: Vector2, gap: float = 0.0) -> bool:
	for k in _keep:
		if p.distance_to(k[0]) < k[1] + gap:
			return false
	return true


## Your own ground, laid out like the yard you walk around: brewery, sour barn, malt house, creek, cave and forest.
func _build_yard() -> void:
	land.level(Vector2(618, 0), 82.0, 60.0, 0.0, Vector2(618, 70))
	land.level(Vector2(733, 50), 30.0, 40.0, 0.0)
	land.patch([PackedVector2Array([Vector2(576, 78), Vector2(638, 78), Vector2(638, 104), Vector2(616, 104), Vector2(616, 130), Vector2(606, 130), Vector2(606, 104), Vector2(576, 104)])], "gravel", 0.03)
	land.patch([PackedVector2Array([Vector2(552, 80), Vector2(570, 80), Vector2(570, 104), Vector2(552, 104)])], "soil", 0.03)
	var home := land.build("HomeBrewery", Vector2(598, 56), 0.0)
	land.words(home, _brewery_name(), Vector3(10, 4.45, 10.8), 0.8, "1b3342", 7.0)
	land.build("SourBarn", Vector2(652, 18), 0.0)
	land.build("MaltHouse", Vector2(656, 56), 0.0)
	land.ribbon(PackedVector2Array([Vector2(606, 72), Vector2(640, 72), Vector2(690, 56), Vector2(735, 50)]), 1.4, "verge", 0.034)
	land.build("FootBridge", BRIDGE, 0.0, 1.0, false)
	land.build("CaveMouth", Vector2(733, 50), 0.0)
	_keep.append([Vector2(733, 50), 34.0])
	for g in _b["gates"]:
		if g.has("path"):                            # the farm trail into the forest: a footpath
			land.ribbon(BoroughMap.smooth(BoroughMap.points(g["path"])), 1.4, "verge", 0.034)
	for run in [[Vector2(545, -60), Vector2(545, 112)], [Vector2(550, 114), Vector2(602, 114)], [Vector2(620, 114), Vector2(686, 114)]]:
		land.fence(run[0], run[1])


func _brewery_name() -> String:
	var gm = get_node_or_null("/root/GameManager")
	return str(gm.brewery_name) if gm and gm.get("brewery_name") else "Liquid Bliss"


## Every stop, set back from its own road with its front to it.
func _build_places() -> void:
	for s in _b["spots"]:
		if not PLACES.has(s["name"]):
			continue
		var made : Array = PLACES[s["name"]]
		var near := BoroughMap.nearest(ways, Vector2(s["at"][0], s["at"][1]))
		var out : Vector2 = (near[0] - Vector2(s["at"][0], s["at"][1])).normalized()
		var p : Vector2 = near[0] - out * (near[1]["half"] + 7.0 + made[2] * made[1])
		var along := out.orthogonal()
		land.level(p, 32.0 if s["name"] in SIDE_BARNS else 20.0, 60.0)
		var node := land.build(made[0], p, _facing(out), made[1])
		if made.size() > 3:
			land.words(node, s["name"], made[3], made[4], made[6], made[5])
		land.patch([PackedVector2Array([p + along * 13.0, p - along * 13.0, near[0] - along * 13.0, near[0] + along * 13.0])], "verge", 0.03)
		_keep.append([p, 24.0])
		_board(near[0] - out * (near[1]["half"] + 2.6) + along * 11.0, along, s["name"], 1.7)
		match s["name"]:
			"Lonely Cloud Brewing Co":
				_beside("Barn", p - along * 24.0 - out * 6.0, out, 1.25)
				_beside("Silo", p + along * 16.0 - out * 8.0, out, 1.0)
			"Barn Again Brewing", "Griddle and Silo":
				_beside("Silo", p + along * 14.0 - out * 2.0, out, 1.0)
			"Odd Chirping Brewing":
				_beside("Henhouse", p - along * 18.0, out, 0.6)
			"Sunday Table", "The Crooked Furrow":
				for i in 5:
					land.stand("SquareBale", p + out * 11.0 + along * (i * 1.6 - 9.0), _facing(out), 0.0)
			"The Loose Gate":
				land.fence(p + along * 8.0 + out * 8.0, p + along * 28.0 + out * 8.0)


func _beside(part: String, p: Vector2, out: Vector2, size: float) -> void:
	land.build(part, p, _facing(out), size)
	_keep.append([p, 14.0])


## A painted board square on to the traffic, with the words on both sides.
func _board(p: Vector2, along: Vector2, text: String, size: float) -> void:
	for turn in [0.0, PI]:
		var post := land.stand("SignPost", p + along * (0.1 if turn == 0.0 else -0.1), _facing(along) + turn, 0.0, size)
		land.words(post, text, Vector3(0, 2.0, 0.1), 0.62, "1b3342", 3.1)
	_keep.append([p, 5.0])


## A small board at both ends of every shortcut, and at the roads out of town.
func _build_signs() -> void:
	for w in ways:
		if w["kind"] != "shortcut":
			continue
		var line : PackedVector2Array = w["line"]
		for ends in [[line[0], line[5]], [line[line.size() - 1], line[line.size() - 6]]]:
			var along : Vector2 = (ends[0] - ends[1]).normalized()
			_board(ends[0] - along * 11.0 + along.orthogonal() * (w["half"] + 2.2), along, w["name"], 1.0)
	for g in _b["gates"]:
		if not g.has("path"):
			var at := Vector2(g["at"][0], g["at"][1])
			var inward := Vector2(0, -signf(at.y))
			_board(at + inward * 34.0 + Vector2(8.5, 0), inward, g["to"], 1.5)
	for w in ways:                                   # and a barrier where a road runs off the map
		for end in [w["line"][0], w["line"][w["line"].size() - 1]]:
			if absf(end.x) > SIZE.x - 5.0 or absf(end.y) > SIZE.y - 5.0:
				var inward := Vector2(-signf(end.x), 0) if absf(end.x) > SIZE.x - 5.0 else Vector2(0, -signf(end.y))
				land.stand("RoadEnd", end + inward * 5.0, _facing(inward))


# ── fun stops ────────────────────────────────────────────────────────────────

func _build_fun() -> void:
	land.level(Vector2(-640, 160), 12.0, 60.0)
	land.build("Windmill", Vector2(-640, 160), 0.0, 1.3)
	_keep.append([Vector2(-640, 160), 20.0])
	# the covered bridge stands where Creek Lane meets the water; its floor is the road
	var lane : PackedVector2Array = ways.filter(func(w): return w["name"] == "Creek Lane")[0]["line"]
	var creek := BoroughMap.smooth(BoroughMap.points(_b["land"]["water"][0]))
	for i in lane.size() - 1:
		for k in creek.size() - 1:
			var hit = Geometry2D.segment_intersects_segment(lane[i], lane[i + 1], creek[k], creek[k + 1])
			if hit != null:
				land.level(hit, 17.0, 45.0, 0.0)
				var yaw := _facing((lane[i] - lane[i + 1]).normalized())
				land.build("CoveredBridge", hit, yaw, 1.15, false)
				for s in [-1.0, 1.0]:
					land.barrier(hit + Vector2(4.95 * s, 0).rotated(-yaw), Vector3(0.4, 5.0, 23.0), yaw)
				_keep.append([hit, 16.0])
	_build_maze()
	land.level(FAIR, 52.0, 50.0)
	land.level(OVAL, 60.0, 50.0)
	land.build("Ferris", FAIR, 0.0)
	for t in [Vector2(-34, 6), Vector2(30, 14), Vector2(-14, 26), Vector2(44, -14)]:
		land.build("Tent", FAIR + t, 0.0)
	land.stand("RallyArch", Vector2(-385, 446), 0.0)
	land.patch([PackedVector2Array([FAIR + Vector2(-55, -25), FAIR + Vector2(60, -30), FAIR + Vector2(55, 42), FAIR + Vector2(-45, 46)])], "stubble", 0.02)
	_keep.append([FAIR, 74.0])
	var oval := PackedVector2Array()
	for i in 60:
		oval.append(OVAL + Vector2(cos(i * TAU / 60.0) * 56.0, sin(i * TAU / 60.0) * 34.0))
	land.ribbon(oval, 8.0, "dirt", 0.05, 0.0, true)
	var ring := oval.duplicate()
	ring.append(oval[0])
	_map_out(ring, 8.5, "dirt", "local", 0.05)
	_keep.append([OVAL, 74.0])
	for i in 6:                                       # they have right of way
		land.stand("Duck", Vector2(12 + i * 1.5, -372.5 + sin(i * 2.0) * 0.5), PI * 0.5)


## A corn maze with one way in from the shortcut and one out at the back. It's corn, so you can always cheat.
func _build_maze() -> void:
	var cell := 12.0
	var wide := int(MAZE.size.x / cell)
	var deep := int(MAZE.size.y / cell)
	var open := {}                                    # [square, next square] with no corn between
	var seen := {Vector2i(0, 0): true}
	var trail := [Vector2i(0, 0)]
	while not trail.is_empty():
		var here : Vector2i = trail.back()
		var next := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN].map(func(d): return here + d).filter(
			func(c): return c.x >= 0 and c.y >= 0 and c.x < wide and c.y < deep and not seen.has(c))
		if next.is_empty():
			trail.pop_back()
			continue
		var to : Vector2i = next[_rng.randi() % next.size()]
		open[[here, to]] = true
		open[[to, here]] = true
		seen[to] = true
		trail.append(to)
	open[[Vector2i(2, 0), Vector2i(2, -1)]] = true
	open[[Vector2i(wide - 2, deep - 1), Vector2i(wide - 2, deep)]] = true
	var across := PackedVector2Array()
	var down := PackedVector2Array()
	for x in wide:
		for z in deep:
			var c := Vector2i(x, z)
			var at := MAZE.position + Vector2(x, z) * cell
			for d in [Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN, Vector2i.RIGHT]:
				var outer : bool = d in [Vector2i.UP, Vector2i.LEFT] or (d == Vector2i.DOWN and z == deep - 1) or (d == Vector2i.RIGHT and x == wide - 1)
				if not outer or open.has([c, c + d]):
					continue
				for i in 4:
					for off in [-0.6, 0.6]:
						if d.x == 0:
							across.append(at + Vector2(1.5 + i * 3.0, (cell if d.y > 0 else 0.0) + off))
						else:
							down.append(at + Vector2((cell if d.x > 0 else 0.0) + off, 1.5 + i * 3.0))
	land.patch([PackedVector2Array([MAZE.position, MAZE.position + Vector2(MAZE.size.x, 0), MAZE.end, MAZE.position + Vector2(0, MAZE.size.y)])], "verge", 0.02)
	land.plant("CornRow", across, _rng, 0.08, [0.95, 1.15], 150.0, true)
	land.plant("CornRow", down, _rng, 0.08, [0.95, 1.15], 150.0, true, PI * 0.5)
	_board(MAZE.position + Vector2(24, -5), Vector2(0, -1), "The Corn Maze", 1.4)


# ── crops, trees and the edges ───────────────────────────────────────────────

func _open_ground(p: Vector2, gap: float) -> bool:
	return clear_of_roads(p, gap) and _way(p) and not Geometry2D.is_point_in_polygon(p, _yard) and not Geometry2D.is_point_in_polygon(p, _forest) \
		and not Geometry2D.is_point_in_polygon(p, _mountain) and not MAZE.grow(5.0).has_point(p) and absf(p.x) < SIZE.x - 4.0 and absf(p.y) < SIZE.y - 4.0


func _plant() -> void:
	for i in 60:                                      # other people's farms, back from the lanes
		var w : Dictionary = ways[_rng.randi() % ways.size()]
		var at : int = _rng.randi_range(4, w["line"].size() - 6)
		var along : Vector2 = (w["line"][at + 1] - w["line"][at]).normalized()
		var out := along.orthogonal() * (1.0 if i % 2 else -1.0)
		var p : Vector2 = w["line"][at] - out * (w["half"] + 24.0)
		if w["kind"] == "shortcut" or _farms >= 16 or not _open_ground(p, 14.0) or not _open_ground(p - along * 16.0, 10.0) or not _way(p, 70.0):
			continue
		_farms += 1
		land.level(p - along * 10.0, 24.0, 60.0)
		_beside("Farmhouse" if i % 3 else "Barn", p, out, 0.9)
		_beside("Barn" if i % 3 else "Silo", p - along * 20.0 - out * 4.0, out, 0.85)
		_keep.append([p - along * 8.0, 24.0])
		land.stand("HayWagon", p + along * 9.0 + out * 4.0, _facing(along), 1.5)
		land.stand("Scarecrow" if i % 2 else "Pumpkins", p + along * 13.0, _facing(out))
	var rows := {"CornRow": PackedVector2Array(), "WheatRow": PackedVector2Array(), "Pumpkins": PackedVector2Array(), "RoundBale": PackedVector2Array()}
	var trees := {"Maple": PackedVector2Array(), "MapleGold": PackedVector2Array(), "Oak": PackedVector2Array()}
	for x in range(-800, 800, 48):
		for z in range(-500, 500, 36):
			_field(Rect2(x + 4, z + 4, 44, 32), rows, 0)
	land.plant("CornRow", rows["CornRow"], _rng, 0.08, [0.85, 1.1], 150.0, true)
	land.plant("WheatRow", rows["WheatRow"], _rng, 0.04, [0.85, 1.15], 110.0, true)
	land.plant("Pumpkins", rows["Pumpkins"], _rng, 3.0, [0.8, 1.2], 130.0, true)
	land.plant("RoundBale", rows["RoundBale"], _rng, 3.0, [0.95, 1.05], 240.0)
	for p in rows["RoundBale"]:
		land.block(p, 0.8)
	var kinds := ["Maple", "MapleGold", "Oak"]
	for x in range(530, 830, 9):                      # the forest
		for z in range(-440, -60, 9):
			var p := Vector2(x, z) + Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-3, 3))
			if Geometry2D.is_point_in_polygon(p, _forest) and clear_of_roads(p, 3.0) and not _on_trail(p):
				trees[kinds[[2, 2, 2, 0, 1][_rng.randi() % 5]]].append(p)
	for w in ways:                                    # maples along the lanes, now and then
		for i in range(4, w["line"].size() - 4, 3):
			var side : float = (1.0 if _rng.randf() < 0.5 else -1.0) * (w["half"] + _rng.randf_range(4.8, 8.0))
			var p : Vector2 = w["line"][i] + (w["line"][i + 1] - w["line"][i]).normalized().orthogonal() * side
			if _rng.randf() < 0.42 and _open_ground(p, 3.4) and not _in_field(p):
				trees[kinds[_rng.randi() % 3]].append(p)
	for i in 1600:                                    # and single trees in the corners the fields left over
		var p := Vector2(_rng.randf_range(-790, 790), _rng.randf_range(-490, 490))
		if _open_ground(p, 5.0) and not _in_field(p) and _rng.randf() < 0.6:
			trees[kinds[_rng.randi() % 3]].append(p)
	for name_ in ["Sap Run", "Upper Orchard Road", "Sugarbush Lane"]:      # the sugar maples line their lanes
		var way : Dictionary = ways.filter(func(w): return w["name"] == name_)[0]
		for i in range(3, way["line"].size() - 3, 4):
			for s in [-1.0, 1.0]:
				var p : Vector2 = way["line"][i] + (way["line"][i + 1] - way["line"][i]).normalized().orthogonal() * s * (way["half"] + 5.5)
				if _open_ground(p, 3.5):
					trees[kinds[_rng.randi() % 2]].append(p)
	for part in trees:
		land.plant(part, trees[part], _rng, PI, [0.8, 1.25], 420.0)
		for p in trees[part]:
			land.block(p, 0.5)


var _fields : Array = []
var _farms : int = 0

func _in_field(p: Vector2) -> bool:
	return _fields.any(func(f): return f.grow(1.5).has_point(p))


## One field. If a road or a building is in the way, try its four quarters.
func _field(r: Rect2, rows: Dictionary, deep: int) -> void:
	for x in 5:
		for z in 5:
			if not _open_ground(r.position + Vector2(x, z) * r.size / 4.0, 3.5):
				if deep == 0:
					for q in 4:
						_field(Rect2(r.position + Vector2(24 * (q % 2), 16 * (q / 2)), Vector2(20, 16 if q / 2 else 12)), rows, 1)
				return
	_fields.append(r)
	var pick := _rng.randf()
	var crop := "CornRow" if pick < 0.27 else ("WheatRow" if pick < 0.5 else ("Pumpkins" if pick < 0.62 else ("RoundBale" if pick < 0.76 else "")))
	land.paint(r, "crop" if crop == "CornRow" else "soil" if crop == "Pumpkins" or pick > 0.92 else ("stubble" if crop != "" else "pasture"))
	var gap : Vector2 = {"CornRow": Vector2(3, 2.6), "WheatRow": Vector2(3, 1.6), "Pumpkins": Vector2(4.4, 4), "RoundBale": Vector2(14, 13)}.get(crop, Vector2.ZERO)
	if crop == "":
		return
	var x := r.position.x + gap.x * 0.5
	while x < r.end.x - 0.5:
		var z := r.position.y + gap.y * 0.5
		while z < r.end.y - 0.3:
			rows[crop].append(Vector2(x, z) + (Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-3, 3)) if crop == "RoundBale" else Vector2.ZERO))
			z += gap.y
		x += gap.x


func _on_trail(p: Vector2) -> bool:
	for g in _b["gates"]:
		if g.has("path"):
			var line := BoroughMap.points(g["path"])
			for i in line.size() - 1:
				if p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])) < 6.0:
					return true
	return false


## Scenery past the wall: `at` metres along that side of the map and `out` metres beyond it. It never fades out, however far off you are.
func _backdrop(part: String, side: Vector2, at: float, out: float, yaw: float, size: float) -> void:
	var it : Node3D = land.build(part, side * (SIZE + Vector2(out, out)) + side.orthogonal().abs() * at, yaw, size, false)
	it.position.y -= 3.5
	(it as GeometryInstance3D).visibility_range_end = 0.0


## The mountain, the hills all round, and a wall you can't see where the map stops.
func _build_edges() -> void:
	for m in [[806, 34, 0.95], [838, 128, 0.7], [842, -78, 1.05], [812, -190, 0.8], [858, 238, 0.95], [838, 350, 1.0], [880, 460, 0.9]]:
		land.build("Peak", Vector2(m[0], m[1]), m[0] * 0.7, m[2]).position.y -= 2.0      # their feet are well in the ground
	for side in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:      # nothing stops you driving into these, so they stay outside the wall
		var long : float = SIZE.y if side.x else SIZE.x
		var at := -long - 40.0
		while side != Vector2.RIGHT and at < (long + 40.0 if side.x else 640.0):      # green hills in front, shoulder to shoulder
			var size := _rng.randf_range(1.0, 1.7)
			_backdrop("Hill", side, at, HILL_WIDE * size + _rng.randf_range(10.0, 50.0), at, size)
			at += HILL_WIDE * size * 0.95
		var n := 0
		at = -long - 200.0
		while at < long + 260.0:                      # one long line of mountains behind, each piece running into the next
			var size := _rng.randf_range(1.0, 1.25)
			var out := (120.0 if side == Vector2.RIGHT else 250.0) + _rng.randf_range(0.0, 40.0)
			_backdrop(["RangeA", "RangeB", "RangeC"][n % 3], side, at, out, atan2(-side.x, -side.y) + _rng.randf_range(-0.08, 0.08), size)
			at += 205.0 * size
			n += 1
	for s in [-1.0, 1.0]:                             # a fence all the way round, with the wall just behind it
		land.barrier(Vector2((SIZE.x - EDGE + 1.0) * s, 0), Vector3(2, 60, SIZE.y * 2.0), 0.0).position.y -= 25.0      # deep enough for the valleys
		land.barrier(Vector2(0, (SIZE.y - EDGE + 1.0) * s), Vector3(SIZE.x * 2.0, 60, 2), 0.0).position.y -= 25.0
		for side in [Vector2(s, 0), Vector2(0, s)]:
			var rails := PackedVector2Array()
			var half : float = (SIZE.y if side.x else SIZE.x) - EDGE
			for i in int(half * 2.0 / 4.0):
				var p : Vector2 = side * (SIZE - Vector2(EDGE, EDGE)) + side.orthogonal().abs() * (i * 4.0 + 2.0 - half)
				if clear_of_roads(p, 1.5) and not _on_trail(p) and not Geometry2D.is_point_in_polygon(p, _mountain):
					rails.append(p)
			land.plant("Fence", rails, _rng, 0.0, [1.0, 1.0], 320.0, true, PI * 0.5 if side.x else 0.0, true)
