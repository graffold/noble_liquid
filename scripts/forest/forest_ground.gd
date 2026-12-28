# forest_ground.gd — what the forest floor IS, and the creeks across it
# (user 12-02: "short grass and tall grass … rivers or creeks to cross … make
# this feel like a living forest, not just walking from one tree to the next").
#
# GROUND — an 80 px grid, the same in every game (fixed noise seed), shaped by
# the eight forest ZONES of the layout plan: leaf litter under the trees, short
# meadow grass, tall grass (reeds in the marsh), bramble thickets (solid until
# you clear them), rock and scree, and marsh mud. Each kind changes
#   • how fast you walk            (SPEED)
#   • how much your steps wear it  (WEAR — rock and water leave no track at all)
#   • how fast tracks grow back    (REGROW — a lane through tall grass lasts)
#   • how well it hides things     (COVER → TrailState.spot_exposure)
#
# CREEKS — Mill Creek runs right across the forest (too deep to wade), with
# brooks off Haze Hollow falls and the crag and a run down to Reed pond in the
# marsh. Ways across:
#   • the gravel shallows / the riffles (shut as soon as the water's up)
#   • the old ford where the path to the National Trail crosses
#   • footbridges where an open trail crosses, and on a built connector
#   • old stepping stones where the overgrown borough trails cross
#   • your own: lay stepping stones / build a footbridge from a bank (T menu),
#     or fell a tree beside the creek and it comes down across it as a log
#     (rots through after LOG_LIFE_DAYS).
# Rain raises the water (flood_level 0-2, fixed for a visit); a cold snap in
# winter freezes Mill Creek and the pond so you can walk across. The brooks that run
# from a brewery spring (Trails.SPRINGS) never freeze: the brewery needs that water.
#
# The forest scene builds ONE ForestGround node (creek art + the water and
# bramble collision + the ground-art chunks); the static queries work without
# the scene (TrailState, ForestState, tests).
class_name ForestGround
extends Node2D

enum G { LITTER, MEADOW, TALL, THICKET, ROCK, MUD }

const NAMES: Array = ["Leaf litter", "Short grass", "Tall grass", "Brambles", "Rock and scree", "Mud"]
const BLURBS: Array = [
	"Soft underfoot under the trees. Your steps barely show.",
	"Easy walking, but every step shows. It springs back fast.",
	"Slow going. A lane through it stays bent for days, but it hides what's in it.",
	"Too thick to push through. Cleared brambles grow back unless the way gets walked.",
	"Slow, rough footing, but you leave no track at all.",
	"Slow and sticky, worse after rain. Prints stay a long time.",
]
const SPEED: Array = [1.0, 1.05, 0.85, 1.0, 0.85, 0.7]
const MUD_WET_SPEED := 0.6
const WEAR: Array = [0.8, 1.0, 1.3, 1.0, 0.0, 1.6]
const REGROW: Array = [1.0, 1.3, 0.5, 1.0, 1.0, 0.6]
const COVER: Array = [0.3, -0.5, 0.6, 1.0, 0.5, 0.0]
const TREE_KEEP: Array = [1.0, 0.2, 0.55, 1.0, 0.35, 0.45]   # share of generated trees left standing on each ground
const COVER_RADIUS := 200.0
const COVER_WEIGHT := 0.25
const COVER_ADJ_MAX := 0.15

const GCELL := 80.0
const COLS := 122
const ROWS := 76
const SPECIAL := 255          # zone byte: the mountain range + still hollow (drawn by their own nodes)
const NOISE_SEED := 20261202

## The layout plan's zones (scene coords). The edges wobble (noise) so they don't read as boxes.
const ZONES: Array = [
	{"id": "ridge",     "name": "National ridge",   "rect": Rect2(0, 0, 6500, 1667)},
	{"id": "crag",      "name": "Bluff and crag",   "rect": Rect2(6500, 0, 3300, 2333)},
	{"id": "meadow",    "name": "Meadow and creek", "rect": Rect2(0, 1667, 4167, 2666)},
	{"id": "glade",     "name": "Crossroads glade", "rect": Rect2(4167, 1667, 2333, 2666)},
	{"id": "oldgrowth", "name": "Old growth",       "rect": Rect2(6500, 2333, 3300, 2000)},
	{"id": "home",      "name": "Home woods",       "rect": Rect2(0, 4333, 2500, 1700)},
	{"id": "boulders",  "name": "Boulders",         "rect": Rect2(2500, 4333, 2000, 1700)},
	{"id": "marsh",     "name": "Lakeshore marsh",  "rect": Rect2(4500, 4333, 5300, 1700)},
]
const THICKET_AT: Dictionary = {"ridge": 0.42, "crag": 0.45, "meadow": 0.45, "glade": 0.55,
		"oldgrowth": 0.3, "home": 0.45, "boulders": 0.42, "marsh": 0.5}

# ── water ─────────────────────────────────────────────────────────────────────
const WCELL := 20.0
const DEEP := 1        # can't wade it
const BROOK := 2       # wade it (slow) unless it's in flood
const SHALLOW := 3     # a shallow stretch of Mill Creek: wade it when the water's low

const CREEKS: Array = [
	{"id": "main", "name": "Mill Creek", "hw": 55.0, "code": DEEP, "pts": [
		Vector2(40, 3330), Vector2(500, 3420), Vector2(900, 3330), Vector2(1250, 3480), Vector2(1560, 3420),
		Vector2(1900, 3250), Vector2(2400, 3330), Vector2(2900, 3520), Vector2(3400, 3420), Vector2(3900, 3560),
		Vector2(4400, 3480), Vector2(4900, 3620), Vector2(5400, 3540), Vector2(5900, 3700), Vector2(6400, 3640),
		Vector2(6900, 3820), Vector2(7500, 3700), Vector2(8100, 3860), Vector2(8700, 3760), Vector2(9300, 3900),
		Vector2(9780, 3820)]},
	{"id": "falls", "name": "Falls brook", "hw": 26.0, "code": BROOK, "pts": [
		Vector2(1080, 4190), Vector2(1120, 4000), Vector2(1190, 3820), Vector2(1215, 3650), Vector2(1250, 3480)]},
	{"id": "crag", "name": "Crag brook", "hw": 30.0, "code": BROOK, "pts": [
		Vector2(8760, 1420), Vector2(8650, 1900), Vector2(8850, 2400), Vector2(8700, 2900), Vector2(8900, 3350),
		Vector2(8700, 3760)]},
	{"id": "pondrun", "name": "Pond run", "hw": 30.0, "code": BROOK, "pts": [
		Vector2(6400, 3640), Vector2(6550, 4100), Vector2(6450, 4600), Vector2(6800, 5000), Vector2(7080, 5170)]},
	{"id": "outlet", "name": "Pond outlet", "hw": 32.0, "code": BROOK, "pts": [
		Vector2(7580, 5400), Vector2(7660, 5700), Vector2(7720, 6020)]},
]
const POND := {"name": "Reed pond", "c": Vector2(7350, 5250), "rx": 340.0, "ry": 220.0}
const DOCK := Rect2(7318, 5358, 64, 150)
const SHALLOWS: Array = [
	{"name": "The gravel shallows", "pos": Vector2(2400, 3330), "r": 150.0},
	{"name": "The riffles", "pos": Vector2(6900, 3820), "r": 170.0},
]

# ── crossings ─────────────────────────────────────────────────────────────────
## half = how far along the creek it reaches; closed_at = the flood level that shuts it
const CROSS_KINDS: Dictionary = {
	"bridge": {"name": "Footbridge",      "half": 34.0, "speed": 1.35, "closed_at": 99},
	"log":    {"name": "Fallen log",      "half": 22.0, "speed": 0.7,  "closed_at": 99},
	"stones": {"name": "Stepping stones", "half": 36.0, "speed": 0.8,  "closed_at": 2},
	"ford":   {"name": "Ford",            "half": 70.0, "speed": 0.6,  "closed_at": 2},
	"dam":    {"name": "Beaver dam",      "half": 30.0, "speed": 0.75, "closed_at": 99},   # ForestLife: the beaver builds it
}
const BROOK_SPEED := 0.65
const SHALLOW_SPEED := 0.6
const ICE_SPEED := 0.8
const BUILD: Dictionary = {
	"stones": {"items": {"large_stone": 6}, "minutes": 40.0},
	"bridge": {"items": {"plank": 8, "beam": 2}, "minutes": 180.0},
}
const BANK_REACH := 90.0          # how far from the water's edge you can still build
const CROSSING_GAP := 160.0       # no two crossings closer than this
const LOG_REACH := 150.0          # a tree this close to the edge falls across
const LOG_LIFE_DAYS := 45
const THICKET_REGROW_DAYS := 30
const CLEAR_MINUTES := 30.0
const HINT_NEAR := 140.0
const SPRING_REACH := 150.0       # a creek starting this close to a spring is fed by it

# ── built once (static) ───────────────────────────────────────────────────────
static var neutral := false        # tests of other systems: ground has no effect
static var visit_flood := -1       # set when the forest scene builds (its collision is fixed for the visit)
static var visit_frozen := false
static var visit_snowy := false
static var _built := false
static var _grid := PackedByteArray()
static var _zone := PackedByteArray()
static var _wet_near := PackedByteArray()
static var _water: Dictionary = {}          # Vector2i (WCELL) → DEEP | BROOK | SHALLOW
static var _lines: Array = []               # {id, name, hw, code, pts: PackedVector2Array, spring: bool}
static var _open_water: Dictionary = {}     # Vector2i (WCELL) → true: spring-fed brook, never freezes
static var _shallows: Array = []            # {name, pos (on the creek), r, tan, hw}
static var _crossings: Array = []
static var _crossings_ready := false

static func _node(path: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null(path)
	return null

static func _today() -> int:
	var tm = _node("/root/TimeManager")
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0

static func _season() -> int:
	var tm = _node("/root/TimeManager")
	return int(tm.current_season) if tm and tm.get("current_season") != null else 1

static func ensure_built() -> void:
	if _built:
		return
	_built = true
	_build_water()
	_build_grid()

static func _chaikin(pts: Array, iters: int) -> PackedVector2Array:
	var cur := PackedVector2Array(pts)
	for it in iters:
		var nxt := PackedVector2Array()
		nxt.append(cur[0])
		for i in cur.size() - 1:
			nxt.append(cur[i].lerp(cur[i + 1], 0.25))
			nxt.append(cur[i].lerp(cur[i + 1], 0.75))
		nxt.append(cur[cur.size() - 1])
		cur = nxt
	return cur

static func _wkey(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / WCELL), floori(p.y / WCELL))

static func _wcenter(k: Vector2i) -> Vector2:
	return Vector2((k.x + 0.5) * WCELL, (k.y + 0.5) * WCELL)

static func _build_water() -> void:
	_water.clear()
	_lines.clear()
	_shallows.clear()
	_open_water.clear()
	for c in CREEKS:
		var pts := _chaikin(c.pts, 3)
		_lines.append({"id": str(c.id), "name": str(c.name), "hw": float(c.hw), "code": int(c.code), "pts": pts,
				"spring": _from_spring(pts[0])})
		for i in pts.size() - 1:
			_raster_seg(pts[i], pts[i + 1], float(c.hw), int(c.code))
	var pc: Vector2 = POND.c
	var rx: float = POND.rx
	var ry: float = POND.ry
	for cx in range(floori((pc.x - rx) / WCELL) - 1, floori((pc.x + rx) / WCELL) + 2):
		for cy in range(floori((pc.y - ry) / WCELL) - 1, floori((pc.y + ry) / WCELL) + 2):
			var q: Vector2 = _wcenter(Vector2i(cx, cy)) - pc
			if (q.x / rx) * (q.x / rx) + (q.y / ry) * (q.y / ry) <= 1.0:
				_water[Vector2i(cx, cy)] = DEEP
	for s in SHALLOWS:
		var nc := nearest_creek(s.pos)
		var sp: Vector2 = nc.point
		var r: float = float(s.r)
		_shallows.append({"name": str(s.name), "pos": sp, "r": r, "tan": nc.tan, "hw": float(nc.hw)})
		for cx in range(floori((sp.x - r) / WCELL) - 1, floori((sp.x + r) / WCELL) + 2):
			for cy in range(floori((sp.y - r) / WCELL) - 1, floori((sp.y + r) / WCELL) + 2):
				var k := Vector2i(cx, cy)
				if int(_water.get(k, 0)) == DEEP and _wcenter(k).distance_to(sp) <= r:
					_water[k] = SHALLOW
	for k in _water:
		if int(_water[k]) == BROOK and bool(nearest_creek(_wcenter(k)).get("spring", false)):
			_open_water[k] = true
	# which ground cells sit by the water (no brambles on the banks)
	_wet_near.resize(COLS * ROWS)
	_wet_near.fill(0)
	for k in _water:
		var g := cell_of(_wcenter(k))
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var x: int = g.x + dx
				var y: int = g.y + dy
				if x >= 0 and y >= 0 and x < COLS and y < ROWS:
					_wet_near[y * COLS + x] = 1

static func _raster_seg(a: Vector2, b: Vector2, hw: float, code: int) -> void:
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(hw, hw)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(hw, hw)
	for cx in range(floori(lo.x / WCELL), floori(hi.x / WCELL) + 1):
		for cy in range(floori(lo.y / WCELL), floori(hi.y / WCELL) + 1):
			var k := Vector2i(cx, cy)
			var ctr := _wcenter(k)
			if ctr.distance_to(Geometry2D.get_closest_point_to_segment(ctr, a, b)) <= hw:
				var cur: int = int(_water.get(k, 0))
				if cur == 0 or code == DEEP:
					_water[k] = code

# ── the ground grid ───────────────────────────────────────────────────────────
static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / GCELL), floori(p.y / GCELL))

static func cell_center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * GCELL, (c.y + 0.5) * GCELL)

static func _in_grid(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < COLS and c.y < ROWS

## The mountain range + the still's hollow: their own nodes draw + collide them.
static func is_special(p: Vector2) -> bool:
	if p.distance_to(Moonshine.STILL_POS) < 820.0:
		return true
	return p.x > 700.0 and p.x < 1500.0 and p.y > 4300.0 and load("res://scripts/forest/forest_mountains.gd").on_range(p)

static func _routes() -> Array:
	var out: Array = []
	for t in Trails.TRAILS:
		out.append(Trails.TRAILS[t].path)
		out.append(Trails.connector_points(str(t)))
	for f in Trails.FUTURE_TRAILS:
		out.append(Trails.FUTURE_TRAILS[f].path)
	return out

static func _dist_to_path(p: Vector2, path: Array) -> float:
	var best := INF
	for i in path.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, path[i], path[i + 1])))
	return best

static func _keep_open_points() -> Array:
	var out: Array = [{"pos": Vector2(160, 5600), "r": 350.0, "bare": true}, {"pos": Vector2(600, 5050), "r": 220.0, "bare": true},
			{"pos": Trails.CROSSROADS, "r": 250.0, "bare": false}]
	for s in Trails.SPOTS:
		out.append({"pos": Trails.SPOTS[s].pos, "r": 150.0, "bare": false})
	for h in HiddenTaproomSpots.SPOTS:
		out.append({"pos": HiddenTaproomSpots.SPOTS[h].pos, "r": HiddenTaproomSpots.SPOTS[h].conceal_r, "bare": true})
	for w in Trails.SPRINGS:
		out.append({"pos": Trails.SPRINGS[w].pos, "r": 150.0, "bare": true})
	for t in Trails.TRAILS:
		out.append({"pos": Trails.TRAILS[t].trailhead, "r": 150.0, "bare": false})
	return out

static func _build_grid() -> void:
	var n := FastNoiseLite.new()
	n.seed = NOISE_SEED
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.0009
	n.fractal_octaves = 3
	var m := FastNoiseLite.new()
	m.seed = NOISE_SEED + 7
	m.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	m.frequency = 0.004
	m.fractal_octaves = 2
	_grid.resize(COLS * ROWS)
	_zone.resize(COLS * ROWS)
	var routes := _routes()
	var keep := _keep_open_points()
	for cy in ROWS:
		for cx in COLS:
			var i: int = cy * COLS + cx
			var p := cell_center(Vector2i(cx, cy))
			if is_special(p):
				_zone[i] = SPECIAL
				_grid[i] = G.LITTER
				continue
			var q := p + Vector2(m.get_noise_2d(p.x * 0.5, p.y * 0.5), m.get_noise_2d(p.y * 0.5 + 5000.0, p.x * 0.5)) * 300.0
			q = q.clamp(Vector2.ZERO, Vector2(COLS * GCELL - 1.0, ROWS * GCELL - 1.0))
			var zi := 0
			for z in ZONES.size():
				if (ZONES[z].rect as Rect2).has_point(q):
					zi = z
					break
			_zone[i] = zi
			_grid[i] = _ground_for(i, str(ZONES[zi].id), p, n.get_noise_2dv(p), m.get_noise_2dv(p), routes, keep)

static func _ground_for(i: int, z: String, p: Vector2, nv: float, mv: float, routes: Array, keep: Array) -> int:
	var g: int = G.LITTER
	match z:
		"ridge":
			g = G.ROCK if nv > 0.3 else (G.MEADOW if nv < -0.3 else G.LITTER)
		"crag":
			g = G.ROCK if nv > 0.05 else (G.TALL if nv < -0.25 else G.LITTER)
		"meadow":
			g = G.LITTER if nv > 0.25 else (G.MEADOW if nv < -0.05 else G.TALL)
		"glade":
			g = G.MEADOW if p.distance_to(Trails.CROSSROADS) < 600.0 else (G.TALL if nv < -0.15 else G.LITTER)
		"oldgrowth":
			g = G.TALL if nv < -0.35 else G.LITTER
		"home":
			g = G.MEADOW if nv < -0.25 else G.LITTER
		"boulders":
			g = G.ROCK if nv > 0.15 else (G.TALL if nv < -0.15 else G.LITTER)
		"marsh":
			g = G.LITTER if nv > 0.3 else (G.TALL if nv > -0.05 else G.MUD)
	if (g == G.LITTER or g == G.TALL) and mv > float(THICKET_AT.get(z, 0.5)):
		g = G.THICKET
	# the off-grid spots each get the ground their name promises
	var sp: Dictionary = Trails.SPOTS
	var d_creek: float = p.distance_to(sp.farm_creek.pos)
	var d_bould: float = p.distance_to(sp.farm_boulders.pos)
	var d_over: float = p.distance_to(sp.nat_overlook.pos)
	var d_fern: float = p.distance_to(sp.nat_ferns.pos)
	if d_creek < 240.0 or d_over < 240.0:
		g = G.MEADOW
	elif d_bould < 320.0:
		g = G.ROCK if (mv > 0.0 or d_bould > 200.0) else G.TALL
	elif d_fern < 340.0:
		g = G.LITTER if d_fern < 150.0 else G.TALL
	# brambles never block a trail, a spot, a spring, the door or the bank
	if g == G.THICKET:
		if _wet_near[i] == 1 or p.x < 140.0 or p.y < 140.0 or p.x > 9620.0 or p.y > 5840.0:
			g = G.TALL
		else:
			for r in routes:
				if _dist_to_path(p, r) < 130.0:
					g = G.TALL
					break
	for k in keep:
		if p.distance_to(k.pos) < float(k.r):
			if g == G.THICKET or (bool(k.bare) and (g == G.ROCK or g == G.MUD)):
				g = G.LITTER
	return g

# ── queries ───────────────────────────────────────────────────────────────────
static func _cleared() -> Dictionary:
	var fs = _node("/root/ForestState")
	return fs.cleared if fs and fs.get("cleared") != null else {}

static func _ckey(c: Vector2i) -> String:
	return "%d,%d" % [c.x, c.y]

static func raw_ground_at_cell(c: Vector2i) -> int:
	ensure_built()
	if not _in_grid(c):
		return G.LITTER
	return _grid[c.y * COLS + c.x]

static func ground_at_cell(c: Vector2i, with_erosion: bool = true) -> int:
	var g := raw_ground_at_cell(c)
	if g == G.THICKET and _cleared().has(_ckey(c)):
		g = G.LITTER
	if with_erosion and _eroded.has(c) and (g == G.LITTER or g == G.MEADOW or g == G.TALL):
		return G.MUD   # clear-cut: the bare ground's gone to mud
	return g

# ── clear-cut mud (step 2) ────────────────────────────────────────────────────
## Cells gone to mud because too many trees came down around them lately
## (ForestState.MUD_TREES within MUD_RADIUS inside MUD_WINDOW days).
static var _eroded: Dictionary = {}

static func refresh_erosion(fs) -> void:
	_eroded.clear()
	if fs == null:
		return
	var today: int = fs._today()
	var recent: Array = []
	for e in fs.fell_log:
		if today - int(e.day) <= fs.MUD_WINDOW:
			recent.append(Vector2(float(e.x), float(e.y)))
	if recent.size() < fs.MUD_TREES:
		return
	ensure_built()
	for p in recent:
		var n := 0
		for q in recent:
			if (q as Vector2).distance_to(p) <= fs.MUD_RADIUS:
				n += 1
		if n < fs.MUD_TREES:
			continue
		var c0 := cell_of(p)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var c := c0 + Vector2i(dx, dy)
				if _in_grid(c) and cell_center(c).distance_to(p) <= GCELL * 1.3 and water_code(cell_center(c)) == 0:
					_eroded[c] = true

static func is_eroded(p: Vector2) -> bool:
	return _eroded.has(cell_of(p))

## (with_erosion = false: the ground as it is without clear-cut mud — for placing trees)
static func ground_at(p: Vector2, with_erosion: bool = true) -> int:
	return ground_at_cell(cell_of(p), with_erosion)

static func is_cleared_thicket(c: Vector2i) -> bool:
	return raw_ground_at_cell(c) == G.THICKET and _cleared().has(_ckey(c))

## The zone id ("oldgrowth", "marsh" …) at p, "" outside / on a special spot.
static func zone_id(p: Vector2) -> String:
	ensure_built()
	var c := cell_of(p)
	if not _in_grid(c):
		return ""
	var z: int = _zone[c.y * COLS + c.x]
	return "" if z == SPECIAL else str(ZONES[z].id)

static func zone_name(p: Vector2) -> String:
	ensure_built()
	var c := cell_of(p)
	if not _in_grid(c):
		return ""
	var z: int = _zone[c.y * COLS + c.x]
	return "" if z == SPECIAL else str(ZONES[z].name)

static func water_code(p: Vector2) -> int:
	ensure_built()
	return int(_water.get(_wkey(p), 0))

static func water_near(p: Vector2, r: float) -> bool:
	ensure_built()
	var k0 := _wkey(p)
	var n: int = ceili(r / WCELL)
	for dx in range(-n, n + 1):
		for dy in range(-n, n + 1):
			var k := k0 + Vector2i(dx, dy)
			if _water.has(k) and _wcenter(k).distance_to(p) <= r + WCELL * 0.5:
				return true
	return false

static func lines() -> Array:
	ensure_built()
	return _lines

static func shallows() -> Array:
	ensure_built()
	return _shallows

## Closest point on a creek (not the pond): {name, point, dist, tan, hw, code}; {} if none.
static func nearest_creek(p: Vector2) -> Dictionary:
	var best := {}
	var bd := INF
	for l in _lines:
		var pts: PackedVector2Array = l.pts
		for i in pts.size() - 1:
			var c := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
			var d := c.distance_to(p)
			if d < bd:
				bd = d
				best = {"name": l.name, "point": c, "dist": d, "tan": (pts[i + 1] - pts[i]).normalized(), "hw": l.hw, "code": l.code, "spring": l.spring}
	return best

# ── floods + ice ─────────────────────────────────────────────────────────────
## 0 = normal, 1 = up (shallows shut), 2 = in flood (fords, stones + brooks shut).
static func flood_level() -> int:
	var wm = _node("/root/WeatherManager")
	var ts = _node("/root/TrailState")
	var cond: int = int(wm.condition) if wm and wm.get("condition") != null else 1
	var streak: int = int(ts.grey_streak) if ts and ts.get("grey_streak") != null else 0
	var season := _season()
	if season == 0:
		return 0   # winter: the water's low (snow, not rain)
	var wet: int = streak + (1 if cond == 0 else 0)
	if wet >= 3 or (season == 1 and wet >= 2):
		return 2
	return 1 if wet >= 1 else 0

static func is_frozen() -> bool:
	var wm = _node("/root/WeatherManager")
	var ts = _node("/root/TrailState")
	var cond: int = int(wm.condition) if wm and wm.get("condition") != null else 1
	var streak: int = int(ts.grey_streak) if ts and ts.get("grey_streak") != null else 0
	return _season() == 0 and (cond == 4 or streak >= 2)

## Does this creek start at one of the springs the brewery can pipe from?
static func _from_spring(head: Vector2) -> bool:
	for w in Trails.SPRINGS:
		if (Trails.SPRINGS[w].pos as Vector2).distance_to(head) < SPRING_REACH:
			return true
	return false

static func is_spring_fed(creek_name: String) -> bool:
	for l in lines():
		if str(l.name) == creek_name:
			return bool(l.spring)
	return false

## Is the water here ice today?
static func ice_at(p: Vector2) -> bool:
	return frozen_now() and water_code(p) != 0 and not _open_water.has(_wkey(p))

## Is there snow on the ground?
static func is_snowy() -> bool:
	var wm = _node("/root/WeatherManager")
	return wm != null and wm.get("condition") != null and int(wm.condition) == 4

static func snowy_now() -> bool:
	return visit_snowy if visit_flood >= 0 else is_snowy()

static func level_now() -> int:
	return visit_flood if visit_flood >= 0 else flood_level()

static func frozen_now() -> bool:
	return visit_frozen if visit_flood >= 0 else is_frozen()

# ── crossings ─────────────────────────────────────────────────────────────────
static func refresh_crossings() -> void:
	ensure_built()
	_crossings.clear()
	var ts = _node("/root/TrailState")
	for t in Trails.TRAIL_ORDER:
		_add_route_crossings(Trails.TRAILS[t].path, "bridge", "Trail bridge")
		var conn: Array = Trails.connector_points(str(t))
		_add_route_crossings(conn, "ford", "The old ford")
		if ts and bool(ts.connected.get(t, false)) and ts.trail_path(str(t)).is_empty():
			_add_route_crossings(conn, "bridge", "Footbridge")
	for f in Trails.FUTURE_TRAILS:
		_add_route_crossings(Trails.FUTURE_TRAILS[f].path, "stones", "Old stepping stones")
	if ts:
		for b in ts.built_paths:   # paths you built: a footbridge wherever they meet a creek
			_add_route_crossings(Array(Trails.unpack_points(b.pts)), "bridge", "Footbridge")
	var fs = _node("/root/ForestState")
	if fs and fs.get("crossings") != null:
		for b in fs.crossings:
			var kind: String = str(b.get("kind", "stones"))
			if not CROSS_KINDS.has(kind):
				continue
			_crossings.append({"kind": kind, "name": str(CROSS_KINDS[kind].name), "pos": Vector2(float(b.x), float(b.y)),
					"tan": Vector2(float(b.tx), float(b.ty)).normalized(), "hw": float(b.hw), "half": float(CROSS_KINDS[kind].half),
					"creek": str(b.get("creek", "")), "built": true, "day": int(b.get("day", 0))})
	var fl = _node("/root/ForestLife")   # (12-02) the beaver's dam is a crossing while it stands
	if fl and fl.has_method("dam_crossing"):
		var dc: Dictionary = fl.dam_crossing()
		if not dc.is_empty():
			_crossings.append(dc)
	_crossings_ready = true

## How many new footbridges a path along `pts` would need.
static func new_bridges(pts: PackedVector2Array) -> int:
	var before := crossings().size()
	_add_route_crossings(Array(pts), "bridge", "Footbridge")
	var n := _crossings.size() - before
	_crossings.resize(before)
	return n

static func _add_route_crossings(path: Array, kind: String, nm: String) -> void:
	for l in _lines:
		var pts: PackedVector2Array = l.pts
		for i in path.size() - 1:
			for j in pts.size() - 1:
				var hit = Geometry2D.segment_intersects_segment(path[i], path[i + 1], pts[j], pts[j + 1])
				if hit == null:
					continue
				var dup := false
				for c in _crossings:
					if str(c.kind) == kind and (c.pos as Vector2).distance_to(hit) < 40.0:
						dup = true
				if not dup:
					_crossings.append({"kind": kind, "name": nm, "pos": hit, "tan": (pts[j + 1] - pts[j]).normalized(),
							"hw": float(l.hw), "half": float(CROSS_KINDS[kind].half), "creek": str(l.name), "built": false})

static func crossings() -> Array:
	if not _crossings_ready:
		refresh_crossings()
	return _crossings

static func _covers(c: Dictionary, p: Vector2) -> bool:
	var d: Vector2 = p - (c.pos as Vector2)
	var t: Vector2 = c.tan
	return absf(d.dot(t)) <= float(c.half) and absf(d.dot(Vector2(-t.y, t.x))) <= float(c.hw) + 40.0

static func is_open(c: Dictionary, level: int) -> bool:
	return level < int(CROSS_KINDS[str(c.kind)].closed_at)

static func crossing_near(p: Vector2, r: float) -> Dictionary:
	var best := {}
	var bd := r
	for c in crossings():
		var d := (c.pos as Vector2).distance_to(p)
		if d < bd:
			bd = d
			best = c
	return best

## On the boardwalk out over Reed pond (ForestLife.PLACES "dock")?
static func _on_dock(p: Vector2) -> bool:
	return DOCK.has_point(p)

static func _passable_code(p: Vector2, code: int, level: int, frozen: bool, xs: Array) -> bool:
	if code == 0 or _on_dock(p) or (frozen and not _open_water.has(_wkey(p))):
		return true
	for c in xs:
		if is_open(c, level) and _covers(c, p):
			return true
	if code == BROOK:
		return level < 2
	if code == SHALLOW:
		return level < 1
	return false

## Can you stand here (water-wise) today?
static func passable(p: Vector2) -> bool:
	return _passable_code(p, water_code(p), level_now(), frozen_now(), crossings())

# ── what it does to you ──────────────────────────────────────────────────────
## Walking speed in the water / on a crossing; 0 = you're on dry ground.
static func water_speed(p: Vector2) -> float:
	if neutral:
		return 0.0
	var code := water_code(p)
	if code == 0 or _on_dock(p):
		return 0.0
	if ice_at(p):
		return ICE_SPEED
	var best := 0.0
	var lvl := level_now()
	for c in crossings():
		if is_open(c, lvl) and _covers(c, p):
			best = maxf(best, float(CROSS_KINDS[str(c.kind)].speed))
	if best > 0.0:
		return best
	return BROOK_SPEED if code == BROOK else SHALLOW_SPEED

static func ground_speed(p: Vector2, wet: bool) -> float:
	if neutral:
		return 1.0
	var g := ground_at(p)
	if g == G.MUD and wet:
		return MUD_WET_SPEED
	return float(SPEED[g])

static func wear_mult(p: Vector2) -> float:
	if neutral:
		return 1.0
	if water_code(p) != 0:
		return 0.0
	return float(WEAR[ground_at(p)])

static func regrow_mult(p: Vector2) -> float:
	if neutral:
		return 1.0
	return float(REGROW[ground_at(p)])

## How much the ground round a spot hides it: − = hidden, + = in the open.
static func cover_adj(p: Vector2) -> float:
	if neutral:
		return 0.0
	var c0 := cell_of(p)
	var n: int = ceili(COVER_RADIUS / GCELL)
	var tot := 0.0
	var cnt := 0
	for dx in range(-n, n + 1):
		for dy in range(-n, n + 1):
			var c := c0 + Vector2i(dx, dy)
			if _in_grid(c) and cell_center(c).distance_to(p) <= COVER_RADIUS:
				tot += float(COVER[ground_at_cell(c)])
				cnt += 1
	if cnt == 0:
		return 0.0
	return clampf(-(tot / cnt - 0.3) * COVER_WEIGHT, -COVER_ADJ_MAX, COVER_ADJ_MAX)

## A line for the hint under the player ("" = nothing to say).
static func hint_at(p: Vector2) -> String:
	if neutral:
		return ""
	var lvl := level_now()
	if frozen_now():
		if not water_near(p, 70.0):
			return ""
		var nc := nearest_creek(p)
		if bool(nc.spring) and float(nc.dist) < float(nc.hw) + 70.0:
			return "%s: spring water, still running. It never freezes." % str(nc.name)
		return "Frozen over. You can walk right across the ice."
	for c in crossings():
		if (c.pos as Vector2).distance_to(p) < HINT_NEAR and not is_open(c, lvl):
			return "%s: under fast brown water today. Too deep to cross." % str(c.name)
	for s in shallows():
		if (s.pos as Vector2).distance_to(p) < float(s.r) + 80.0 and lvl >= 1:
			return "%s: the water's up after the rain. No wading today." % str(s.name)
	if lvl >= 2 and water_near(p, 70.0):
		return "The water's in flood. Find a bridge."
	var x := crossing_near(p, 90.0)
	if not x.is_empty() and str(x.kind) == "log":
		return "A fallen log across %s." % str(x.creek)
	if water_near(p, 110.0) and crossing_near(p, CROSSING_GAP).is_empty() and not bank_info(p).is_empty():
		return "[T] creek bank: build a way across"
	if is_eroded(p):
		return "Churned to mud: too many trees down here at once. It firms up as they grow back."
	if thicket_in_reach(p) != Vector2i(-1, -1):
		return "[T] clear the brambles"
	return ""

# ── building crossings ───────────────────────────────────────────────────────
static func bank_info(p: Vector2) -> Dictionary:
	ensure_built()
	var nc := nearest_creek(p)
	if nc.is_empty() or float(nc.dist) > float(nc.hw) + BANK_REACH:
		return {}
	return nc

static func _items_text(items: Dictionary) -> String:
	var parts: Array = []
	for k in items:
		parts.append("%d %s" % [int(items[k]), str(k).replace("_", " ")])
	return ", ".join(parts)

static func build_cost_text(kind: String) -> String:
	var b: Dictionary = BUILD[kind]
	var mins: int = int(b.minutes)
	return "%s · %s" % [_items_text(b.items), ("%d h" % (mins / 60)) if mins >= 60 else ("%d min" % mins)]

static func build_block_reason(p: Vector2, kind: String) -> String:
	if not BUILD.has(kind):
		return "Can't build that."
	var nc := bank_info(p)
	if nc.is_empty():
		return "Stand on a creek bank to build a way across."
	if water_code(p) != 0:
		return "Get up on the bank first."
	if not crossing_near(nc.point, CROSSING_GAP).is_empty():
		return "There's already a way across right here."
	var inv = _node("/root/CraftingInventory")
	var items: Dictionary = BUILD[kind].items
	for k in items:
		if inv == null or int(inv.get_count(str(k))) < int(items[k]):
			return "Need %s." % _items_text(items)
	return ""

static func _add_crossing(kind: String, nc: Dictionary) -> void:
	var fs = _node("/root/ForestState")
	if fs == null:
		return
	var pt: Vector2 = nc.point
	var tan: Vector2 = nc.tan
	fs.crossings.append({"kind": kind, "x": pt.x, "y": pt.y, "tx": tan.x, "ty": tan.y, "hw": float(nc.hw),
			"creek": str(nc.name), "day": _today()})
	refresh_crossings()
	fs.ground_changed.emit()

static func build_crossing(p: Vector2, kind: String) -> String:
	var why := build_block_reason(p, kind)
	if why != "":
		return why
	var inv = _node("/root/CraftingInventory")
	var items: Dictionary = BUILD[kind].items
	for k in items:
		inv.remove(str(k), int(items[k]))
	var tm = _node("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(float(BUILD[kind].minutes))
	_add_crossing(kind, bank_info(p))
	return ""

## A tree felled by the creek comes down across it. Returns a line to show, or "".
static func on_tree_felled(pos: Vector2, species: String) -> String:
	if neutral:
		return ""
	ensure_built()
	var nc := nearest_creek(pos)
	if nc.is_empty() or float(nc.dist) > float(nc.hw) + LOG_REACH:
		return ""
	if not crossing_near(nc.point, CROSSING_GAP).is_empty():
		return ""
	_add_crossing("log", nc)
	return "The %s comes down right across %s: a log you can walk over. It'll rot through in a month or so." % [species.to_lower(), str(nc.name)]

# ── brambles ──────────────────────────────────────────────────────────────────
## The nearest uncleared bramble cell you can reach from `p` (or (-1,-1)).
static func thicket_in_reach(p: Vector2) -> Vector2i:
	var c0 := cell_of(p)
	var best := Vector2i(-1, -1)
	var bd := GCELL * 1.3
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var c: Vector2i = c0 + Vector2i(dx, dy)
			if ground_at_cell(c) == G.THICKET:
				var d := cell_center(c).distance_to(p)
				if d < bd:
					bd = d
					best = c
	return best

static func clear_block_reason(p: Vector2) -> String:
	return "No brambles within reach." if thicket_in_reach(p) == Vector2i(-1, -1) else ""

static func clear_thicket(p: Vector2) -> String:
	var c := thicket_in_reach(p)
	if c == Vector2i(-1, -1):
		return "No brambles within reach."
	var fs = _node("/root/ForestState")
	if fs == null:
		return "Can't clear that."
	var today := _today()
	fs.cleared[_ckey(c)] = today
	for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if ground_at_cell(c + o) == G.THICKET:
			fs.cleared[_ckey(c + o)] = today
	var tm = _node("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(CLEAR_MINUTES)
	fs.ground_changed.emit()
	return ""

## Overnight (ForestState): logs rot, cleared brambles grow back unless the way gets walked.
static func day_tick(fs) -> void:
	var today := _today()
	var keep: Array = []
	var rotted := false
	for b in fs.crossings:
		if str(b.get("kind", "")) == "log" and today - int(b.get("day", today)) >= LOG_LIFE_DAYS:
			rotted = true
			continue
		keep.append(b)
	fs.crossings = keep
	var ts = _node("/root/TrailState")
	for k in fs.cleared.keys():
		if today - int(fs.cleared[k]) < THICKET_REGROW_DAYS:
			continue
		var parts: PackedStringArray = str(k).split(",")
		var ctr := cell_center(Vector2i(int(parts[0]), int(parts[1])))
		if ts and ts.has_method("stage_at") and int(ts.stage_at(ctr)) >= 2:
			fs.cleared[k] = today   # walked: the way stays open
		else:
			fs.cleared.erase(k)
	if rotted:
		refresh_crossings()

# ══ the node (forest scene) ═══════════════════════════════════════════════════
const CHUNK := 16
var _art_root: Node2D = null
var _water_body: StaticBody2D = null
var _bramble_body: StaticBody2D = null
var _season_now: int = 1

## world: the forest's World node; floor_index: just above the Floor.
func setup(world: Node2D, floor_index: int) -> void:
	name = "ForestGround"
	z_index = -1
	ensure_built()
	visit_flood = flood_level()
	visit_frozen = is_frozen()
	visit_snowy = is_snowy()
	refresh_crossings()
	_season_now = _season()
	art_load()
	_art_root = Node2D.new()
	_art_root.name = "GroundArt"
	_art_root.z_index = -1
	world.add_child(_art_root)
	world.move_child(_art_root, floor_index)
	_build_floor()
	for cy0 in range(0, ROWS, CHUNK):
		for cx0 in range(0, COLS, CHUNK):
			var ch := Node2D.new()
			ch.name = "Chunk_%d_%d" % [cx0, cy0]
			ch.draw.connect(_draw_chunk.bind(ch, cx0, cy0))
			_art_root.add_child(ch)
	_water_body = StaticBody2D.new()
	_water_body.name = "CreekWater"
	add_child(_water_body)
	_bramble_body = StaticBody2D.new()
	_bramble_body.name = "Brambles"
	add_child(_bramble_body)
	_rebuild_bodies()
	_build_water_fx()
	var fs = get_node_or_null("/root/ForestState")
	if fs and fs.has_signal("ground_changed"):
		fs.ground_changed.connect(_on_ground_changed)
	var ts = get_node_or_null("/root/TrailState")
	if ts and ts.has_signal("changed"):
		ts.changed.connect(_on_ground_changed)
	queue_redraw()

# ── moving water + baked banks (12-02, "improve the river and creeks") ────────
# Behind this node's own drawing (bank plants, lily pads, crossings): forest_bank.gdshader
# paints the banks and the bed on one rect, then forest_water.gdshader the water over it,
# on a Line2D per creek and a Polygon2D for the pond. Both ask the shore maps where the
# edge is, so brooks open into the river and the banks run round the corner.
const WATER_SHADER := "res://scripts/forest/forest_water.gdshader"
const BANK_SHADER := "res://scripts/forest/forest_bank.gdshader"
const WATER_ROOM := 34.0          # a creek's ribbon is this much wider than its water, each side
const SHORE_CELL := 10.0
const SHORE_FAR := 90.0           # px: the maps don't measure further
const SPRING_HW := 9.0            # a brook starts this narrow at its spring …
const SPRING_RUN := 230.0         # … and is full width this far down
const MOUTH := 30.0               # how softly a brook opens into the river
var _water_fx: Node2D = null
const ForestEdge := preload("res://scripts/forest/forest_edge.gd")
static var _noise_tex: NoiseTexture2D = null
static var _white_tex: ImageTexture = null
static var _shore: Dictionary = {}       # flood level → [sd_all, sd_big] textures

static func _water_textures() -> void:
	if _noise_tex == null:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.012
		fn.fractal_octaves = 3
		fn.seed = 9157
		_noise_tex = NoiseTexture2D.new()
		_noise_tex.width = 256
		_noise_tex.height = 256
		_noise_tex.seamless = true
		_noise_tex.noise = fn
	if _white_tex == null:
		var im := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		im.fill(Color.WHITE)
		_white_tex = ImageTexture.create_from_image(im)

func _water_mat(code: int, width: float, pond: bool, ice: bool) -> ShaderMaterial:
	var lvl: int = maxi(visit_flood, 0)
	var m := ShaderMaterial.new()
	m.shader = load(WATER_SHADER)
	m.set_shader_parameter("noise_tex", _noise_tex)
	var deep := Color(0.09, 0.28, 0.38)
	var shallow := Color(0.3, 0.5, 0.5)
	var flow := 35.0
	var foam := 0.18
	if pond:
		deep = Color(0.08, 0.25, 0.37); shallow = Color(0.27, 0.44, 0.4); flow = 0.0; foam = 0.12
	elif code == BROOK:
		deep = Color(0.15, 0.36, 0.42); shallow = Color(0.36, 0.56, 0.55); flow = 70.0; foam = 0.38
	if lvl == 1:
		deep = deep.lerp(Color(0.16, 0.26, 0.32), 0.5); shallow = shallow.lerp(Color(0.38, 0.4, 0.36), 0.5)
		flow *= 1.5; foam += 0.15
	elif lvl >= 2:
		deep = Color(0.32, 0.29, 0.2); shallow = Color(0.46, 0.4, 0.28)
		flow = flow * 2.2 + 20.0; foam += 0.3
	if pond and lvl > 0:
		foam = 0.15   # muddy, but still
	m.set_shader_parameter("deep_col", deep)
	m.set_shader_parameter("shallow_col", shallow)
	m.set_shader_parameter("flow", flow)
	m.set_shader_parameter("foam", foam)
	m.set_shader_parameter("width_px", width)
	m.set_shader_parameter("frozen", 1.0 if ice else 0.0)
	m.set_shader_parameter("pond", 1.0 if pond else 0.0)
	return m

## How much wider than usual this creek runs today, each side.
static func _widened(l: Dictionary, lvl: int) -> float:
	var widen: float = [0.0, 10.0, 22.0][lvl]
	return widen if int(l.code) == DEEP else widen * 0.6

## A creek as it's drawn: up to its spring, and on out past the map's edge.
static func drawn_line(l: Dictionary) -> PackedVector2Array:
	var pts := PackedVector2Array(ForestEdge.past_the_edge(Array(l.pts)))
	if bool(l.spring):
		for w in Trails.SPRINGS:
			if (Trails.SPRINGS[w].pos as Vector2).distance_to(pts[0]) < SPRING_REACH:
				pts.insert(0, Trails.SPRINGS[w].pos)
	return pts

static func _shore_rect() -> Rect2:
	return Rect2(0, 0, COLS * GCELL, ROWS * GCELL).grow(FLOOR_PAST)

## `into`, lowered to the distance from this creek's edge all along it.
static func _measured(into: PackedFloat32Array, w: int, l: Dictionary, extra: float) -> PackedFloat32Array:
	var pts := drawn_line(l)
	var from: Vector2 = _shore_rect().position
	var full: float = float(l.hw) + extra
	var run := 0.0
	for i in pts.size() - 1:
		var a := pts[i]
		var ab := pts[i + 1] - a
		var long := maxf(ab.length(), 0.01)
		var h0 := full
		var h1 := full
		if bool(l.spring):
			h0 = lerpf(SPRING_HW, full, smoothstep(0.0, SPRING_RUN, run))
			h1 = lerpf(SPRING_HW, full, smoothstep(0.0, SPRING_RUN, run + long))
		run += long
		var box := Rect2(a, Vector2.ZERO).expand(a + ab).grow(full + SHORE_FAR)
		var x0 := maxi(0, floori((box.position.x - from.x) / SHORE_CELL))
		var x1 := mini(w - 1, ceili((box.end.x - from.x) / SHORE_CELL))
		var y0 := maxi(0, floori((box.position.y - from.y) / SHORE_CELL))
		var y1 := mini(into.size() / w - 1, ceili((box.end.y - from.y) / SHORE_CELL))
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var q := from + Vector2(x + 0.5, y + 0.5) * SHORE_CELL - a
				var t := clampf(q.dot(ab) / (long * long), 0.0, 1.0)
				var d := q.distance_to(ab * t) - lerpf(h0, h1, t)
				if d < into[y * w + x]:
					into[y * w + x] = d
	return into

static func _sd_texture(sd: PackedFloat32Array, w: int) -> ImageTexture:
	var im := Image.create_from_data(w, sd.size() / w, false, Image.FORMAT_RF, sd.to_byte_array())
	im.convert(Image.FORMAT_RH)   # half floats: every graphics card can smooth between those
	return ImageTexture.create_from_image(im)

## How far each spot is from the water's edge at this flood level: [every water, just the
## river and the pond]. See forest_shore.gdshaderinc.
static func _shore_maps(lvl: int) -> Array:
	if _shore.has(lvl):
		return _shore[lvl]
	ensure_built()
	var r := _shore_rect()
	var w := int(r.size.x / SHORE_CELL)
	var big := PackedFloat32Array()
	big.resize(w * int(r.size.y / SHORE_CELL))
	big.fill(SHORE_FAR)
	for l in _lines:
		if int(l.code) == DEEP:
			big = _measured(big, w, l, _widened(l, lvl))
	var rad := Vector2(POND.rx, POND.ry) + Vector2.ONE * float([0.0, 10.0, 22.0][lvl])
	var from: Vector2 = (POND.c as Vector2) - rad - Vector2.ONE * SHORE_FAR
	for y in int((rad.y + SHORE_FAR) * 2.0 / SHORE_CELL):
		for x in int((rad.x + SHORE_FAR) * 2.0 / SHORE_CELL):
			var c := Vector2i(((from - r.position) / SHORE_CELL).floor()) + Vector2i(x, y)
			var q: Vector2 = r.position + (Vector2(c) + Vector2.ONE * 0.5) * SHORE_CELL - (POND.c as Vector2)
			var k := (q / rad).length()
			var d := k * (k - 1.0) / maxf((q / (rad * rad)).length(), 0.0001)   # near enough, for an ellipse
			big[c.y * w + c.x] = minf(big[c.y * w + c.x], d)
	var brooks := PackedFloat32Array()
	brooks.resize(big.size())
	brooks.fill(SHORE_FAR)
	for l in _lines:
		if int(l.code) != DEEP:
			brooks = _measured(brooks, w, l, _widened(l, lvl))
	var all := big.duplicate()
	for i in all.size():
		var b := brooks[i]
		if b < SHORE_FAR:
			var h := maxf(MOUTH - absf(b - all[i]), 0.0) / MOUTH
			all[i] = minf(b, all[i]) - h * h * MOUTH * 0.25
	_shore[lvl] = [_sd_texture(all, w), _sd_texture(big, w)]
	return _shore[lvl]

static func _set_shore(m: ShaderMaterial, lvl: int) -> void:
	var maps := _shore_maps(lvl)
	m.set_shader_parameter("noise_tex", _noise_tex)
	m.set_shader_parameter("sd_all", maps[0])
	m.set_shader_parameter("sd_big", maps[1])
	m.set_shader_parameter("sd_from", _shore_rect().position)
	m.set_shader_parameter("sd_size", _shore_rect().size)

## The wading places: the water runs thin and clear over them.
func _shoals() -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in _shallows:
		out.append(Vector3(s.pos.x, s.pos.y, float(s.r)))
	for c in crossings():
		if str(c.kind) == "ford" and out.size() < 6:
			out.append(Vector3(c.pos.x, c.pos.y, 125.0))
	while out.size() < 6:
		out.append(Vector3.ZERO)
	return out

func _build_water_fx() -> void:
	if not ResourceLoader.exists(WATER_SHADER) or not _floor_textures():
		return
	_water_textures()
	var lvl: int = maxi(visit_flood, 0)
	_water_fx = Node2D.new()
	_water_fx.name = "WaterFX"
	_water_fx.show_behind_parent = true
	add_child(_water_fx)
	var banks := Node2D.new()
	banks.name = "Banks"
	var bm := ShaderMaterial.new()
	bm.shader = load(BANK_SHADER)
	_set_shore(bm, lvl)
	bm.set_shader_parameter("f_mud", _floor_tex["mud"])
	bm.set_shader_parameter("f_rock", _floor_tex["rock"])
	bm.set_shader_parameter("snow", 1.0 if visit_snowy else 0.0)
	bm.set_shader_parameter("frost", 1.0 if _season_now == 0 else 0.0)
	bm.set_shader_parameter("brown", [0.0, 0.5, 1.0][lvl])
	banks.material = bm
	banks.draw.connect(func(): banks.draw_rect(_shore_rect(), Color.WHITE))
	_water_fx.add_child(banks)
	# the water
	var shoals := _shoals()
	var pc: Vector2 = POND.c
	var pw := Polygon2D.new()
	pw.name = "Water_pond"
	var size := Vector2(POND.rx, POND.ry) + Vector2.ONE * (float([0.0, 10.0, 22.0][lvl]) + WATER_ROOM)
	var poly := _ell(pc, size.x, size.y, 40)
	var uv := PackedVector2Array()
	for q in poly:
		uv.append((q - pc + size) / (size * 2.0) * 4.0)
	pw.polygon = poly
	pw.texture = _white_tex
	pw.uv = uv
	var pm := _water_mat(DEEP, size.x * 2.0, true, visit_frozen)
	pm.set_shader_parameter("pond_size", size * 2.0)
	_set_shore(pm, lvl)
	pm.set_shader_parameter("shored", 1.0)
	pm.set_shader_parameter("reach", 95.0)
	pw.material = pm
	_water_fx.add_child(pw)
	# on ice days the running brooks go first, so they slip in under the river's ice
	var order: Array = _lines.filter(func(l): return bool(l.spring)) + _lines.filter(func(l): return not bool(l.spring)) if visit_frozen else _lines
	for l in order:
		var code: int = l.code
		var wl := Line2D.new()
		wl.name = "Water_%s" % str(l.id)
		wl.points = drawn_line(l)
		wl.width = (float(l.hw) + _widened(l, lvl) + WATER_ROOM) * 2.0
		wl.texture = _white_tex
		wl.texture_mode = Line2D.LINE_TEXTURE_TILE
		wl.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		wl.joint_mode = Line2D.LINE_JOINT_ROUND
		wl.begin_cap_mode = Line2D.LINE_CAP_ROUND
		wl.end_cap_mode = Line2D.LINE_CAP_ROUND
		var m := _water_mat(code, wl.width, false, visit_frozen and not bool(l.spring))
		_set_shore(m, lvl)
		m.set_shader_parameter("shored", 1.0)
		m.set_shader_parameter("brook", 0.0 if code == DEEP else 1.0)
		m.set_shader_parameter("reach", 46.0 if code == DEEP else 34.0)
		if lvl == 0:
			m.set_shader_parameter("clear", 0.28)
			m.set_shader_parameter("murk", 0.9 if code == DEEP else 0.72)
		else:
			m.set_shader_parameter("clear", 0.75)
		m.set_shader_parameter("shoals", shoals)
		wl.material = m
		_water_fx.add_child(wl)

# ── Blender-baked floors (12-02: "each one have a unique floor under it ... more natural") ──
# art work/forest floors 3d/build_forest_floors.py → one seamless tile per ground kind.
# One rect over the grid draws them all (forest_floor.gdshader): a tiny image holds each
# cell's kind and the shader wobbles the borders with noise, so no circles and no grid.
const FLOOR_SHADER := "res://scripts/forest/forest_floor.gdshader"
const FLOOR_DIR := "res://assets/forest/floors/"
const FLOOR_KEYS: Array = ["litter", "meadow", "tall", "thicket", "rock", "mud"]
const MARSH_REEDS := 6           # type-map value: tall grass in the marsh (reeds) — darker
# per kind, per season [winter, spring, summer, fall]: rgb multiply, w = saturation
const FLOOR_TINT: Dictionary = {
	"litter":  [Vector4(0.95, 0.95, 0.98, 0.8), Vector4(1.0, 1.04, 0.98, 1.05), Vector4(1, 1, 1, 1), Vector4(1.22, 0.98, 0.74, 1.1)],
	"meadow":  [Vector4(1.08, 0.92, 0.78, 0.35), Vector4(0.95, 1.08, 0.88, 1.1), Vector4(1, 1, 1, 1), Vector4(1.14, 1.0, 0.74, 0.8)],
	"tall":    [Vector4(1.3, 1.12, 0.92, 0.3), Vector4(0.88, 1.06, 0.84, 1.15), Vector4(1, 1, 1, 1), Vector4(1.3, 1.1, 0.78, 0.8)],
	"thicket": [Vector4(1.1, 1.06, 1.06, 0.6), Vector4(1, 1, 1, 1), Vector4(1, 1, 1, 1), Vector4(1.1, 1.0, 0.9, 1.0)],
	"rock":    [Vector4(1.1, 1.12, 1.18, 0.7), Vector4(1, 1, 1, 1), Vector4(1, 1, 1, 1), Vector4(1.02, 1.0, 0.97, 1.0)],
	"mud":     [Vector4(0.95, 0.95, 1.0, 0.8), Vector4(1, 1, 1, 1), Vector4(1, 1, 1, 1), Vector4(1, 1, 1, 1)],
}
const FLOOR_PAST := 1300.0       # the ground runs on this far under the trees past the edge (forest_edge.gd)
static var _floor_tex: Dictionary = {}
var _floor: Node2D = null
var _floor_mat: ShaderMaterial = null
var _type_tex: ImageTexture = null

## Load the floor tiles once, with mipmaps (they're seen zoomed right out too).
static func _floor_textures() -> bool:
	if _floor_tex.size() == FLOOR_KEYS.size():
		return true
	for k in FLOOR_KEYS:
		var path: String = FLOOR_DIR + "floor_%s.png" % k
		if not ResourceLoader.exists(path):
			return false
		var t = load(path)
		if not (t is Texture2D):
			return false
		var img: Image = (t as Texture2D).get_image()
		if img == null:
			return false
		if img.is_compressed():
			img.decompress()
		img.generate_mipmaps()
		_floor_tex[k] = ImageTexture.create_from_image(img)
	return true

## One pixel per ground cell: its kind (the mountains + the still's hollow draw over theirs).
static func floor_type_image() -> Image:
	var im := Image.create(COLS, ROWS, false, Image.FORMAT_R8)
	for cy in ROWS:
		for cx in COLS:
			var v: int = G.LITTER
			var z: int = _zone[cy * COLS + cx]
			if z == SPECIAL:   # round the mountain's foot; grass in the still's hollow
				if cell_center(Vector2i(cx, cy)).distance_to(Moonshine.STILL_POS) < Moonshine.VALLEY_RADIUS + 40.0:
					v = G.MEADOW
			else:
				v = ground_at_cell(Vector2i(cx, cy))
				if v == G.TALL and z == 7:   # ZONES[7] = the marsh
					v = MARSH_REEDS
			im.set_pixel(cx, cy, Color(v / 255.0, 0, 0))
	return im

func _build_floor() -> void:
	if not _floor_textures():
		return
	_water_textures()   # the shared noise
	_type_tex = ImageTexture.create_from_image(floor_type_image())
	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = load(FLOOR_SHADER)
	_floor_mat.set_shader_parameter("type_map", _type_tex)
	_floor_mat.set_shader_parameter("noise_tex", _noise_tex)
	_floor_mat.set_shader_parameter("grid", Vector2(COLS, ROWS))
	_floor_mat.set_shader_parameter("cell", GCELL)
	for k in FLOOR_KEYS:
		_floor_mat.set_shader_parameter("f_" + str(k), _floor_tex[k])
	_apply_floor_tints()
	_floor = Node2D.new()
	_floor.name = "Floor"
	_floor.material = _floor_mat
	_floor.draw.connect(func(): _floor.draw_rect(Rect2(0, 0, COLS * GCELL, ROWS * GCELL).grow(FLOOR_PAST), Color.WHITE))
	_art_root.add_child(_floor)
	_art_root.move_child(_floor, 0)

func _apply_floor_tints() -> void:
	if _floor_mat == null:
		return
	for k in FLOOR_KEYS:
		var t: Vector4 = FLOOR_TINT[k][clampi(_season_now, 0, 3)]
		if k == "mud" and visit_flood >= 1:
			t = Vector4(t.x * 0.8, t.y * 0.8, t.z * 0.82, t.w)   # soaked
		_floor_mat.set_shader_parameter("t_" + str(k), t)
	_floor_mat.set_shader_parameter("snow", 1.0 if visit_snowy else 0.0)
	_floor_mat.set_shader_parameter("frost", 1.0 if _season_now == 0 else 0.0)

func _on_ground_changed() -> void:
	if _type_tex:
		_type_tex.update(floor_type_image())
	refresh_crossings()
	_rebuild_bodies()
	queue_redraw()
	if _art_root:
		for ch in _art_root.get_children():
			(ch as Node2D).queue_redraw()

static func _clear_body(b: StaticBody2D) -> void:
	for c in b.get_children():
		b.remove_child(c)
		c.free()

static func _add_rect(b: StaticBody2D, r: Rect2) -> void:
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = r.size
	cs.shape = sh
	cs.position = r.get_center()
	b.add_child(cs)

## Rows of blocked cells → one rectangle per run.
static func _add_runs(b: StaticBody2D, rows: Dictionary, cell: float) -> void:
	for y in rows:
		var xs: Array = rows[y]
		xs.sort()
		var start: int = xs[0]
		var prev: int = xs[0]
		for j in range(1, xs.size() + 1):
			if j < xs.size() and int(xs[j]) == prev + 1:
				prev = xs[j]
				continue
			_add_rect(b, Rect2(start * cell, int(y) * cell, (prev - start + 1) * cell, cell))
			if j < xs.size():
				start = xs[j]
				prev = xs[j]

func _rebuild_bodies() -> void:
	_clear_body(_water_body)
	_clear_body(_bramble_body)
	var xs := crossings()
	var rows: Dictionary = {}
	for k in _water:
		var cell: Vector2i = k
		if _passable_code(_wcenter(cell), int(_water[k]), visit_flood, visit_frozen, xs):
			continue
		if not rows.has(cell.y):
			rows[cell.y] = []
		rows[cell.y].append(cell.x)
	_add_runs(_water_body, rows, WCELL)
	var brows: Dictionary = {}
	for cy in ROWS:
		for cx in COLS:
			if ground_at_cell(Vector2i(cx, cy)) == G.THICKET:
				if not brows.has(cy):
					brows[cy] = []
				brows[cy].append(cx)
	_add_runs(_bramble_body, brows, GCELL)

# ── ground art ────────────────────────────────────────────────────────────────
static func _ell(c: Vector2, rx: float, ry: float, n: int = 10) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		out.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return out

func _meadow_col() -> Color:
	return [Color(0.32, 0.33, 0.26), Color(0.25, 0.41, 0.16), Color(0.28, 0.4, 0.15), Color(0.34, 0.36, 0.16)][_season_now]

func _tall_col() -> Color:
	return [Color(0.46, 0.43, 0.34), Color(0.29, 0.41, 0.14), Color(0.37, 0.43, 0.15), Color(0.55, 0.47, 0.2)][_season_now]

func _draw_chunk(ci: Node2D, cx0: int, cy0: int) -> void:
	var rng := RandomNumberGenerator.new()
	var wet: bool = visit_flood >= 1
	var marsh_i: int = 7
	# pass 1 — the ground colour, as soft overlapping blobs (no grid look). Skipped when the
	# Blender-baked floors are in (forest_floor.gdshader draws the ground instead).
	for cy in (range(cy0, mini(cy0 + CHUNK, ROWS)) if _floor == null else []):
		for cx in range(cx0, mini(cx0 + CHUNK, COLS)):
			var c := Vector2i(cx, cy)
			if _zone[cy * COLS + cx] == SPECIAL:
				continue
			var g := ground_at_cell(c)
			rng.seed = cx * 7919 + cy * 104729
			var p := cell_center(c) + Vector2(rng.randf_range(-10, 10), rng.randf_range(-10, 10))
			match g:
				G.LITTER:
					if rng.randf() < 0.35:
						ci.draw_circle(p, 50.0, Color(0.14, 0.19, 0.09, 0.55))
				G.MEADOW:
					ci.draw_circle(p, 58.0, _meadow_col())
				G.TALL:
					ci.draw_circle(p, 56.0, _tall_col() if _zone[cy * COLS + cx] != marsh_i else _tall_col().darkened(0.12))
				G.THICKET:
					ci.draw_circle(p, 54.0, Color(0.07, 0.13, 0.05))
				G.ROCK:
					ci.draw_circle(p, 56.0, Color(0.36, 0.35, 0.32))
				G.MUD:
					ci.draw_circle(p, 56.0, Color(0.24, 0.18, 0.1) if wet else Color(0.27, 0.21, 0.12))
	# pass 2 — what grows / lies on it: the Blender-baked props when they're there,
	# else the code-drawn fallback below
	if not _art_tex.is_empty():
		_draw_chunk_art(ci, cx0, cy0)
		return
	for cy in range(cy0, mini(cy0 + CHUNK, ROWS)):
		for cx in range(cx0, mini(cx0 + CHUNK, COLS)):
			var c := Vector2i(cx, cy)
			if _zone[cy * COLS + cx] == SPECIAL:
				continue
			var g := ground_at_cell(c)
			rng.seed = cx * 3571 + cy * 65537 + 11
			var p0 := cell_center(c)
			match g:
				G.LITTER:
					if is_cleared_thicket(c):
						for i in 6:
							var q := p0 + Vector2(rng.randf_range(-34, 34), rng.randf_range(-34, 34))
							ci.draw_line(q, q + Vector2(rng.randf_range(-6, 6), -8), Color(0.38, 0.24, 0.18), 2.0)
					var leaves: int = 5 if _season_now == 3 else 2
					for i in leaves:
						var q := p0 + Vector2(rng.randf_range(-38, 38), rng.randf_range(-38, 38))
						var lc := Color(0.62, 0.36, 0.12, 0.8) if _season_now == 3 and rng.randf() < 0.6 else Color(0.3, 0.23, 0.12, 0.6)
						ci.draw_circle(q, rng.randf_range(2.0, 3.5), lc)
				G.MEADOW:
					var mc := _meadow_col()
					for i in 7:
						var q := p0 + Vector2(rng.randf_range(-40, 40), rng.randf_range(-40, 40))
						ci.draw_line(q, q + Vector2(rng.randf_range(-3, 3), -6), mc.lightened(0.18), 1.5)
					if _season_now == 1 or _season_now == 2:
						var flowers := [Color(0.95, 0.93, 0.85), Color(0.98, 0.82, 0.25), Color(0.7, 0.55, 0.9), Color(0.95, 0.5, 0.6)]
						for i in 3:
							var q := p0 + Vector2(rng.randf_range(-38, 38), rng.randf_range(-38, 38))
							ci.draw_circle(q, 2.6, flowers[rng.randi() % flowers.size()])
				G.TALL:
					var tc := _tall_col()
					var reeds: bool = _zone[cy * COLS + cx] == marsh_i
					for i in 11:
						var q := p0 + Vector2(rng.randf_range(-40, 40), rng.randf_range(-38, 42))
						var h := rng.randf_range(12.0, 22.0)
						var lean := rng.randf_range(-5.0, 5.0)
						ci.draw_line(q, q + Vector2(lean, -h), tc.darkened(0.25) if i % 2 == 0 else tc.lightened(0.15), 1.6)
						if reeds and i % 4 == 0 and _season_now != 0:
							ci.draw_colored_polygon(_ell(q + Vector2(lean, -h - 3), 2.2, 5.0, 8), Color(0.38, 0.24, 0.12))
						elif not reeds and i % 5 == 0 and (_season_now == 2 or _season_now == 3):
							ci.draw_circle(q + Vector2(lean, -h), 2.0, tc.lightened(0.35))
				G.THICKET:
					for i in 5:
						var q := p0 + Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30))
						ci.draw_circle(q, rng.randf_range(15, 23), Color(0.1, 0.21, 0.08) if i % 2 == 0 else Color(0.13, 0.26, 0.1))
					for i in 4:
						var q := p0 + Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30))
						ci.draw_arc(q, rng.randf_range(10, 18), rng.randf_range(0, PI), rng.randf_range(PI, TAU), 8, Color(0.36, 0.17, 0.2), 1.6)
					if _season_now == 2 or _season_now == 3:
						for i in 5:
							var q := p0 + Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30))
							ci.draw_circle(q, 2.4, Color(0.18, 0.05, 0.16) if rng.randf() < 0.5 else Color(0.62, 0.1, 0.2))
				G.ROCK:
					for i in 4:
						var q := p0 + Vector2(rng.randf_range(-34, 34), rng.randf_range(-34, 34))
						var r := rng.randf_range(5.0, 13.0)
						ci.draw_circle(q + Vector2(2, 3), r, Color(0.24, 0.23, 0.21))
						ci.draw_circle(q, r, Color(0.5, 0.49, 0.45))
					if rng.randf() < 0.25:
						var q := p0 + Vector2(rng.randf_range(-16, 16), rng.randf_range(-16, 16))
						var r2 := rng.randf_range(18.0, 26.0)
						ci.draw_circle(q + Vector2(4, 5), r2, Color(0.22, 0.21, 0.19))
						ci.draw_circle(q, r2, Color(0.46, 0.45, 0.41))
						ci.draw_circle(q + Vector2(-r2 * 0.3, -r2 * 0.3), r2 * 0.35, Color(0.58, 0.57, 0.53))
				G.MUD:
					var pools: int = 3 if wet else 1
					for i in pools:
						var q := p0 + Vector2(rng.randf_range(-28, 28), rng.randf_range(-28, 28))
						ci.draw_colored_polygon(_ell(q, rng.randf_range(10, 20), rng.randf_range(5, 10)), Color(0.33, 0.4, 0.46, 0.75))
					for i in 3:
						var q := p0 + Vector2(rng.randf_range(-36, 36), rng.randf_range(-36, 36))
						ci.draw_circle(q, 2.5, Color(0.18, 0.13, 0.07))

# ── baked props (art work/forest ground 3d/build_forest_ground.py) ────────────
# Rendered in the packaging-line house look at 2× game scale; anchor = where the
# prop meets the ground, in sprite pixels. Grass is baked near-white ("Tint") so
# the season colour comes from modulate.
const ART_DIR := "res://assets/forest/ground/"
static var _art_meta: Dictionary = {}
static var _art_tex: Dictionary = {}
static var _art_tried := false

static func art_load() -> void:
	if _art_tried:
		return
	_art_tried = true
	var f := FileAccess.open(ART_DIR + "forest_ground_meta.json", FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		return
	for k in d:
		if typeof(d[k]) != TYPE_DICTIONARY:
			continue
		var path: String = ART_DIR + str(k) + ".png"
		if not ResourceLoader.exists(path):
			continue
		var t = load(path)
		if t is Texture2D:
			_art_tex[str(k)] = t
			_art_meta[str(k)] = d[k]

static func has_art(key: String) -> bool:
	return _art_tex.has(key)

## Draw baked prop `key` with its ground point at `at` (in ci's space).
static func _sprite(ci: CanvasItem, key: String, at: Vector2, mod: Color = Color.WHITE, s: float = 1.0) -> bool:
	var t: Texture2D = _art_tex.get(key)
	if t == null:
		return false
	var m: Dictionary = _art_meta[key]
	var an: Array = m.anchor
	var k: float = 0.5 * s
	ci.draw_texture_rect(t, Rect2(at - Vector2(float(an[0]), float(an[1])) * k, Vector2(float(m.w), float(m.h)) * k), false, mod)
	return true

const FLOWERS: Array = ["white", "yellow", "violet", "pink"]

func _draw_chunk_art(ci: Node2D, cx0: int, cy0: int) -> void:
	var rng := RandomNumberGenerator.new()
	var wet: bool = visit_flood >= 1
	var marsh_i: int = 7
	var winter: bool = _season_now == 0
	var berries: bool = _season_now == 2 or _season_now == 3
	var dead := Color(0.86, 0.74, 0.58)    # winter-browned
	var items: Array = []                   # [ground y, key, pos, modulate, scale]
	for cy in range(cy0, mini(cy0 + CHUNK, ROWS)):
		for cx in range(cx0, mini(cx0 + CHUNK, COLS)):
			var c := Vector2i(cx, cy)
			if _zone[cy * COLS + cx] == SPECIAL:
				continue
			var g := ground_at_cell(c)
			rng.seed = cx * 3571 + cy * 65537 + 11
			var p0 := cell_center(c)
			match g:
				G.LITTER:
					if is_cleared_thicket(c):
						for i in 6:
							var q := p0 + Vector2(rng.randf_range(-34, 34), rng.randf_range(-34, 34))
							ci.draw_line(q, q + Vector2(rng.randf_range(-6, 6), -8), Color(0.38, 0.24, 0.18), 2.0)
					var leaves: int = (5 if _season_now == 3 else 2) if _floor == null else 0   # the baked floor has its leaves
					for i in leaves:
						var q := p0 + Vector2(rng.randf_range(-38, 38), rng.randf_range(-38, 38))
						var lc := Color(0.62, 0.36, 0.12, 0.8) if _season_now == 3 and rng.randf() < 0.6 else Color(0.3, 0.23, 0.12, 0.6)
						ci.draw_circle(q, rng.randf_range(2.0, 3.5), lc)
					if not winter and not is_cleared_thicket(c) and rng.randf() < 0.16:
						var q := p0 + Vector2(rng.randf_range(-26, 26), rng.randf_range(-26, 26))
						items.append([q.y, "fern_%d" % rng.randi_range(0, 2), q,
								Color(1.0, 0.82, 0.55) if _season_now == 3 else Color.WHITE, rng.randf_range(0.8, 1.1)])
					if _season_now == 3 and rng.randf() < 0.08:
						var q := p0 + Vector2(rng.randf_range(-26, 26), rng.randf_range(-26, 26))
						items.append([q.y, "mushrooms_%d" % rng.randi_range(0, 1), q, Color.WHITE, rng.randf_range(0.85, 1.1)])
				G.MEADOW:
					var mc := _meadow_col()
					for i in (4 if _floor == null else 0):
						var q := p0 + Vector2(rng.randf_range(-40, 40), rng.randf_range(-40, 40))
						ci.draw_line(q, q + Vector2(rng.randf_range(-3, 3), -6), mc.lightened(0.18), 1.5)
					if _season_now == 1 or _season_now == 2:
						var kind: String = FLOWERS[rng.randi() % FLOWERS.size()]   # one kind to a patch
						for i in maxi(rng.randi_range(-2, 3), 0):
							var q := p0 + Vector2(rng.randf_range(-38, 38), rng.randf_range(-38, 38))
							items.append([q.y, "flower_%s_%d" % [kind, rng.randi_range(0, 1)], q, Color.WHITE, rng.randf_range(0.8, 1.1)])
					for i in 2:
						var q := p0 + Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30))
						items.append([q.y, "grass_s_%d" % rng.randi_range(0, 2), q, mc.lightened(0.3), rng.randf_range(0.85, 1.15)])
				G.TALL:
					var reeds: bool = _zone[cy * COLS + cx] == marsh_i
					var tc := _tall_col()
					for i in 3:
						var q := p0 + Vector2(rng.randf_range(-30, 30), rng.randf_range(-28, 32))
						if reeds:
							items.append([q.y, "reeds_%d" % rng.randi_range(0, 2), q, dead if winter else Color.WHITE, rng.randf_range(0.85, 1.1)])
						else:
							items.append([q.y, "grass_t_%d" % rng.randi_range(0, 3), q, tc.lightened(0.4), rng.randf_range(0.8, 1.1)])
				G.THICKET:
					for i in 4:
						var q := p0 + Vector2(rng.randf_range(-24, 24), rng.randf_range(-22, 26))
						var key := ("bramble_b_%d" if berries else "bramble_%d") % rng.randi_range(0, 2)
						items.append([q.y, key, q, Color(0.72, 0.62, 0.55) if winter else Color.WHITE, rng.randf_range(0.85, 1.05)])
				G.ROCK:
					for i in rng.randi_range(2, 3):
						var q := p0 + Vector2(rng.randf_range(-32, 32), rng.randf_range(-32, 32))
						items.append([q.y, "rock_s_%d" % rng.randi_range(0, 5), q, Color.WHITE, rng.randf_range(0.8, 1.3)])
					if rng.randf() < 0.25:
						var q := p0 + Vector2(rng.randf_range(-14, 14), rng.randf_range(-14, 14))
						items.append([q.y, "rock_b_%d" % rng.randi_range(0, 3), q,
								Color(0.95, 0.97, 1.0) if winter else Color.WHITE, rng.randf_range(0.85, 1.15)])
				G.MUD:   # the baked floor has its own puddles: only a flood adds more
					var pools: int = (3 if wet else 1) if _floor == null else (2 if wet else 0)
					for i in pools:
						var q := p0 + Vector2(rng.randf_range(-28, 28), rng.randf_range(-28, 28))
						ci.draw_colored_polygon(_ell(q, rng.randf_range(10, 20), rng.randf_range(5, 10)), Color(0.33, 0.4, 0.46, 0.75))
					for i in (3 if _floor == null else 0):
						var q := p0 + Vector2(rng.randf_range(-36, 36), rng.randf_range(-36, 36))
						ci.draw_circle(q, 2.5, Color(0.18, 0.13, 0.07))
	items.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for it in items:
		var key := str(it[1])
		var mod: Color = it[3]
		# Layer 1: decorative background foliage stays muted / cooler so interactive
		# plants (outlined + colour-popped) read as the ones you can pick.
		if key.begins_with("fern_") or key.begins_with("grass_") or key.begins_with("reeds_") or key.begins_with("bramble"):
			mod = PlantReadability.mute_bg(mod)
		_sprite(ci, key, it[2], mod, float(it[4]))

# ── creek art ─────────────────────────────────────────────────────────────────
func _thick(pts: PackedVector2Array, half: float, col: Color) -> void:
	draw_polyline(pts, col, half * 2.0)
	for p in pts:
		draw_circle(p, half, col)

func _draw() -> void:
	var lvl: int = maxi(visit_flood, 0)
	var frz: bool = visit_frozen
	var widen: float = [0.0, 10.0, 22.0][lvl]
	var bank := Color(0.75, 0.78, 0.77) if frz else Color(0.2, 0.24, 0.12)
	var rng := RandomNumberGenerator.new()
	# the pond (under the creeks that feed it)
	var pc: Vector2 = POND.c
	if _water_fx == null:   # code-drawn water (the shader + baked banks replace it)
		draw_colored_polygon(_ell(pc, POND.rx + 16.0 + widen, POND.ry + 16.0 + widen, 28), bank)
		draw_colored_polygon(_ell(pc, POND.rx + widen, POND.ry + widen, 28), _water_col(DEEP, lvl, frz, false))
		draw_colored_polygon(_ell(pc, (POND.rx + widen) * 0.6, (POND.ry + widen) * 0.6, 24), _water_col(DEEP, lvl, frz, true))
	rng.seed = 4242
	if not frz and (_season_now == 2 or _season_now == 1):
		for i in 13:
			var a := rng.randf() * TAU
			var q: Vector2 = pc + Vector2(cos(a) * POND.rx * rng.randf_range(0.3, 0.8), sin(a) * POND.ry * rng.randf_range(0.3, 0.8))
			if _on_dock(q):
				continue
			_sprite(self, "lily_%d" % (i % 3), q, Color.WHITE, rng.randf_range(0.85, 1.15))
	for l in (_lines if _water_fx == null else []):
		var pts: PackedVector2Array = l.pts
		var code: int = l.code
		var hw: float = float(l.hw) + (widen if code == DEEP else widen * 0.6)
		_thick(pts, hw + 12.0, bank)
		_thick(pts, hw, _water_col(code, lvl, frz, false))
		_thick(pts, hw * 0.5, _water_col(code, lvl, frz, true))
		rng.seed = hash(str(l.id))
		for i in range(2, pts.size() - 1, 3):
			var t: Vector2 = (pts[i + 1] - pts[i]).normalized()
			var nrm := Vector2(-t.y, t.x)
			var q: Vector2 = pts[i] + nrm * rng.randf_range(-0.55, 0.55) * hw
			if frz:
				draw_line(q, q + Vector2(rng.randf_range(-14, 14), rng.randf_range(-10, 10)), Color(0.95, 0.97, 1.0, 0.8), 1.5)
			else:
				draw_line(q, q + t * rng.randf_range(8, 16), Color(0.75, 0.88, 0.97, 0.55), 2.0)
			if code == BROOK and not frz and i % 2 == 1:
				draw_circle(pts[i] + nrm * rng.randf_range(-0.6, 0.6) * hw, rng.randf_range(3, 6), Color(0.5, 0.48, 0.42))
	if not _art_tex.is_empty():
		_draw_banks(lvl, frz, widen)
	for s in _shallows:
		_draw_shallows(s, lvl, frz, rng)
	for c in crossings():
		_draw_crossing(c, lvl, frz and not is_spring_fed(str(c.creek)))

## What grows and lies along the water: stones, ferns, long grass and reeds on the banks,
## rocks and driftwood in the stream (art only: nothing here is solid).
func _draw_banks(lvl: int, frz: bool, widen: float) -> void:
	var rng := RandomNumberGenerator.new()
	var items: Array = []
	var clear: Array = []      # [pos, radius]: crossings and the ways up to them, springs, finds
	for c in crossings():
		clear.append([c.pos, float(c.half) + float(c.hw) + 55.0])
	for w in Trails.SPRINGS:
		clear.append([Trails.SPRINGS[w].pos, 90.0])
	var is_clear := func(q: Vector2) -> bool:
		for c in clear:
			if (c[0] as Vector2).distance_to(q) < float(c[1]):
				return false
		return true
	# where creeks meet, one's bank is the other's water
	var in_other := func(q: Vector2, own: Dictionary) -> bool:
		for o in _lines:
			if o != own and _dist_to_path(q, Array(o.pts)) < float(o.hw) + widen + 8.0:
				return true
		return ((q - (POND.c as Vector2)) / (Vector2(POND.rx, POND.ry) + Vector2.ONE * (widen + 8.0))).length() < 1.0
	var cold := Color(0.95, 0.97, 1.0) if frz else Color.WHITE
	var dead := Color(0.86, 0.74, 0.58)
	var winter: bool = _season_now == 0
	for l in _lines:
		var pts: PackedVector2Array = drawn_line(l)
		var river: bool = int(l.code) == DEEP
		var hw: float = float(l.hw) + (widen if river else widen * 0.6)
		rng.seed = hash(str(l.id)) + 77
		var run := 0.0
		var next := 60.0
		for i in pts.size() - 1:
			var seg := pts[i + 1] - pts[i]
			var t: Vector2 = seg.normalized()
			var nrm := Vector2(-t.y, t.x)
			while next < run + seg.length():
				var mid := pts[i] + t * (next - run)
				next += rng.randf_range(34.0, 78.0) if river else rng.randf_range(38.0, 90.0)
				# a clump of one kind at the edge …
				var side: float = 1.0 if rng.randf() < 0.5 else -1.0
				var roll := rng.randf()
				var kind := "reeds" if roll < (0.34 if river else 0.12) else ("fern" if roll < 0.5 else ("grass_t" if roll < 0.72 else "rock_s"))
				var along := 0.0
				for k in rng.randi_range(1, 4):
					var q := mid + t * along + nrm * side * (hw + (rng.randf_range(-5.0, 6.0) if kind == "reeds" else rng.randf_range(5.0, 24.0)))
					along += rng.randf_range(13.0, 24.0)
					var n := {"reeds": 3, "fern": 3, "grass_t": 4, "rock_s": 6}[kind] as int
					var key := "%s_%d" % [kind, rng.randi_range(0, n - 1)]
					var size := rng.randf_range(0.7, 1.05)
					if not is_clear.call(q) or in_other.call(q, l) or (kind == "fern" and winter):
						continue
					var col := cold
					if kind != "rock_s":
						col = dead if winter else (_tall_col().lightened(0.4) if kind == "grass_t" else (Color(1.0, 0.82, 0.55) if kind == "fern" and _season_now == 3 else Color.WHITE))
						col = PlantReadability.mute_bg(col)
					items.append([q.y, key, q, col, size])
				# … and now and then a rock out in the stream
				if rng.randf() < (0.3 if river else 0.34):
					var q := mid + nrm * rng.randf_range(-0.72, 0.72) * hw
					var key := "wrock_%d" % rng.randi_range(0, 4)
					if is_clear.call(q) and lvl < 2 and not in_other.call(q, l):
						items.append([q.y, key, q, cold, rng.randf_range(0.8, 1.2) if river else rng.randf_range(0.45, 0.7)])
				if rng.randf() < 0.05:
					var q := mid + nrm * side * (hw - 2.0)
					if is_clear.call(q) and not in_other.call(q, l):
						items.append([q.y, "driftwood_%d" % rng.randi_range(0, 1), q, cold, 1.0])
			run += seg.length()
	if _season_now != 0:
		rng.seed = 5151
		var pc: Vector2 = POND.c
		for i in 22:
			var a := TAU * float(i) / 22.0 + rng.randf_range(-0.08, 0.08)
			var q: Vector2 = pc + Vector2(cos(a) * (POND.rx + widen + 6.0), sin(a) * (POND.ry + widen + 6.0))
			items.append([q.y, "reeds_%d" % rng.randi_range(0, 2), q, Color.WHITE, rng.randf_range(0.8, 1.05)])
	items.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for it in items:
		_sprite(self, str(it[1]), it[2], it[3], float(it[4]))

## A crossing from the baked set: nearest of the 8 headings (4 for the dam), turned the
## last few degrees, scaled to this creek's width. False → code-draw it.
func _draw_crossing_art(c: Dictionary, shut: bool, frz: bool) -> bool:
	var kind: String = str(c.kind)
	var t: Vector2 = c.tan
	var nrm := Vector2(-t.y, t.x)
	var ang: float = fposmod(rad_to_deg(nrm.angle()), 180.0)
	var step: float = 45.0 if kind == "dam" else 22.5
	var hd: float = fposmod(roundf(ang / step) * step, 180.0)
	var resid: float = deg_to_rad(wrapf(ang - hd, -90.0, 90.0))
	var hw: float = float(c.hw)
	var size: String = "m" if hw > 40.0 or kind == "ford" else "b"
	var key := "%s_%s_%d" % [kind, size, int(hd)]
	if not _art_tex.has(key):
		return false
	var s: float = (hw + 34.0) / ((55.0 if size == "m" else 30.0) + 34.0)
	var mod := Color.WHITE
	if shut:
		mod = Color(0.5, 0.58, 0.62, 0.55)    # under the flood
	elif frz:
		mod = Color(0.92, 0.95, 1.0, 0.45 if kind == "ford" else 1.0)
	elif kind == "ford":
		mod = Color(0.9, 0.98, 1.0, 0.9)     # just under the water
	draw_set_transform(c.pos, resid, Vector2.ONE)
	_sprite(self, key, Vector2.ZERO, mod, s)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if shut and kind == "stones":   # white water over the drowned stones
		draw_set_transform(c.pos, nrm.angle(), Vector2.ONE)
		var n: int = maxi(3, int(hw * 2.0 / 26.0) + 1)
		for i in n:
			var sx: float = lerpf(-hw + 6.0, hw - 6.0, float(i) / float(n - 1))
			draw_arc(Vector2(sx, 6.0 if i % 2 == 0 else -6.0), 14.0, 0, TAU, 12, Color(0.9, 0.88, 0.8, 0.7), 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	return true

func _water_col(code: int, lvl: int, frz: bool, inner: bool) -> Color:
	if frz:
		return Color(0.82, 0.9, 0.94) if inner else Color(0.72, 0.82, 0.88)
	if lvl >= 2:
		return Color(0.44, 0.43, 0.34) if inner else Color(0.36, 0.37, 0.3)
	if code == BROOK:
		return Color(0.38, 0.6, 0.72) if inner else Color(0.26, 0.49, 0.64)
	if lvl == 1:
		return Color(0.3, 0.44, 0.55) if inner else Color(0.22, 0.36, 0.5)
	return Color(0.25, 0.5, 0.7) if inner else Color(0.17, 0.38, 0.58)

func _draw_shallows(s: Dictionary, lvl: int, frz: bool, rng: RandomNumberGenerator) -> void:
	if frz:
		return
	var t: Vector2 = s.tan
	var nrm := Vector2(-t.y, t.x)
	var hw: float = s.hw
	rng.seed = hash(str(s.name))
	for i in 22:
		var q: Vector2 = (s.pos as Vector2) + t * rng.randf_range(-float(s.r) * 0.8, float(s.r) * 0.8) + nrm * rng.randf_range(-hw * 0.85, hw * 0.85)
		if lvl == 0:
			_sprite(self, "wrock_%d" % (i % 5), q, Color.WHITE, rng.randf_range(0.35, 0.75))
		elif i % 3 == 0:
			draw_arc(q, rng.randf_range(5, 9), 0, PI, 6, Color(0.85, 0.82, 0.72, 0.6), 1.5)

func _draw_crossing(c: Dictionary, lvl: int, frz: bool) -> void:
	var t: Vector2 = c.tan
	var nrm := Vector2(-t.y, t.x)
	var hw: float = c.hw
	var half: float = c.half
	var span := hw + 34.0
	var shut: bool = not is_open(c, lvl)
	if _draw_crossing_art(c, shut, frz):
		return
	draw_set_transform(c.pos, nrm.angle(), Vector2.ONE)   # local x = across the creek, y = along it
	if str(c.kind) == "dam":   # code fallback for the beaver dam (baked: dam_<m|b>_<heading>)
		draw_rect(Rect2(-span, -half * 0.6, span * 2.0, half * 1.2), Color(0.3, 0.22, 0.13))
		var dr := RandomNumberGenerator.new()
		dr.seed = 77
		for i in 26:
			var a := Vector2(dr.randf_range(-span, span), dr.randf_range(-half * 0.6, half * 0.6))
			draw_line(a, a + Vector2.from_angle(dr.randf_range(-0.5, 0.5)) * dr.randf_range(12, 26), Color(0.42, 0.3, 0.17) if i % 2 else Color(0.22, 0.15, 0.08), 3.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	match str(c.kind):
		"bridge":
			draw_rect(Rect2(-span, -half + 4, span * 2.0, half * 2.0 - 8), Color(0.5, 0.36, 0.2))
			var x := -span
			while x < span:
				draw_line(Vector2(x, -half + 5), Vector2(x, half - 5), Color(0.36, 0.25, 0.13), 1.5)
				x += 9.0
			for y in [-half + 4, half - 4]:
				draw_line(Vector2(-span, y), Vector2(span, y), Color(0.27, 0.18, 0.09), 4.0)
				for px in [-span, -hw, hw, span]:
					draw_rect(Rect2(px - 4, y - 4, 8, 8), Color(0.24, 0.16, 0.08))
		"log":
			draw_rect(Rect2(-span, -12, span * 2.0, 24), Color(0.42, 0.3, 0.17))
			for y in [-6.0, 0.0, 6.0]:
				draw_line(Vector2(-span + 6, y), Vector2(span - 6, y + 1.0), Color(0.3, 0.2, 0.1), 1.5)
			for e in [-span, span]:
				draw_circle(Vector2(e, 0), 12.0, Color(0.62, 0.47, 0.28))
				draw_arc(Vector2(e, 0), 7.0, 0, TAU, 12, Color(0.45, 0.32, 0.18), 1.5)
			for mx in [-span * 0.5, span * 0.2, span * 0.6]:
				draw_circle(Vector2(mx, -8), 5.0, Color(0.3, 0.48, 0.2))
		"stones":
			var n: int = maxi(3, int(hw * 2.0 / 26.0) + 1)
			for i in n:
				var sx: float = lerpf(-hw + 6.0, hw - 6.0, float(i) / float(n - 1))
				var sy: float = 6.0 if i % 2 == 0 else -6.0
				if shut:
					draw_circle(Vector2(sx, sy), 11.0, Color(0.3, 0.3, 0.27))
					draw_arc(Vector2(sx, sy), 14.0, 0, TAU, 12, Color(0.9, 0.88, 0.8, 0.7), 2.0)
				else:
					draw_circle(Vector2(sx + 2, sy + 3), 13.0, Color(0.24, 0.24, 0.22))
					draw_circle(Vector2(sx, sy), 13.0, Color(0.55, 0.53, 0.48))
					draw_circle(Vector2(sx - 4, sy - 4), 4.5, Color(0.66, 0.64, 0.6))
		"ford":
			if not frz:
				draw_rect(Rect2(-hw - 4, -half, hw * 2.0 + 8, half * 2.0), Color(0.56, 0.5, 0.36, 0.25 if shut else 0.55))
				for y in [-14.0, 14.0]:
					draw_line(Vector2(-span, y), Vector2(span, y), Color(0.3, 0.23, 0.14, 0.7), 4.0)
				if shut:
					for i in 6:
						draw_arc(Vector2(lerpf(-hw, hw, i / 5.0), (i % 3 - 1) * 20.0), 8.0, 0, PI, 6, Color(0.92, 0.9, 0.82, 0.75), 2.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
