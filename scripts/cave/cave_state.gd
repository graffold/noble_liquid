# cave_state.gd — Autoload "CaveState".
#
# Data model for the diggable 3D cave volume. Cells are generated
# deterministically from a stored seed (cell_at) rather than stored in full —
# only cells the player has changed (dug, collapsed, beamed) live in
# `_modified`. This keeps the save small no matter how much gets carved out.
#
# Coordinates are (col, row, depth) grid cells, NOT pixels.
#
# TOP-DOWN FLOORS (user 11-30): `row` is the VERTICAL axis and every row is one
# FLOOR of the cave, seen from above (col = west→east, depth = south→north).
#   row 0..1  = Upper 2, Upper 1 (small dry floors up toward the mountain top)
#   row 2     = Floor 1 / Level 1 — the cave mouth opens onto this floor
#   row 3..51 = Floors 2..50, going down
# Floors come in 5 BANDS of 10 (BANDS below). A band's look, ores, gas, cavern
# odds and what it takes to dig down INTO it are the same for every player; the
# tunnels/ore/caverns themselves come from this save's seed. Squares, not
# rectangles: cave_dig_controller.gd paints ONE floor at a time.
extends Node

signal cell_changed(col: int, row: int, depth: int)
## Any player edit to the pipe network (place / remove / swap / valve %) —
## CaveAirline listens so the yeast vents' blend follows the valves live.
## Not emitted by load_save_data().
signal pipes_changed

enum CellState { ROCK, HOLLOW, RUBBLE }

# UNDER THE REAL MAP (user 12-02): one shared grid laid under the outside map —
# a cave square is CELL_PX map pixels, col runs west→east, depth south→north
# (world_to_colz / cell_world_center). A cave square at (col, depth) sits under
# the same spot of land on EVERY floor, so shafts line up. Each floor only uses
# its own rectangle of the grid (floor_rect, FOOTPRINTS below): the top floors
# under the still's hollow, the Main Entrance Floor + Band 1 under the hill east
# of the creek, floors drifting west with depth, Band 3 ALONE under the whole
# farm (every spot the brewery can expand to), Bands 4-5 swinging north under
# the forest. Everything outside a floor's (irregular) outline is the mountain's
# solid edge (UNBREAKABLE), so every existing rule "just works" around it.
const COLS := 200
const DEPTH := 190
const CELL_PX := 40.0                 # outside-map pixels per cave square
const WORLD_X0 := -400.0              # map x of col 0's west edge
const WORLD_Y0 := 1800.0              # map y of depth 0's south edge (depth grows north)
## The cave view keeps the Main Entrance Floor's old screen spot, so scenes/
## cave.tscn's hand-placed nodes (mouth, manifold, pool, cellar) stay put:
## screen u = col - VIEW_OX, v = (DEPTH-1-depth) - VIEW_OZ.
const VIEW_OX := 91
const VIEW_OZ := 132
const UPPER_FLOORS := 2
const FLOOR_COUNT := 50                      # floors below the mountain top, Floor 1 = the entry
const ROWS := UPPER_FLOORS + FLOOR_COUNT     # 52
const ENTRY_ROW := UPPER_FLOORS              # row 2 = Floor 1
const FLOORS_PER_BAND := 10

## Bumped when the cave's shape changes — an older save gets a fresh cave
## (digging/pipes/beams reset; spring-found + cellar barrels kept).
const LAYOUT_VERSION := 3   # 3 = laid under the real map (12-02)

## Same for every player. `gate` = what it takes to dig DOWN into the band's
## first floor (checked once; after that the whole band is open).
const BANDS: Array = [
	{"name": "Limestone",         "gate": "",       "gate_text": ""},
	{"name": "Iron Seams",        "gate": "intake", "gate_text": "your intake air pipes routed to the spot you dig down from"},
	{"name": "Flooded Galleries", "gate": "pump",   "gate_text": "a Sump Pump (craft at the metal shop)"},
	{"name": "Hot Vents",         "gate": "lamps",  "gate_text": "4 Mine Lamps (craft at the metal shop)"},
	{"name": "Deep Dark",         "gate": "air",    "gate_text": "3 Air Kegs to set at the shaft"},
]
const LAMPS_FOR_HOT_VENTS := 4
const AIR_KEGS_FOR_DEEP_DARK := 3

## The Main Entrance Floor's rectangle starts here (map x 4200, y 1400 — the
## cave mouth at (4190, 725) opens on its west side); every story spot on it is
## placed relative to it (F1X/F1Z + local offset).
const F1X := 115
const F1Z := 10

# Pre-hollowed starting pocket at the west edge of Floor 1 (the literal mouth
# of the cave / where the bridge lets out). Depth band = rows on screen.
const ENTRANCE_COLS := 3
const ENTRANCE_COL_LO := F1X
const ENTRANCE_DEPTH_LO := F1Z + 14
const ENTRANCE_DEPTH_HI := F1Z + 17

## THE LIFT SHAFT (user 12-02): the OG's old mine lift in the Main Entrance
## Floor's north-west corner, at the end of his haulage way. The same (col,
## depth) is inside EVERY floor (floor_rect makes sure), so it's one shaft top
## to bottom: up to Upper Levels 1-2 (the OG's lift — broken until Theo fixes
## it, see og_lift_*), down through every band (one lift section per band you
## build, see lift_*).
const LIFT_COL := F1X + 3
const LIFT_DEPTH := F1Z + 44

## Where each floor sits under the map (map pixels: x, y = north edge, w, h).
## Rough intent from the user's GLB (user 12-02), fitted to the real maps.
## Floors inside a band slide from the band's start box to its end box and
## wander a little each; their edges are irregular (_floor_mask).
const FOOTPRINTS := {
	"upper2":    Rect2(2400, -1950, 2050, 1650),   # the still's hollow (north of the farm) → east along the hill to the OG lift
	"upper1":    Rect2(2900, -1900, 2100, 1650),   # roomy + dry: the cellar floor
	"main":      Rect2(4200, -520, 2000, 1920),    # under the hill east of the creek
	"band1_end": Rect2(3500, -1500, 2400, 2200),   # drifting west toward the farm
	"band2":     Rect2(2000, -2500, 3444, 2552),   # under the sour warehouse + malt/hop houses, north to Haze Hollow falls
	"band2_end": Rect2(1400, -1700, 3500, 2600),
	"band3":     Rect2(60, -920, 4380, 2340),      # the WHOLE farm — every spot the brewery can expand to
	"band4":     Rect2(3627, -5500, 2077, 5851),   # a long strip north under the forest, to the sandstone well
	"band4_end": Rect2(3800, -5300, 2400, 5300),
	"band5":     Rect2(4026, -3582, 3045, 3547),   # wide, north-east under the forest
	"band5_end": Rect2(4300, -4300, 3200, 4200),
}
## Where the brewery can grow (SiteGrid) — Band 3 is under all of it, always.
const FARM_AREA := Rect2(80, -900, 3980, 2300)
const FLOOR_WANDER := 0.09   # each edge of a floor slides up to this share of its size

## Map pixel → (col, depth) of the cave square under it.
static func world_to_colz(p: Vector2) -> Vector2i:
	return Vector2i(floori((p.x - WORLD_X0) / CELL_PX), floori((WORLD_Y0 - p.y) / CELL_PX))

## Map pixel at the middle of a cave square.
static func cell_world_center(col: int, depth: int) -> Vector2:
	return Vector2(WORLD_X0 + (float(col) + 0.5) * CELL_PX, WORLD_Y0 - (float(depth) + 0.5) * CELL_PX)

## Map box → the cave squares under it.
static func _cells_under(r: Rect2) -> Rect2i:
	var c0: int = floori((r.position.x - WORLD_X0) / CELL_PX)
	var c1: int = ceili((r.end.x - WORLD_X0) / CELL_PX)
	var d0: int = floori((WORLD_Y0 - r.end.y) / CELL_PX)
	var d1: int = ceili((WORLD_Y0 - r.position.y) / CELL_PX)
	return Rect2i(c0, d0, c1 - c0, d1 - d0)

static func _static_rand(a: int, b: int) -> float:
	return float(abs(hash([a, b, 4421])) % 100000) / 100000.0

## Width × depth (in squares) of a floor's rectangle.
static func floor_size(row: int) -> Vector2i:
	return floor_rect(row).size

static var _rect_cache: Dictionary = {}

## The (col, depth) rectangle a floor uses — the same for every player (the
## outline inside it comes from the save's seed).
static func floor_rect(row: int) -> Rect2i:
	if _rect_cache.has(row):
		return _rect_cache[row]
	var box: Rect2
	var band := band_of_row(row)
	if row <= 0:
		box = FOOTPRINTS["upper2"]
	elif row == 1:
		box = FOOTPRINTS["upper1"]
	elif row == ENTRY_ROW:
		box = FOOTPRINTS["main"]
	else:
		var a: Rect2
		var b: Rect2
		var t: float
		match band:
			1:
				a = FOOTPRINTS["main"]; b = FOOTPRINTS["band1_end"]
				t = float(row - ENTRY_ROW) / float(band_last_row(1) - ENTRY_ROW)
			3:
				a = FOOTPRINTS["band3"]; b = a; t = 0.0
			_:
				a = FOOTPRINTS["band%d" % band]; b = FOOTPRINTS["band%d_end" % band]
				t = float(row - band_first_row(band)) / float(maxi(1, band_last_row(band) - band_first_row(band)))
		box = Rect2(a.position.lerp(b.position, t), a.size.lerp(b.size, t))
		# each floor wanders a little — never a neat stack (user 12-02). Band 3
		# only ever grows: it has to stay under the whole farm.
		var e: Array = []
		for i in 4:
			var r: float = _static_rand(row, i)
			e.append((r - 0.5) * 2.0 * FLOOR_WANDER if band != 3 else r * FLOOR_WANDER * 0.5)
		var x0: float = box.position.x - float(e[0]) * box.size.x * (1.0 if band != 3 else 0.3)
		var x1: float = box.end.x + float(e[1]) * box.size.x * (1.0 if band != 3 else 0.3)
		var y0: float = box.position.y - float(e[2]) * box.size.y
		var y1: float = box.end.y + float(e[3]) * box.size.y
		box = Rect2(x0, y0, x1 - x0, y1 - y0)
	var cr := _cells_under(box)
	cr = cr.merge(Rect2i(LIFT_COL - 2, LIFT_DEPTH - 2, 5, 5))   # the shaft runs through every floor
	if row == ENTRY_ROW + 1:
		cr = cr.merge(Rect2i(HAULAGE_DOWN.x - 1, HAULAGE_DOWN.z - 1, 4, 3))   # the haulage way's drop lands here
	if band == 3 and row >= ENTRY_ROW + 1:
		cr = cr.merge(_cells_under(FARM_AREA))
	cr = cr.intersection(Rect2i(0, 0, COLS, DEPTH))
	_rect_cache[row] = cr
	return cr

## Inside the grid AND inside that floor's own (irregular) outline.
##
## Not symmetrical (user 11-30): each floor's rectangle is only the bounding
## box — the real edge is a rounded blob with bays, points and bites, shaped
## from this save's seed (shapes drift a little floor to floor and change more
## between bands). The story spots, the lift shaft's corridor on every floor and
## (Band 3) the whole farm are always kept inside.
func in_floor(c: Vector3i) -> bool:
	if c.y < 0 or c.y >= ROWS:
		return false
	var r := floor_rect(c.y)
	if not r.has_point(Vector2i(c.x, c.z)):
		return false
	var mask: PackedByteArray = _floor_mask(c.y)
	return mask[(c.z - r.position.y) * r.size.x + (c.x - r.position.x)] == 1

var _floor_masks: Dictionary = {}   # row -> PackedByteArray (1 = inside), built lazily from _seed

const OUTLINE_BITE := 0.36   # how far (0..1 of the half-width) the deepest bays cut in

func _floor_mask(row: int) -> PackedByteArray:
	if _floor_masks.has(row):
		return _floor_masks[row]
	var r := floor_rect(row)
	var band := band_of_row(row)
	var drift: float = float(row) * 0.22
	# a few sine waves round the edge, phases from the seed (per band) + a slow drift per floor
	var ph: Array = []
	for i in 5:
		ph.append(_rand01(band, i, 0, 300) * TAU + drift * (1.0 + 0.4 * i))
	# freq 1 makes one side bulge and the other side cave in — lopsided, never mirrored
	var amp: Array = [0.4, 0.35, 0.25, 0.14, 0.07]
	var freq: Array = [1, 2, 3, 5, 9]
	var cx: float = float(r.size.x) / 2.0
	var cz: float = float(r.size.y) / 2.0
	# Band 3 is the ONLY band under the farm (user 12-02): it always covers all
	# of it; every other floor stops at the farm's edge.
	var band3: bool = band == 3 and row > ENTRY_ROW
	var farm: Rect2i = _cells_under(FARM_AREA)
	var center := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	var mask := PackedByteArray()
	mask.resize(r.size.x * r.size.y)
	for z in r.size.y:
		for x in r.size.x:
			var nx: float = (float(x) + 0.5 - cx) / cx
			var nz: float = (float(z) + 0.5 - cz) / cz
			var d: float = pow(pow(absf(nx), 3.0) + pow(absf(nz), 3.0), 1.0 / 3.0)   # rounded square
			var ang: float = atan2(nz, nx)
			var wave := 0.0
			for i in 5:
				wave += float(amp[i]) * sin(float(freq[i]) * ang + float(ph[i]))
			var limit: float = 1.0 - OUTLINE_BITE * clampf(0.5 + 0.5 * wave, 0.0, 1.0)
			var inside: bool = d <= limit
			var p := Vector3i(r.position.x + x, row, r.position.y + z)
			var under_farm: bool = farm.has_point(Vector2i(p.x, p.z))
			if not inside and ((band3 and under_farm) or _lift_corridor(p, center)):
				inside = true
			if under_farm and not band3:
				inside = false
			if not inside and _kept_open(p):
				inside = true
			mask[z * r.size.x + x] = 1 if inside else 0
	_floor_masks[row] = mask
	return mask

## A 3-wide L of in-floor rock from the lift shaft to the floor's middle (north/
## south first, along the hill, then east/west), so the shaft never ends up cut
## off outside a floor's outline.
static func _lift_corridor(p: Vector3i, center: Vector2i) -> bool:
	if absi(p.x - LIFT_COL) <= 1 and p.z >= mini(LIFT_DEPTH, center.y) - 1 and p.z <= maxi(LIFT_DEPTH, center.y) + 1:
		return true
	return absi(p.z - center.y) <= 1 and p.x >= mini(LIFT_COL, center.x) - 1 and p.x <= maxi(LIFT_COL, center.x) + 1

## Spots the outline must never cut off: on the Main Entrance Floor the mouth,
## the haulage way, the spring + crawlway + pantry door, the intake anchor, the
## pool and cellar rooms; on the upper floors the old pipe's run to the back exit.
func _kept_open(p: Vector3i) -> bool:
	if camp_band_at(p) != 0:
		return true
	for w in FOREST_SPRINGS:
		var sc0 := cave_spring_cell(w)
		if sc0.y == p.y and absi(sc0.x - p.x) <= 2 and absi(sc0.z - p.z) <= 2:
			return true   # a forest water's underground spring
	if p.y < ENTRY_ROW:
		return spring_pipe_route().has(p) or (p.x == BACK_EXIT_CELL.x and absi(p.z - BACK_EXIT_CELL.z) <= 1) \
			or (absi(p.x - LIFT_COL) <= 1 and absi(p.z - LIFT_DEPTH) <= 1)
	if p.y == ENTRY_ROW + 1:
		return absi(p.x - HAULAGE_DOWN.x) <= 2 and absi(p.z - HAULAGE_DOWN.z) <= 1
	if p.y != ENTRY_ROW:
		return false
	var lx: int = p.x - F1X
	var lz: int = p.z - F1Z
	if lx >= 0 and lx <= 12 and lz >= 12 and lz <= 19:      # the mouth + pocket
		return true
	if lx >= 0 and lx <= 6 and lz >= 12 and lz <= 46:       # the haulage way + lift
		return true
	if lx >= 3 and lx <= 12 and lz >= 36 and lz <= 46:      # spring, crawlway, pantry door
		return true
	if lx >= 0 and lx <= 4 and lz >= 9 and lz <= 13:        # intake anchor
		return true
	if lx >= 32 and lx <= 44 and lz >= 19 and lz <= 26:     # pool room
		return true
	if lx >= 32 and lx <= 47 and lz >= 4 and lz <= 11:      # cellar room
		return true
	return false

## What's on the surface above a cave square — helps you find your way
## ("under the malt house"). Rough boxes of the outside + forest maps.
const SURFACE_LANDMARKS: Array = [
	{"name": "the brewery", "rect": Rect2(300, -800, 2000, 1200)},
	{"name": "the sour warehouse", "rect": Rect2(3050, -350, 500, 450)},
	{"name": "the malt house", "rect": Rect2(2950, 300, 420, 380)},
	{"name": "the hop house", "rect": Rect2(3380, 330, 380, 380)},
	{"name": "the creek", "rect": Rect2(4060, -900, 100, 2300)},
	{"name": "the cave hill", "rect": Rect2(4160, -900, 2100, 2300)},
	{"name": "the still's hollow", "rect": Rect2(2500, -1650, 650, 650)},
	{"name": "the farm", "rect": Rect2(80, -900, 3980, 2300)},
	{"name": "the forest", "rect": Rect2(-400, -6000, 8000, 5100)},
]

func surface_above(col: int, depth: int) -> String:
	var w := cell_world_center(col, depth)
	for lm in SURFACE_LANDMARKS:
		if (lm["rect"] as Rect2).has_point(w):
			return String(lm["name"])
	return "open ground"

## Floor number for a row: Floor 1 = ENTRY_ROW; upper floors are 0 and -1.
static func floor_of_row(row: int) -> int:
	return row - ENTRY_ROW + 1

static func row_of_floor(f: int) -> int:
	return f + ENTRY_ROW - 1

## 1..5. The upper floors count as band 1 (dry and safe).
static func band_of_row(row: int) -> int:
	var f := floor_of_row(row)
	if f <= 1:
		return 1
	return clampi((f - 1) / FLOORS_PER_BAND + 1, 1, BANDS.size())

static func band_first_row(band: int) -> int:
	return row_of_floor((band - 1) * FLOORS_PER_BAND + 1)

static func band_last_row(band: int) -> int:
	return row_of_floor(band * FLOORS_PER_BAND)

static func band_name(band: int) -> String:
	return String(BANDS[clampi(band, 1, BANDS.size()) - 1]["name"])

## Cave air temperature by floor (user 12-21): the deeper, the colder. The
## Main Entrance Floor breathes at 56°F; each floor down is 1°F colder,
## bottoming out at 33°F (Lower Level 23); the upper floors are 3°F warmer each.
## (User 12-23: "bigger level gaps" — was 0.5°F down / 2°F up, which made
## neighbouring floors feel the same over a coolship.)
const ENTRY_AIR_F := 56.0
const AIR_F_PER_FLOOR := 1.0
const UPPER_AIR_F_STEP := 3.0
const MIN_AIR_F := 33.0
static func floor_air_f(row: int) -> float:
	if row < ENTRY_ROW:
		return ENTRY_AIR_F + UPPER_AIR_F_STEP * float(ENTRY_ROW - row)
	return maxf(MIN_AIR_F, ENTRY_AIR_F - AIR_F_PER_FLOOR * float(row - ENTRY_ROW))

## The temperature of several caverns' air blowing together: each one's floor
## temperature weighted by its share of the flow (`flows` as
## piped_cavern_flows() gives them: {flow, air_f}).
static func blend_air_f(flows: Array) -> float:
	var total := 0.0
	var heat := 0.0
	for e in flows:
		total += float(e["flow"])
		heat += float(e["flow"]) * float(e["air_f"])
	return heat / total if total > 0.0 else ENTRY_AIR_F

## Names the player sees (user 11-30): Upper Level 2, Upper Level 1, the Main
## Entrance Floor, then Lower Level 1, 2, … going down.
static func floor_name(row: int) -> String:
	if row < ENTRY_ROW:
		return "Upper Level %d" % (ENTRY_ROW - row)
	if row == ENTRY_ROW:
		return "Main Entrance Floor"
	return "Lower Level %d" % (row - ENTRY_ROW)

## Which floors a band covers, in the player's names.
static func band_range_text(band: int) -> String:
	var lo := band_first_row(band) - ENTRY_ROW
	var hi := band_last_row(band) - ENTRY_ROW
	if lo <= 0:
		return "Main Entrance Floor to Lower Level %d" % hi
	return "Lower Levels %d-%d" % [lo, hi]

# Column bands re-use the same tiering as before — continuous instead of
# three discrete rooms.
const MID_TIER_DIST := 15   # squares from the lift shaft
const DEEP_TIER_DIST := 35

# Base ore chance at the surface (depth 0); rises with depth to reward
# tunneling in via Side View, capped so it never dominates.
const ORE_CHANCE_BASE := 0.3
const ORE_CHANCE_PER_DEPTH := 0.02
const ORE_CHANCE_MAX := 0.6

const ENTRANCE_ORES: Array = [
	{"var": "copper", "w": 3},
	{"var": "quartz", "w": 2},
	{"var": "slate", "w": 2},
]
const MID_ORES: Array = [
	{"var": "iron_ore", "w": 4},
	{"var": "nickel_ore", "w": 3},
	{"var": "limestone", "w": 3},
	{"var": "clay", "w": 3},
	{"var": "gravel", "w": 3},
	{"var": "large_stone", "w": 2},
	{"var": "pebbles", "w": 3},
	{"var": "slate", "w": 2},
	{"var": "marble", "w": 2},
]
const DEEP_ORES: Array = [
	{"var": "tin_ore", "w": 3},
	{"var": "zinc_ore", "w": 2},
	{"var": "cobalt_ore", "w": 1},
]
## (user 11-30) The bridge metal: ONLY in Band 3, the Flooded Galleries — the one
## way to get the steel that lets a forklift cross the bridge into the cave.
const BAND3_ORE := "manganese_ore"
const BAND3_ORE_SHARE := 0.22   # of ore squares on a Band 3 floor

## (user 12-02, researched) What each band is known for, on top of the usual
## ores — the stuff batteries, solar panels + paint pigments are made of:
##   Upper floors: dry quartz sand · Band 1 (limestone): small zinc veins (zinc +
##   lead ore really do form in limestone) + malachite · Band 2: graphite, ochre,
##   bat guano + saltpeter (caves were mined for nitre from guano earth) ·
##   Band 3: rock salt (+ manganese) · Band 4: lead, silver, azurite, zinc ·
##   Band 5: lithium (spodumene) + water-clear quartz crystal.
##   Brewing salts (user 12-23, BrewSalts): gypsum in Band 1's limestone, baking
##   soda (nahcolite) in Band 2, calcium chloride in Band 3's dried brine.
## Shares are of ORE squares on that band's floors.
const BAND_SPECIALS := {
	0: [["quartz", 0.35], ["slate", 0.12]],
	1: [["zinc_ore", 0.07], ["malachite", 0.04], ["marble", 0.10], ["gypsum", 0.08]],
	2: [["graphite", 0.07], ["ochre", 0.06], ["bat_guano", 0.06], ["saltpeter", 0.05], ["slate", 0.08], ["baking_soda", 0.06]],
	3: [["rock_salt", 0.12], ["calcium_chloride", 0.08]],
	4: [["lead_ore", 0.08], ["silver_ore", 0.04], ["azurite", 0.04], ["zinc_ore", 0.06]],
	5: [["lithium_ore", 0.07], ["quartz_crystal", 0.05]],
}

func _band_special(ov: String, col: int, row: int, depth: int) -> String:
	var key: int = 0 if row < ENTRY_ROW else band_of_row(row)
	var r := _rand01(col, row, depth, 8)
	var acc := 0.0
	for sp in BAND_SPECIALS.get(key, []):
		acc += float(sp[1])
		if r < acc:
			return String(sp[0])
	return ov

# ─── Employee automation (the Planner's CAVE day + "trades" focus) ──────────
const AUTO_MINE_DIGS_PER_DAY: int = 4
const AUTO_MINE_AMOUNT_PER_DIG: int = 2   # matches dig()'s own flat per-cell amount

# ─── Wild Yeast Caverns ────────────────────────────────────────────────────
# Discoverable pockets scattered through the volume (NOT fixed rects like
# POOL_ROOM/CELLAR_ROOM below — every seed puts them somewhere different, so
# replaying doesn't mean memorizing a map). Tier is a weighted roll that also
# biases WHERE a cavern lands: Tier 3 skews toward the far end of the DEPTH
# axis specifically, making Side View digging the real path to the best
# finds. Flavor notes live in FlavorDatabase (scripts/data/flavor_database.gd)
# so cave character harmonizes/clashes with hop & malt notes using the same
# math — these are keys into that same registry, not a parallel system.
## How many caverns this seed made (every floor has at least one).
func cavern_count() -> int:
	return _cavern_defs().size()
const CAVERN_TIER1_NOTES: Array = ["citrus", "green_apple", "yogurt", "lemon", "white_grape", "mineral"]
const CAVERN_TIER2_NOTES: Array = ["barnyard", "red_wine", "moss", "saline", "wet_hay", "wood", "leather", "spicy", "earthy"]
const CAVERN_TIER3_NOTES: Array = ["funky_peach", "chocolate", "blue_cheese", "marzipan", "mango", "smoked_clove", "vinegar"]

# Pre-hollowed natural chambers on Floor 1 — reachable by digging east through
# the mid/deep ore tiers, not randomly buried. Rect2i is (col, depth).
# cave_dig_controller.gd anchors GoldPanSpot / CellarZone at their centers.
const POOL_ROOM := Rect2i(F1X + 40, F1Z + 22, 3, 3)
const CELLAR_ROOM := Rect2i(F1X + 43, F1Z + 6, 3, 4)

const SAFE_RADIUS := 4                    # cells this close to support never decay
const INTEGRITY_DECAY_PER_TICK := 0.02
const COLLAPSE_CHANCE_PER_TICK := 0.05
const MAX_SUPPORT_PROPAGATION := 24       # bound on the beam-placement BFS

const NEIGHBOR_OFFSETS: Array = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

# ─── Bands ("levels") ────────────────────────────────────────────────────────
# level_of() = the BAND a cell's floor sits in (1..5; the upper floors count as
# band 1). Hardness odds, gas, ore and cavern quality all key off it.
func level_of(_col: int, row: int, _depth: int) -> int:
	return band_of_row(row)

## Public wrapper — same as level_of(), named for external callers that don't
## already have col/row/depth split out.
func level_of_cell(col: int, row: int, depth: int) -> int:
	return level_of(col, row, depth)

# ─── Rock hardness + tools ─────────────────────────────────────────────────
# An independent per-cell weighted roll (salt 2). Darker = harder = more hits
# AND (once hollowed) less likely to collapse. HARD rock needs an Iron Pickaxe,
# TOUGH rock (veined, mostly deep down) a Steel Pickaxe (user 11-30: "rocks
# that cannot be broken till upgraded tools"). UNBREAKABLE is only the
# mountain's edge (outside a floor's rectangle), a little natural bedrock, and
# the shells sealing each Wild Yeast Cavern except its one entrance.
# TOUGH is appended so older saved hardness values keep their meaning.
enum RockHardness { SOFT, MEDIUM, HARD, UNBREAKABLE, TOUGH }
const TOOL_FOR_HARDNESS := {
	RockHardness.HARD: {"item": "iron_pickaxe", "name": "an Iron Pickaxe"},
	RockHardness.TOUGH: {"item": "steel_pickaxe", "name": "a Steel Pickaxe"},
}
const HARDNESS_WEIGHTS: Array = [
	{"tier": RockHardness.SOFT, "w": 50},
	{"tier": RockHardness.MEDIUM, "w": 32},
	{"tier": RockHardness.HARD, "w": 13},
	{"tier": RockHardness.TOUGH, "w": 2},
	{"tier": RockHardness.UNBREAKABLE, "w": 3},
]
const HARDNESS_HITS_BONUS := {
	RockHardness.SOFT: 0, RockHardness.MEDIUM: 1, RockHardness.HARD: 2, RockHardness.UNBREAKABLE: 0,
	RockHardness.TOUGH: 3,
}
const HARDNESS_COLLAPSE_MULT := {
	RockHardness.SOFT: 1.0, RockHardness.MEDIUM: 0.6, RockHardness.HARD: 0.25, RockHardness.UNBREAKABLE: 0.0,
	RockHardness.TOUGH: 0.1,
}
## Per-band hardness odds — deeper bands lean hard + tough, so better picks
## matter more the further down you go.
const HARDNESS_WEIGHTS_BY_LEVEL := {
	1: HARDNESS_WEIGHTS,
	2: [
		{"tier": RockHardness.SOFT, "w": 38}, {"tier": RockHardness.MEDIUM, "w": 32},
		{"tier": RockHardness.HARD, "w": 20}, {"tier": RockHardness.TOUGH, "w": 5},
		{"tier": RockHardness.UNBREAKABLE, "w": 5},
	],
	3: [
		{"tier": RockHardness.SOFT, "w": 28}, {"tier": RockHardness.MEDIUM, "w": 30},
		{"tier": RockHardness.HARD, "w": 26}, {"tier": RockHardness.TOUGH, "w": 10},
		{"tier": RockHardness.UNBREAKABLE, "w": 6},
	],
	4: [
		{"tier": RockHardness.SOFT, "w": 18}, {"tier": RockHardness.MEDIUM, "w": 26},
		{"tier": RockHardness.HARD, "w": 32}, {"tier": RockHardness.TOUGH, "w": 16},
		{"tier": RockHardness.UNBREAKABLE, "w": 8},
	],
	5: [
		{"tier": RockHardness.SOFT, "w": 12}, {"tier": RockHardness.MEDIUM, "w": 22},
		{"tier": RockHardness.HARD, "w": 34}, {"tier": RockHardness.TOUGH, "w": 24},
		{"tier": RockHardness.UNBREAKABLE, "w": 8},
	],
}

## "" if the player can break rock of this hardness, else the tool they need.
func missing_tool_for(hardness: int) -> String:
	if not TOOL_FOR_HARDNESS.has(hardness):
		return ""
	var need: Dictionary = TOOL_FOR_HARDNESS[hardness]
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv and int(inv.get_count(String(need["item"]))) > 0:
		return ""
	if hardness == RockHardness.HARD:   # a steel pick breaks hard rock too
		if inv and int(inv.get_count("steel_pickaxe")) > 0:
			return ""
	return String(need["name"])

func _rock_hardness(col: int, row: int, depth: int) -> int:
	var key := Vector3i(col, row, depth)
	if not in_floor(key):
		return RockHardness.UNBREAKABLE   # the mountain's outer edge
	if key == SPRING_CELL or cave_spring_at(key) != "":
		return RockHardness.MEDIUM   # springs are always reachable — never sealed in
	_cavern_defs()   # make sure the seasonal features exist
	if _mud_seams.has(key):
		# part of a cavern's sealed rock that only softens in a wet spring
		var sea = get_node_or_null("/root/CaveSeasons")
		return RockHardness.SOFT if sea and sea.is_wet() else RockHardness.UNBREAKABLE
	if _season_sealed.has(key):
		return RockHardness.UNBREAKABLE
	if _cavern_sealed_boundary().has(key):
		return RockHardness.UNBREAKABLE
	var lvl := level_of(col, row, depth)
	var weights: Array = HARDNESS_WEIGHTS_BY_LEVEL.get(lvl, HARDNESS_WEIGHTS)
	var r := _rand01(col, row, depth, 2)
	var total := 0
	for w in weights:
		total += int(w["w"])
	var target := r * float(total)
	var acc := 0.0
	for w in weights:
		acc += float(w["w"])
		if target <= acc:
			var tier: int = int(w["tier"])
			# The starter route (Floor 1 → the guaranteed starter cavern) must
			# be diggable with the starting pick — nothing past MEDIUM.
			if _guaranteed_open.has(key) and tier in [RockHardness.HARD, RockHardness.TOUGH, RockHardness.UNBREAKABLE]:
				return RockHardness.MEDIUM
			# A cavern's ONE guaranteed entrance must never independently
			# roll UNBREAKABLE — otherwise the cavern would have no breakable
			# side at all. Falls back to HARD (needs an iron pick, not impossible).
			if tier == RockHardness.UNBREAKABLE and _cavern_entrances().has(key):
				return RockHardness.HARD
			return tier
	return RockHardness.SOFT

## Every cavern's chosen entrance cell (see _cavern_defs) — checked by
## _rock_hardness() so that one guaranteed way in never independently rolls
## UNBREAKABLE via the ordinary weighted chance.
func _cavern_entrances() -> Dictionary:
	if not _cavern_entrances_built:
		for c in _cavern_defs():
			var e: Vector3i = c["entrance"]
			if e != Vector3i(-99999, -99999, -99999):
				_cavern_entrances_cache[e] = true
		_cavern_entrances_built = true
	return _cavern_entrances_cache

var _seed: int = 0
var _modified: Dictionary = {}   # Vector3i -> cell Dictionary
var _beams: Dictionary = {}      # Vector3i -> true

# Cavern layout is regenerated deterministically from _seed and cached in
# memory only (never saved) — like ore, only what the player DISCOVERED needs
# persisting, not the layout itself.
var _cavern_cache: Array = []
var _cavern_lookup_cache: Dictionary = {}   # Vector3i -> cavern index
var _cavern_discovered: Dictionary = {}     # int cavern id -> true (SAVED, insertion order == discovery order)
var _level_unlocked: int = 1   # SAVED — deepest BAND the player has dug their way into so far
var _deepest_row: int = ENTRY_ROW   # SAVED — deepest floor actually stood on (lift destinations)
var _lifts: Dictionary = {}    # SAVED — band(int) -> true once that band's mine lift is built
var _cavern_sealed_boundary_cache: Dictionary = {}   # Vector3i -> true (forced UNBREAKABLE)
var _cavern_sealed_boundary_built: bool = false
var _cavern_entrances_cache: Dictionary = {}   # Vector3i -> true (guaranteed NEVER unbreakable)
var _cavern_entrances_built: bool = false

## What the player knows: explored squares, clues, the Echo Fork (cave_explore.gd).
var explore = preload("res://scripts/cave/cave_explore.gd").new(self)   # SAVED

func _ready() -> void:
	if _seed == 0:
		_seed = randi()
	explore.reset()

# ─── Deterministic generation ────────────────────────────────────────────────
func _is_entrance(col: int, row: int, depth: int) -> bool:
	return row == ENTRY_ROW and col >= ENTRANCE_COL_LO and col < ENTRANCE_COL_LO + ENTRANCE_COLS \
		and depth >= ENTRANCE_DEPTH_LO and depth <= ENTRANCE_DEPTH_HI

## Public wrapper for _is_entrance — the Cave Entrance Manifold's pipe network
## is always free-standing at every one of these cells (the exhaust BFS's
## unconditional origin, see is_cavern_piped), so the pipe builder UI uses
## this to mark them as the fixed starting anchor a player builds outward from.
func is_entrance_pocket(col: int, row: int, depth: int) -> bool:
	return _is_entrance(col, row, depth)

## Every cell of the entrance pocket on Floor 1 — same shape as
## piped_cells()/beamed_cells(), for the pipe builder's anchor + adjacency.
func entrance_pocket_cells() -> Array:
	var cells: Array = []
	for col in range(ENTRANCE_COL_LO, ENTRANCE_COL_LO + ENTRANCE_COLS):
		for depth in range(ENTRANCE_DEPTH_LO, ENTRANCE_DEPTH_HI + 1):
			cells.append(Vector3i(col, ENTRY_ROW, depth))
	return cells

## The lift shaft cell on a floor (the same square on every floor).
func lift_cell(row: int) -> Vector3i:
	return Vector3i(LIFT_COL, row, LIFT_DEPTH)

func _is_room(col: int, row: int, depth: int) -> bool:
	if row != ENTRY_ROW:
		return false
	var p := Vector2i(col, depth)
	return POOL_ROOM.has_point(p) or CELLAR_ROOM.has_point(p) or (col == LIFT_COL and depth == LIFT_DEPTH) \
		or (col >= FREIGHT_COL and col < FREIGHT_COL + 2 and depth >= FREIGHT_DEPTH and depth < FREIGHT_DEPTH + 2)

## The Freight Lift (Band 3 cold storage, CaveFreight): a 2×2 open bay beside
## the cave mouth. Always open on the Main Entrance Floor; Band 3 lies under it.
const FREIGHT_COL := F1X + 3
const FREIGHT_DEPTH := F1Z + 16

func freight_lift_cells() -> Array:
	var out: Array = []
	for dz in 2:
		for dx in 2:
			out.append(Vector3i(FREIGHT_COL + dx, ENTRY_ROW, FREIGHT_DEPTH + dz))
	return out

# ─── The OG's haulage way (user 12-02) ───────────────────────────────────────
# A tunnel he dug long ago from the mouth north along the west wall to his
# mine lift: open, lantern-lit, with a couple of CAVE-INS (rubble — clearing
# it costs time, not a better pick). Halfway along, a short branch east ends
# at a natural drop: the first way down to Lower Level 1.
const HAULAGE_LO := F1Z + 18        # the way runs north from the pocket…
const HAULAGE_HI := F1Z + 44        # …to the lift
const HAULAGE_CAVE_INS := [F1Z + 25, F1Z + 34]   # rubble across the way at these depths
const HAULAGE_DOWN := Vector3i(F1X + 5, ENTRY_ROW, F1Z + 30)   # the natural drop (open on Lower Level 1 too)

func is_haulage_cell(col: int, row: int, depth: int) -> bool:
	if row != ENTRY_ROW:
		return row == ENTRY_ROW + 1 and depth == HAULAGE_DOWN.z and col >= HAULAGE_DOWN.x and col <= HAULAGE_DOWN.x + 1
	if (col == F1X + 1 or col == F1X + 2) and depth >= HAULAGE_LO and depth <= HAULAGE_HI:
		return true
	if col == F1X + 3 and depth >= HAULAGE_HI - 1 and depth <= HAULAGE_HI:
		return true
	return depth == HAULAGE_DOWN.z and col >= F1X + 3 and col <= HAULAGE_DOWN.x

func is_cave_in_cell(col: int, row: int, depth: int) -> bool:
	return row == ENTRY_ROW and (col == F1X + 1 or col == F1X + 2) and depth in HAULAGE_CAVE_INS

## Lantern spots along the way (drawn by the cave view).
func haulage_lanterns() -> Array:
	var out: Array = []
	for d in range(HAULAGE_LO + 2, HAULAGE_HI, 5):
		out.append(Vector3i(F1X + 1, ENTRY_ROW, d))
	return out

# ─── The OG's mine lift (user 12-02) ─────────────────────────────────────────
# Up from the haulage way's end to Upper Level 1 + Upper Level 2 (the still's
# hollow). It's broken at first — you climb the ladder beside it on foot. On
# the first cave trip Theo gets it running (lesson brad_theo_cave → action
# "theo_fix_og_lift") and has ideas to make it carry more.
#   0 broken · 1 running (you + what you carry by hand) · 2 barrel cage
#   (barrels can go up to the upper cellars) · 3 cart deck (a loaded wheelbarrow)
var og_lift_tier: int = 0   # SAVED
const OG_LIFT_UPGRADES := {
	2: {"name": "Barrel cage", "cost": {"beam": 6, "iron_hoop": 4, "steel_sheet": 2}, "minutes": 180.0,
		"why": "A cage with hoop rails so a barrel rides upright — then barrels can go up to the top-floor cellars."},
	3: {"name": "Cart deck", "cost": {"steel_frame": 2, "iron_bar": 4, "spring": 2}, "minutes": 240.0,
		"why": "A braced steel deck + stronger springs on the brake — big enough for a loaded wheelbarrow."},
}
const OG_LIFT_TIER_TEXT := {0: "Broken — climb the ladder beside it", 1: "Running — carries you + what's in your hands",
	2: "Barrel cage — barrels ride up too", 3: "Cart deck — a loaded wheelbarrow rides too"}

func og_lift_running() -> bool:
	return og_lift_tier >= 1

func fix_og_lift() -> void:
	og_lift_tier = maxi(og_lift_tier, 1)

func og_lift_upgrade_block(tier: int) -> String:
	if not OG_LIFT_UPGRADES.has(tier):
		return "No such upgrade."
	if og_lift_tier >= tier:
		return "Already done."
	if og_lift_tier < 1:
		return "Get the lift running first."
	if og_lift_tier < tier - 1:
		return "Do the %s first." % String(OG_LIFT_UPGRADES[tier - 1]["name"])
	var inv = get_node_or_null("/root/CraftingInventory")
	var cost: Dictionary = OG_LIFT_UPGRADES[tier]["cost"]
	for item in cost:
		if inv == null or int(inv.get_count(String(item))) < int(cost[item]):
			return "Need %d %s." % [int(cost[item]), String(item).replace("_", " ")]
	return ""

func upgrade_og_lift(tier: int) -> String:
	var why := og_lift_upgrade_block(tier)
	if why != "":
		return why
	var inv = get_node_or_null("/root/CraftingInventory")
	var cost: Dictionary = OG_LIFT_UPGRADES[tier]["cost"]
	for item in cost:
		inv.remove(String(item), int(cost[item]))
	og_lift_tier = tier
	return ""

## Can barrels go up to this floor right now?
func barrels_reach_row(row: int) -> bool:
	return row >= ENTRY_ROW or og_lift_tier >= 2

## Where the cave keeps track of the player (set by the cave view each step).
var player_cell: Vector3i = Vector3i(-99999, -99999, -99999)
## Set before loading the cave from somewhere that isn't the mouth (the back
## exit lands you on Upper Level 2); the cave view reads + clears it.
var arrive_row: int = -1

func player_at_og_lift() -> bool:
	return player_cell.y == ENTRY_ROW and absi(player_cell.x - LIFT_COL) <= 2 and absi(player_cell.z - LIFT_DEPTH) <= 2

## True for the entrance pocket, the natural chambers on Floor 1, a built
## lift's landing, or a Wild Yeast Cavern — always open regardless of what
## the random rock generator would otherwise place there.
func _is_prehollowed(col: int, row: int, depth: int) -> bool:
	if _is_entrance(col, row, depth) or _is_room(col, row, depth):
		return true
	if col == LIFT_COL and depth == LIFT_DEPTH and (row < ENTRY_ROW or lift_serves_row(row)):
		return true   # the OG's shaft (always there) / a built band lift's stop
	if row < ENTRY_ROW and col == LIFT_COL - 1 and depth == LIFT_DEPTH:
		return true   # a landing to step off onto up top
	if is_landing_cell(col, row, depth) or camp_band_at(Vector3i(col, row, depth)) != 0:
		return true   # a landing chamber round the shaft / one of the OG's camps
	if is_haulage_cell(col, row, depth) and not is_cave_in_cell(col, row, depth):
		return true
	if is_channel_cell(col, row, depth) or is_waterfall_cell(col, row, depth):
		return true   # natural passages (cave seasons)
	return is_cavern_cell(col, row, depth)

func pool_room_center() -> Vector3i:
	return Vector3i(POOL_ROOM.position.x + POOL_ROOM.size.x / 2, ENTRY_ROW, POOL_ROOM.position.y + POOL_ROOM.size.y / 2)

func cellar_room_center() -> Vector3i:
	return Vector3i(CELLAR_ROOM.position.x + CELLAR_ROOM.size.x / 2, ENTRY_ROW, CELLAR_ROOM.position.y + CELLAR_ROOM.size.y / 2)

# ─── Secret limestone spring (Deepstone Dark) + the old pipe + back exit ─────
# (user 11-21) The moonshine still's water, hidden in solid rock near the OG's
# lift — the player has to FIND it by digging (or by breaking into it through a
# cavern). Once found, the old iron pipe the OG laid shows up: from the spring
# north + west to the lift shaft, up the shaft beside the lift through Upper
# Level 1, then west along Upper Level 2 to the BACK EXIT, which climbs out into
# the still's hollow (user 12-02: the still exit is on Upper Level 2). The
# pipe's run is an old crawlway — it opens up (walkable) the moment the spring
# is found; before that it's ordinary rock and the exit isn't there. The forest
# side (MoonshineState.CAVE_EXIT_POS) stays hidden until then too.
const SPRING_CELL := Vector3i(F1X + 10, ENTRY_ROW, F1Z + 38)
const PIPE_SHAFT_COL := LIFT_COL + 1
const PIPE_WEST_DEPTH := 71   # map y ≈ -1060: north of the farm's edge (y -900)
## Under MoonshineState.CAVE_EXIT_POS (forest 1780,5120): the forest map lies
## directly north of the farm (forest + (1140,-6480) = outside-map coords), so
## the exit is at map (2920,-1360) → col 83, depth 79 on Upper Level 2.
const FOREST_TO_MAP := Vector2(1140, -6480)
const BACK_EXIT_CELL := Vector3i(83, 0, 79)
const SPRING_HINT_RADIUS := 3       # dig within this many cells → "you hear dripping water"
const SPRING_WATER := "limestone"   # WaterState type: Deepstone Dark

## The OG's hidden PANTRY (user 11-26): a door off the old pipe's crawlway, one
## cell west of the pipe, opens into a brewery-style storeroom (scenes/pantry.tscn,
## PantryState). Found with the spring. Its barrel racks age in the cave cellar
## at PANTRY_RACK_CELLS (the room sits behind the door, so it shares that air).
const PANTRY_DOOR_CELL := Vector3i(F1X + 9, ENTRY_ROW, F1Z + 40)
const PANTRY_RACK_CELLS := [Vector3i(F1X + 9, ENTRY_ROW, F1Z + 40), Vector3i(F1X + 9, ENTRY_ROW, F1Z + 41), Vector3i(F1X + 9, ENTRY_ROW, F1Z + 42), Vector3i(F1X + 9, ENTRY_ROW, F1Z + 43)]

## Hollow a cell outright (story cells: the pipe crawlway, the pantry door/racks).
func force_hollow(c: Vector3i) -> void:
	if is_hollow(c.x, c.y, c.z):
		return
	var cell := get_cell(c.x, c.y, c.z)
	_modified[c] = {
		"state": CellState.HOLLOW, "ore_var": "", "hits_required": 0, "integrity": 1.0, "dist": 0,
		"hardness": int(cell.get("hardness", RockHardness.SOFT)),
	}
	cell_changed.emit(c.x, c.y, c.z)

## Saves from before the pantry: open its door once the spring's been found.
func ensure_pantry_door() -> void:
	if _spring_found:
		force_hollow(PANTRY_DOOR_CELL)

var _spring_found: bool = false     # SAVED

func spring_found() -> bool:
	return _spring_found

static var _pipe_route_cache: Array = []

## The old pipe's run, spring → back exit (in order): north to the lift's
## depth, west to the shaft beside the lift, up through Upper Level 1 to Upper
## Level 2, west under the still's hollow, then north to the exit.
static func spring_pipe_route() -> Array:
	if not _pipe_route_cache.is_empty():
		return _pipe_route_cache
	var out: Array = []
	for d in range(SPRING_CELL.z, LIFT_DEPTH + 1):
		out.append(Vector3i(SPRING_CELL.x, ENTRY_ROW, d))
	for c in range(SPRING_CELL.x - 1, PIPE_SHAFT_COL - 1, -1):
		out.append(Vector3i(c, ENTRY_ROW, LIFT_DEPTH))
	for r in range(ENTRY_ROW - 1, -1, -1):
		out.append(Vector3i(PIPE_SHAFT_COL, r, LIFT_DEPTH))
	# up top it keeps to the hill, north past the farm's edge (no floor but
	# Band 3 lies under the farm), then west to the still's hollow
	for d in range(LIFT_DEPTH + 1, PIPE_WEST_DEPTH + 1):
		out.append(Vector3i(PIPE_SHAFT_COL, 0, d))
	for c in range(PIPE_SHAFT_COL - 1, BACK_EXIT_CELL.x - 1, -1):
		out.append(Vector3i(c, 0, PIPE_WEST_DEPTH))
	for d in range(PIPE_WEST_DEPTH + 1, BACK_EXIT_CELL.z + 1):
		out.append(Vector3i(BACK_EXIT_CELL.x, 0, d))
	_pipe_route_cache = out
	return out

## Hollow the old crawlway along the pipe (stable, never caves in).
func _open_spring_route() -> void:
	for c in spring_pipe_route():
		var cell := get_cell(c.x, c.y, c.z)
		_modified[c] = {
			"state": CellState.HOLLOW, "ore_var": "", "hits_required": 0, "integrity": 1.0, "dist": 0,
			"hardness": int(cell.get("hardness", RockHardness.SOFT)),
		}
	for c in spring_pipe_route():
		cell_changed.emit(c.x, c.y, c.z)
	force_hollow(PANTRY_DOOR_CELL)

func is_spring_cell(col: int, row: int, depth: int) -> bool:
	return Vector3i(col, row, depth) == SPRING_CELL

## Only true once the spring is found — before that the pipe is buried in rock.
func is_water_pipe_cell(col: int, row: int, depth: int) -> bool:
	return _spring_found and spring_pipe_route().has(Vector3i(col, row, depth))

## The route cells next to `cell` along the old pipe (for drawing it).
func water_pipe_neighbors(cell: Vector3i) -> Array:
	var route := spring_pipe_route()
	var i := route.find(cell)
	var out: Array = []
	if i < 0:
		return out
	if i > 0:
		out.append(route[i - 1] - cell)
	if i < route.size() - 1:
		out.append(route[i + 1] - cell)
	return out

## Close enough to hear it, not found yet.
func near_spring(col: int, row: int, depth: int) -> bool:
	if _spring_found:
		return false
	var d: Vector3i = Vector3i(col, row, depth) - SPRING_CELL
	return absi(d.x) + absi(d.y) + absi(d.z) <= SPRING_HINT_RADIUS

## Found it: open the spring + the old crawlway along the pipe (stable, never
## caves in — someone shored it long ago). Returns false if it already was.
func discover_spring() -> bool:
	if _spring_found:
		return false
	_spring_found = true
	_open_spring_route()
	return true

## Standing in the spring cell (e.g. it happened to sit inside a cavern you
## walked into) also counts as finding it.
func check_spring_discovery(col: int, row: int, depth: int) -> bool:
	if _spring_found or Vector3i(col, row, depth) != SPRING_CELL:
		return false
	if not is_hollow(col, row, depth):
		return false
	return discover_spring()

# ─── Forest springs, underground (user 12-02) ────────────────────────────────
# Where the cave reaches under a forest water source, that water shows up as an
# underground spring — the same water. Haze Hollow falls is over Band 2, the
# old sandstone well over Band 4 (their footprints were stretched to reach);
# the gypsum spring is out of reach. Each sits on the FIRST floor of its band
# that reaches under it, hidden in rock: dig into it (or near it — you hear
# it). Found, you can pipe it to the brewery UP THROUGH THE CAVE instead of
# building the forest path (TrailState.lay_cave_pipe), then pump it like the
# forest spring (it's the same water + the same pump slot).
const FOREST_SPRINGS := {
	"round": {"band": 2, "forest_pos": Vector2(1060, 4200), "name": "Haze Hollow water"},
	"soft":  {"band": 4, "forest_pos": Vector2(3700, 1200), "name": "Sandstone water"},
}
var _cave_springs_found: Dictionary = {}   # SAVED — water -> true
static var _cave_spring_cells: Dictionary = {}

## The square a forest water comes up in (NO_CELL if no floor reaches under it).
static func cave_spring_cell(w: String) -> Vector3i:
	if _cave_spring_cells.has(w):
		return _cave_spring_cells[w]
	var out := Vector3i(-99999, -99999, -99999)
	if FOREST_SPRINGS.has(w):
		var sp: Dictionary = FOREST_SPRINGS[w]
		var cz: Vector2i = world_to_colz(Vector2(sp["forest_pos"]) + FOREST_TO_MAP)
		for row in range(band_first_row(int(sp["band"])), band_last_row(int(sp["band"])) + 1):
			if floor_rect(row).grow(-2).has_point(cz):
				out = Vector3i(cz.x, row, cz.y)
				break
	_cave_spring_cells[w] = out
	return out

func cave_spring_at(c: Vector3i) -> String:
	for w in FOREST_SPRINGS:
		if cave_spring_cell(w) == c:
			return w
	return ""

func cave_spring_found(w: String) -> bool:
	return _cave_springs_found.has(w)

## Close enough to hear running water, not found yet ("" if none).
func near_cave_spring(c: Vector3i) -> String:
	for w in FOREST_SPRINGS:
		var s := cave_spring_cell(w)
		if not _cave_springs_found.has(w) and s.y == c.y and absi(s.x - c.x) + absi(s.z - c.z) <= SPRING_HINT_RADIUS + 1:
			return w
	return ""

## Found it (dug into it, or stood in it). Returns the water, or "".
func check_cave_spring(c: Vector3i) -> String:
	var w := cave_spring_at(c)
	if w == "" or _cave_springs_found.has(w) or not is_hollow(c.x, c.y, c.z):
		return ""
	_cave_springs_found[w] = true
	return w

# ─── Wild Yeast Caverns ────────────────────────────────────────────────────
# Every floor has them (user 11-30: "keep finding yeast caverns in all the
# bands") — 1 on the small upper floors, more as the pyramid widens. Each is a
# 3×3 pocket on ONE floor, sealed except one entrance on that same floor.
# Deeper bands roll better tiers (CAVERN_TIER_ODDS: [t1 below, t2 below]).
const CAVERN_TIER_ODDS := {
	1: [0.70, 0.97], 2: [0.45, 0.90], 3: [0.25, 0.75], 4: [0.15, 0.60], 5: [0.10, 0.45],
}
const NO_CELL := Vector3i(-99999, -99999, -99999)

## Cells that must stay clear of caverns: Floor 1's story spots + the lift.
func _reserved(p: Vector3i) -> bool:
	for b in CAMPS:
		var cc0 := camp_center(int(b))
		if cc0.y == p.y and absi(cc0.x - p.x) <= 3 and absi(cc0.z - p.z) <= 3:
			return true
	for w in FOREST_SPRINGS:
		var sc1 := cave_spring_cell(w)
		if sc1.y == p.y and absi(sc1.x - p.x) <= 2 and absi(sc1.z - p.z) <= 2:
			return true
	if absi(p.x - LIFT_COL) <= 2 and absi(p.z - LIFT_DEPTH) <= 2:
		return true   # round the lift shaft, on every floor
	if p.y < ENTRY_ROW:
		# the old pipe's run up top (+ a margin)
		for c in spring_pipe_route():
			if c.y == p.y and absi(c.x - p.x) <= 1 and absi(c.z - p.z) <= 1:
				return true
		return false
	if p.y == ENTRY_ROW + 1:
		return absi(p.x - HAULAGE_DOWN.x) <= 2 and absi(p.z - HAULAGE_DOWN.z) <= 2
	if p.y != ENTRY_ROW:
		return false
	if _is_entrance(p.x, p.y, p.z) or _is_room(p.x, p.y, p.z):
		return true
	if p == INTAKE_ANCHOR or p == PANTRY_DOOR_CELL or p == SPRING_CELL:
		return true
	if p.x - F1X <= 6 and p.z >= HAULAGE_LO - 1 and p.z <= HAULAGE_HI + 1:
		return true   # the haulage way + its branch
	# a margin round the old pipe's crawlway
	for c in spring_pipe_route():
		if c.y == ENTRY_ROW and absi(c.x - p.x) <= 2 and absi(c.z - p.z) <= 2:
			return true
	return false

## Lazily builds + caches every cavern's tier/note/footprint from the seed.
## Cached in memory only — regenerates identically from _seed, so it's never
## saved (only which ones got DISCOVERED is persisted).
func _cavern_defs() -> Array:
	if not _cavern_cache.is_empty():
		return _cavern_cache
	var taken: Dictionary = {}
	for row in ROWS:
		var rect := floor_rect(row)
		var area_ratio: float = float(rect.size.x * rect.size.y) / float(48 * 32)
		var count: int = 1 if row < ENTRY_ROW else 1 + int(_rand01(row, 0, 0, 99) * (0.6 + area_ratio))
		for k in count:
			var cav := _make_cavern(_cavern_cache.size(), row, k, taken)
			if cav.is_empty() and k == 0:
				cav = _make_cavern(_cavern_cache.size(), row, k, taken, 120)   # every floor gets one (odd-shaped floors need more tries)
			if cav.is_empty():
				continue
			for c in cav["cells"]:
				taken[c] = true
			for b in cav["boundary"]:
				taken[b] = true
			_cavern_cache.append(cav)
	_ensure_starter_cavern()
	_build_seasonal()
	return _cavern_cache

func _make_cavern(id: int, row: int, k: int, taken: Dictionary, tries: int = 14) -> Dictionary:
	var band := band_of_row(row)
	var odds: Array = CAVERN_TIER_ODDS.get(band, CAVERN_TIER_ODDS[1])
	var r_tier := _rand01(row, k, 0, 100)
	var tier := 1
	if r_tier >= float(odds[1]):
		tier = 3
	elif r_tier >= float(odds[0]):
		tier = 2
	var pool: Array = CAVERN_TIER1_NOTES
	if tier == 3:
		pool = CAVERN_TIER3_NOTES
	elif tier == 2:
		pool = CAVERN_TIER2_NOTES
	var note: String = pool[int(_rand01(row, k, 0, 104) * float(pool.size())) % pool.size()]
	var rect := floor_rect(row)
	var size := _cavern_size(tier, row, k)
	for attempt in tries:
		var col: int = rect.position.x + 1 + int(_rand01(row, k, attempt, 101) * float(maxi(1, rect.size.x - size - 2)))
		var depth: int = rect.position.y + 1 + int(_rand01(row, k, attempt, 103) * float(maxi(1, rect.size.y - size - 2)))
		var cav := _cavern_shape(id, tier, note, Vector3i(col, row, depth), taken, k, size)
		if not cav.is_empty():
			return cav
	return {}

## Cavern size (squares across) by tier — big pockets (user 11-30: "big
## pockets that had the yeast air, surrounded by rocks the player could not
## break"). A rare tier-3 cavern is a proper hall.
const CAVERN_SIZE_BY_TIER := {1: 5, 2: 6, 3: 7}

func _cavern_size(tier: int, id: int, salt_k: int) -> int:
	return int(CAVERN_SIZE_BY_TIER.get(tier, 5)) + (1 if _rand01(id, salt_k, 0, 108) < 0.4 else 0)

## A rounded size×size cavern with its NW corner at `a`, or {} if it would
## touch the floor edge, a reserved spot or another cavern. Every shell cell
## round it is sealed UNBREAKABLE except one entrance on the same floor.
func _cavern_shape(id: int, tier: int, note: String, a: Vector3i, taken: Dictionary, salt_k: int, size: int = 5) -> Dictionary:
	var cells: Array = []
	var cell_set: Dictionary = {}
	var half: float = float(size) / 2.0
	for dc in size:
		for dd in size:
			var ex: float = (float(dc) + 0.5 - half) / half
			var ez: float = (float(dd) + 0.5 - half) / half
			if ex * ex + ez * ez > 1.2:
				continue   # round off the corners
			var p := Vector3i(a.x + dc, a.y, a.z + dd)
			if not in_floor(p) or _reserved(p) or taken.has(p):
				return {}
			cells.append(p)
			cell_set[p] = true
	var boundary: Array = []
	var bset: Dictionary = {}
	var same_floor: Array = []
	for c in cells:
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = c + off
			if cell_set.has(n) or bset.has(n) or not in_floor(n):
				continue
			if _reserved(n) or taken.has(n):
				return {}
			bset[n] = true
			boundary.append(n)
			if n.y == a.y:
				same_floor.append(n)
	if same_floor.is_empty():
		return {}
	var entrance: Vector3i = same_floor[int(_rand01(id, salt_k, 0, 105) * float(same_floor.size())) % same_floor.size()]
	return {"id": id, "tier": tier, "note_key": note, "cells": cells, "entrance": entrance,
		"boundary": boundary, "row": a.y, "lo": a, "hi": a + Vector3i(size - 1, 0, size - 1)}

# ─── Starter cavern guarantee ──────────────────────────────────────────────
# Every cave gives the player at least one Wild Yeast Cavern on Floor 1 they
# can dig to with the STARTING pick (no iron/steel pick, no gate). If no
# Floor-1 cavern has such a route, the first one is moved somewhere that does,
# as tier 1, and its route is kept from rolling anything the starting pick
# can't break.
var _guaranteed_open: Dictionary = {}   # Vector3i -> true (starting-pick diggable)
## (user 12-09) …and it's found EARLY: its way in is at most this many squares
## from the cave mouth (a few minutes' digging off the haulage way).
const STARTER_MAX_ROUTE := 14

func _ensure_starter_cavern() -> void:
	_guaranteed_open.clear()
	var first := -1
	for i in _cavern_cache.size():
		var c: Dictionary = _cavern_cache[i]
		if int(c["row"]) != ENTRY_ROW:
			continue
		if first < 0:
			first = i
		var route0: Array = _starter_route(c, true)
		if not route0.is_empty() and route0.size() <= STARTER_MAX_ROUTE:
			return
	if first < 0:
		push_warning("[CaveState] No Floor-1 cavern for seed %d" % _seed)
		return
	var moved := _relocate_to_level_one(_cavern_cache[first])
	if moved.is_empty():
		push_warning("[CaveState] Couldn't place a starter cavern for seed %d" % _seed)
		return
	_cavern_cache[first] = moved
	_cavern_lookup_cache.clear()
	_cavern_sealed_boundary_cache.clear()
	_cavern_sealed_boundary_built = false
	_cavern_entrances_cache.clear()
	_cavern_entrances_built = false
	for cell in _starter_route(moved, false):
		_guaranteed_open[cell] = true

func _in_starter_zone(p: Vector3i) -> bool:
	return p.y == ENTRY_ROW and in_floor(p)

## True for the always-open rooms (entrance pocket, pool, cellar, lift).
## Deliberately avoids is_cavern_cell() — this runs while caverns are being built.
func _is_fixed_room(p: Vector3i) -> bool:
	return _is_entrance(p.x, p.y, p.z) or _is_room(p.x, p.y, p.z)

## Would this cell roll rock the STARTING pick can't break (HARD, TOUGH or
## UNBREAKABLE)? Same roll as _rock_hardness(), without its overrides.
func _rolls_unbreakable(p: Vector3i) -> bool:
	var weights: Array = HARDNESS_WEIGHTS_BY_LEVEL.get(level_of(p.x, p.y, p.z), HARDNESS_WEIGHTS)
	var total := 0
	for w in weights:
		total += int(w["w"])
	var target := _rand01(p.x, p.y, p.z, 2) * float(total)
	var acc := 0.0
	for w in weights:
		acc += float(w["w"])
		if target <= acc:
			return int(w["tier"]) in [RockHardness.HARD, RockHardness.TOUGH, RockHardness.UNBREAKABLE]
	return false

## Route on Floor 1 (entrance pocket → `cav`'s entrance) clear of every
## cavern's cells and sealed shell. `respect_rock` also refuses cells the
## starting pick couldn't break. Empty if there's no such route.
func _starter_route(cav: Dictionary, respect_rock: bool) -> Array:
	var target: Vector3i = cav["entrance"]
	if not _in_starter_zone(target):
		return []
	var blocked: Dictionary = {}
	var entrances: Dictionary = {}
	for c in _cavern_cache:
		entrances[c["entrance"]] = true
	for c in _cavern_cache:
		if int(c["row"]) != ENTRY_ROW:
			continue
		for cell in c["cells"]:
			blocked[cell] = true
		for b in c["boundary"]:
			if not entrances.has(b):
				blocked[b] = true
	var prev: Dictionary = {}
	var queue: Array = []
	for s in entrance_pocket_cells():
		prev[s] = s
		queue.append(s)
	var qi := 0
	while qi < queue.size():
		var cur: Vector3i = queue[qi]
		qi += 1
		if cur == target:
			var path: Array = [cur]
			while prev[path[0]] != path[0]:
				path.push_front(prev[path[0]])
			return path
		for off in NEIGHBOR_OFFSETS:
			if off.y != 0:
				continue
			var n: Vector3i = cur + off
			if prev.has(n) or not _in_starter_zone(n) or blocked.has(n):
				continue
			if respect_rock and n != target and not _is_fixed_room(n) and not _guaranteed_open.has(n) and _rolls_unbreakable(n):
				continue
			prev[n] = cur
			queue.append(n)
	return []

## Rebuild `cav` as a tier-1 cavern on Floor 1 that doesn't touch the fixed
## rooms or another cavern, with a route back to the entrance. {} if nowhere fits.
func _relocate_to_level_one(cav: Dictionary) -> Dictionary:
	var taken: Dictionary = {}
	for c in _cavern_cache:
		if int(c["id"]) == int(cav["id"]):
			continue
		for cell in c["cells"]:
			taken[cell] = true
		for b in c["boundary"]:
			taken[b] = true
	var rect := floor_rect(ENTRY_ROW)
	var anchors: Array = []
	for depth in range(rect.position.y + 1, rect.end.y - 6):
		for col in range(rect.position.x + ENTRANCE_COLS + 2, rect.end.x - 6):
			anchors.append(Vector3i(col, ENTRY_ROW, depth))
	if anchors.is_empty():
		return {}
	var note: String = CAVERN_TIER1_NOTES[int(_rand01(int(cav["id"]), 0, 0, 107) * float(CAVERN_TIER1_NOTES.size())) % CAVERN_TIER1_NOTES.size()]
	# nearest the cave mouth first (a little seeded jitter so it isn't always the same spot)
	var mouth := Vector3i(ENTRANCE_COL_LO + 1, ENTRY_ROW, (ENTRANCE_DEPTH_LO + ENTRANCE_DEPTH_HI) / 2)
	var keyed: Array = []
	for a0 in anchors:
		keyed.append([float(_manhattan(a0, mouth)) + 4.0 * _rand01(a0.x, a0.y, a0.z, 109), a0])
	keyed.sort_custom(func(p, q): return float(p[0]) < float(q[0]))
	for kv in keyed:
		var a: Vector3i = kv[1]
		var moved := _cavern_shape(int(cav["id"]), 1, note, a, taken, 7, 5)
		if moved.is_empty():
			continue
		# entrance: the same-floor shell cell nearest the cave mouth
		var best: Vector3i = moved["entrance"]
		for b in moved["boundary"]:
			if b.y == ENTRY_ROW and _manhattan(b, mouth) < _manhattan(best, mouth):
				best = b
		moved["entrance"] = best
		var route: Array = _starter_route(moved, false)
		if not route.is_empty() and route.size() <= STARTER_MAX_ROUTE:
			return moved
	return {}

## Flattened cell -> cavern-index lookup, built once from _cavern_defs() so
## membership checks during digging/painting/support-ticking stay O(1)
## instead of scanning every cavern per cell.
func _cavern_lookup() -> Dictionary:
	if _cavern_lookup_cache.is_empty():
		for c in _cavern_defs():
			for cell in c["cells"]:
				_cavern_lookup_cache[cell] = int(c["id"])
	return _cavern_lookup_cache

## Every boundary cell of every cavern that ISN'T that cavern's one chosen
## entrance (see _cavern_defs) — these get forced UNBREAKABLE in
## _rock_hardness(), sealing a Wild Yeast Cavern off from every direction
## except its single deterministic entrance. Two passes: first collect
## every cavern's entrance cell, THEN mark boundary cells sealed — this
## way, if two caverns happen to sit close enough that cavern A's entrance
## is ALSO part of cavern B's boundary, it still stays breakable (an
## entrance always wins over being sealed by a neighboring cavern).
func _cavern_sealed_boundary() -> Dictionary:
	if _cavern_sealed_boundary_built:
		return _cavern_sealed_boundary_cache
	var defs: Array = _cavern_defs()
	var all_entrances: Dictionary = {}
	for c in defs:
		all_entrances[c["entrance"]] = true
	for c in defs:
		for b in (c["boundary"] as Array):
			if not all_entrances.has(b):
				_cavern_sealed_boundary_cache[b] = true
	_cavern_sealed_boundary_built = true
	return _cavern_sealed_boundary_cache

func is_cavern_cell(col: int, row: int, depth: int) -> bool:
	return _cavern_lookup().has(Vector3i(col, row, depth))

## Empty string if this cell isn't part of a cavern.
func cavern_note_at(col: int, row: int, depth: int) -> String:
	var lookup := _cavern_lookup()
	var key := Vector3i(col, row, depth)
	if not lookup.has(key):
		return ""
	var cid: int = lookup[key]
	return String(_cavern_defs()[cid]["note_key"])

## Every cavern the player has already found — {note_key, tier} per entry.
## For the sour warehouse's Air Intake Manifold, which can only pipe in a
## flavor the player has actually discovered.
func discovered_notes() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		if _cavern_discovered.has(int(c["id"])):
			out.append({ "note_key": String(c["note_key"]), "tier": int(c["tier"]) })
	return out

## One entry per DISCOVERED cavern — {note_key, tier, center} — where
## "center" is the (rounded) average of that cavern's own cells. Used by the
## pipe builder to label which cavern is which by flavor once it's actually
## been found, so a player routing pipes among several discovered caverns
## isn't left guessing which highlighted pocket is which flavor — including
## a cavern that already has a pipe run into it, which otherwise has nothing
## else visually distinguishing it from any other piped cell.
func discovered_cavern_labels() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		if not _cavern_discovered.has(int(c["id"])):
			continue
		var cells: Array = c["cells"]
		var sum := Vector3.ZERO
		for cell in cells:
			sum += Vector3(cell.x, cell.y, cell.z)
		var avg: Vector3 = sum / float(cells.size())
		var center := Vector3i(roundi(avg.x), roundi(avg.y), roundi(avg.z))
		out.append({ "note_key": String(c["note_key"]), "tier": int(c["tier"]), "center": center })
	return out

## -1 if col,row,depth doesn't belong to any cavern.
func cavern_id_at(col: int, row: int, depth: int) -> int:
	var lookup := _cavern_lookup()
	var key := Vector3i(col, row, depth)
	return int(lookup[key]) if lookup.has(key) else -1

## Shortest buildable route from the entrance pocket (the exhaust header's
## origin — always a valid pipe-network starting point) to a cavern's own
## entrance cell, so a player can see exactly which cells to dig+pipe
## through instead of guessing a route themselves. Unweighted 6-connected
## BFS over every cell that ISN'T permanently unbreakable (skips any OTHER
## cavern's sealed boundary or a naturally-rolled unbreakable cell — routing
## through those would suggest a path the player could never actually
## finish digging) — the target cavern's OWN entrance is always allowed
## through even though it's still rock, since _rock_hardness() already
## guarantees an entrance is never itself unbreakable. Returns the ordered
## cell path (pocket cell first, entrance last), or an empty array if the
## cavern id is invalid or truly unreachable (shouldn't normally happen —
## caverns only ever seal themselves in with unbreakable rock, never off
## from the rest of the map).
func shortest_pathway_to_cavern(cavern_id: int) -> Array:
	var defs := _cavern_defs()
	if cavern_id < 0 or cavern_id >= defs.size():
		return []
	var target: Vector3i = defs[cavern_id]["entrance"]
	if target.x == -99999:
		return []
	var starts: Array = entrance_pocket_cells()
	var visited: Dictionary = {}
	var prev: Dictionary = {}
	var queue: Array = []
	for s in starts:
		if not visited.has(s):
			visited[s] = true
			queue.append(s)
	var row_lo: int = mini(ENTRY_ROW, target.y)
	var row_hi: int = maxi(ENTRY_ROW, target.y)
	var found := visited.has(target)
	var qi := 0
	while qi < queue.size() and not found:
		if visited.size() > 60000:
			return []   # too far to suggest a route (deep floors are big)
		var cur: Vector3i = queue[qi]
		qi += 1
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = cur + off
			if n.y < row_lo or n.y > row_hi:
				continue
			if n.x < 0 or n.x >= COLS or n.y < 0 or n.y >= ROWS or n.z < 0 or n.z >= DEPTH:
				continue
			if visited.has(n):
				continue
			if n != target and _rock_hardness(n.x, n.y, n.z) == RockHardness.UNBREAKABLE:
				continue
			if n != target and not is_hollow(n.x, n.y, n.z) and missing_tool_for(_rock_hardness(n.x, n.y, n.z)) != "":
				continue   # only suggest rock the player's picks can break
			visited[n] = true
			prev[n] = cur
			if n == target:
				found = true
				break
			queue.append(n)
	if not found:
		return []
	var path: Array = []
	var step: Vector3i = target
	var starts_set: Dictionary = {}
	for s in starts:
		starts_set[s] = true
	while not starts_set.has(step):
		path.append(step)
		if not prev.has(step):
			return []
		step = prev[step]
	path.append(step)
	path.reverse()
	return path

## Shortest WALKABLE route between two cells, through already-dug hollow
## cells only — used for "show me the way back to the exit," a pure
## navigation aid through a maze of tunnels the player has already carved.
## Unlike shortest_pathway_to_cavern() above (which deliberately routes
## through not-yet-dug rock to suggest where to dig next), this one only
## ever walks cells the player could actually step through right now — if no
## such route exists (shouldn't normally happen; the player had to walk to
## `from` somehow) it returns an empty array rather than a route requiring
## new digging. Returns `from` first, `to` last (empty if either endpoint
## isn't itself hollow, or `to` is unreachable).
func shortest_hollow_path(from: Vector3i, to: Vector3i) -> Array:
	if not is_hollow(from.x, from.y, from.z) or not is_hollow(to.x, to.y, to.z):
		return []
	if from == to:
		return [from]
	var visited: Dictionary = {from: true}
	var prev: Dictionary = {}
	var queue: Array = [from]
	var qi := 0
	var found := false
	while qi < queue.size() and not found:
		var cur: Vector3i = queue[qi]
		qi += 1
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = cur + off
			if visited.has(n) or not is_hollow(n.x, n.y, n.z):
				continue
			visited[n] = true
			prev[n] = cur
			if n == to:
				found = true
				break
			queue.append(n)
	if not found:
		return []
	var path2: Array = [to]
	var step2: Vector3i = to
	while step2 != from:
		step2 = prev[step2]
		path2.append(step2)
	path2.reverse()
	return path2

## Call whenever the player's true cell changes. Returns {} if there's
## nothing new; otherwise {tier, note_key, cavern_id} the FIRST time this
## particular cavern is entered (permanently flips its discovered flag).
func check_discovery(col: int, row: int, depth: int) -> Dictionary:
	var lookup := _cavern_lookup()
	var key := Vector3i(col, row, depth)
	if not lookup.has(key):
		return {}
	var cid: int = lookup[key]
	if _cavern_discovered.has(cid):
		return {}
	_cavern_discovered[cid] = true
	var c: Dictionary = _cavern_defs()[cid]
	return { "tier": int(c["tier"]), "note_key": String(c["note_key"]), "cavern_id": cid }

func _rand01(col: int, row: int, depth: int, salt: int) -> float:
	var h: int = hash([_seed, col, row, depth, salt])
	return float(abs(h) % 1000000) / 1000000.0

static func _pick_weighted(pool: Array, r: float) -> String:
	var total := 0
	for p in pool:
		total += int(p["w"])
	var target := r * float(total)
	var acc := 0.0
	for p in pool:
		acc += float(p["w"])
		if target <= acc:
			return String(p["var"])
	return String(pool[pool.size() - 1]["var"])

## Ore gets a little more common the deeper the floor.
func _ore_chance(row: int) -> float:
	return minf(ORE_CHANCE_MAX, ORE_CHANCE_BASE + ORE_CHANCE_PER_DEPTH * 0.3 * float(maxi(0, floor_of_row(row))))

## The generated default for a cell that hasn't been modified by the player.
func cell_at(col: int, row: int, depth: int) -> Dictionary:
	if _is_prehollowed(col, row, depth):
		# Natural chambers (entrance / pool / cellar) are stable bedrock, not
		# player-dug tunnel — always treated as fully supported.
		return { "state": CellState.HOLLOW, "ore_var": "", "hits_required": 0, "integrity": 1.0, "dist": 0 }
	if is_cave_in_cell(col, row, depth):
		# the haulage way's old cave-ins: rubble to shovel out (time, not tools)
		return { "state": CellState.RUBBLE, "ore_var": "", "hits_required": 2, "hardness": RockHardness.SOFT }
	var hardness := _rock_hardness(col, row, depth)
	if hardness == RockHardness.UNBREAKABLE:
		# No ore roll — never accessible, so never worth placing ore here.
		return { "state": CellState.ROCK, "ore_var": "", "hits_required": -1, "hardness": hardness }
	var bonus: int = int(HARDNESS_HITS_BONUS.get(hardness, 0))
	var r0 := _rand01(col, row, depth, 0)
	if r0 > _ore_chance(row):
		return { "state": CellState.ROCK, "ore_var": "", "hits_required": 1 + bonus, "hardness": hardness }
	# Ore tier: further from the lift shaft = richer, and deeper bands lift the
	# floor of it (band 3+ never shallower than mid, band 5 always deep).
	var tier := 1
	var far: int = maxi(absi(col - LIFT_COL), absi(depth - LIFT_DEPTH))
	if far >= DEEP_TIER_DIST:
		tier = 3
	elif far >= MID_TIER_DIST:
		tier = 2
	var band := band_of_row(row)
	if band >= 5:
		tier = 3
	elif band >= 3:
		tier = maxi(tier, 2)
	var pool: Array = ENTRANCE_ORES
	if tier == 3:
		pool = DEEP_ORES
	elif tier == 2:
		pool = MID_ORES
	var ov := _pick_weighted(pool, _rand01(col, row, depth, 1))
	ov = _band_special(ov, col, row, depth)
	if band == 3 and _rand01(col, row, depth, 7) < BAND3_ORE_SHARE:
		ov = BAND3_ORE
	return { "state": CellState.ROCK, "ore_var": ov, "hits_required": 1 + tier + bonus, "hardness": hardness }

## Current contents of a cell — the player's changes if any, else the
## deterministic default.
func get_cell(col: int, row: int, depth: int) -> Dictionary:
	var key := Vector3i(col, row, depth)
	if _modified.has(key):
		return _modified[key]
	return cell_at(col, row, depth)

func is_blocked(col: int, row: int, depth: int) -> bool:
	return int(get_cell(col, row, depth).get("state", CellState.ROCK)) == CellState.RUBBLE

func is_hollow(col: int, row: int, depth: int) -> bool:
	return int(get_cell(col, row, depth).get("state", CellState.ROCK)) == CellState.HOLLOW

## True for a cell the PLAYER actually dug whose hollow neighbors ON THE SAME
## FLOOR aren't a simple straight line through it — an L-bend, T or X in their
## own tunnels (the 2D view glows these white as a navigation aid). Shafts up/
## down don't count; they get their own ladder/hole marker.
func is_corner(col: int, row: int, depth: int) -> bool:
	if not is_hollow(col, row, depth) or _is_prehollowed(col, row, depth):
		return false
	var dirs: Array = []
	for off in NEIGHBOR_OFFSETS:
		if off.y != 0:
			continue
		var n: Vector3i = Vector3i(col, row, depth) + off
		if is_hollow(n.x, n.y, n.z):
			dirs.append(off)
	if dirs.size() < 2:
		return false
	if dirs.size() == 2 and dirs[0] == -dirs[1]:
		return false   # a plain straight corridor, not a corner
	# part of an open room (a 2×2 of open squares) = not a tunnel bend — rooms and
	# cold galleries would otherwise glow wall to wall
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			if is_hollow(col + sx, row, depth) and is_hollow(col, row, depth + sz) and is_hollow(col + sx, row, depth + sz):
				return false
	return true

# ─── Gas hazard ───────────────────────────────────────────────────────────────
# By BAND: band 1 (Floor 1-10 + the upper floors) is clean air, each band
# below gets worse. Natural chambers + caverns always have clean air.
const GAS_CHANCE_MAX := 0.65
const GAS_CHANCE_BY_LEVEL := {1: 0.0, 2: 0.15, 3: 0.25, 4: 0.4, 5: 0.55}

func is_gassy(col: int, row: int, depth: int) -> bool:
	if _is_prehollowed(col, row, depth):
		return false
	if is_water_pipe_cell(col, row, depth) or is_spring_cell(col, row, depth) or (_spring_found and Vector3i(col, row, depth) in PANTRY_RACK_CELLS):
		return false   # the old crawlway draws fresh air down from the back exit
	var chance: float = minf(GAS_CHANCE_MAX, float(GAS_CHANCE_BY_LEVEL.get(level_of(col, row, depth), GAS_CHANCE_MAX)))
	return _rand01(col, row, depth, 6) < chance

# ─── Digging ──────────────────────────────────────────────────────────────────
## Apply one hit to (col,row,depth). `from` is the adjacent hollow cell the
## player dug it from (seeds distance-from-support, and tells a dig DOWN into
## a new band apart from sideways digging) — the default sentinel = unknown.
## Fails with reason "too hard" (mountain edge / cavern seal / bedrock),
## "needs_tool" (+ "tool") or "needs_band" (+ "band", "need").
func dig(col: int, row: int, depth: int, from: Vector3i = NO_CELL) -> Dictionary:
	var key := Vector3i(col, row, depth)
	var cell := get_cell(col, row, depth)
	var state: int = int(cell.get("state", CellState.ROCK))
	if state == CellState.HOLLOW:
		return { "ok": false, "reason": "already open" }
	var hardness: int = int(cell.get("hardness", RockHardness.SOFT))
	if state == CellState.ROCK and hardness == RockHardness.UNBREAKABLE:
		return { "ok": false, "reason": "too hard" }
	if state == CellState.ROCK:
		var tool := missing_tool_for(hardness)
		if tool != "":
			return { "ok": false, "reason": "needs_tool", "tool": tool }
	var new_band := 0
	if from != NO_CELL and key.y == from.y + 1 and band_of_row(key.y) > _level_unlocked:
		new_band = band_of_row(key.y)
		var why := band_gate_missing(new_band, from)
		if why != "":
			return { "ok": false, "reason": "needs_band", "band": new_band, "need": why }

	var hits: int = int(cell.get("hits_required", 1)) - 1
	if hits > 0:
		cell["hits_required"] = hits
		_modified[key] = cell
		cell_changed.emit(col, row, depth)
		return { "ok": true, "done": false }

	var ore_var := String(cell.get("ore_var", ""))
	var amount := 0
	if ore_var != "" and state == CellState.ROCK:
		amount = 2
		var inv = get_node_or_null("/root/CraftingInventory")
		if inv:
			inv.add(ore_var, amount)
		explore.note_ore(ore_var)
		_trip_loot[ore_var] = int(_trip_loot.get(ore_var, 0)) + amount
		_note_renewable(key, ore_var)

	var new_dist := 9999
	if _is_prehollowed(col, row, depth):
		new_dist = 0
	elif from != NO_CELL:
		var fcell := get_cell(from.x, from.y, from.z)
		if int(fcell.get("state", CellState.ROCK)) == CellState.HOLLOW:
			new_dist = int(fcell.get("dist", 0)) + 1

	_modified[key] = {
		"state": CellState.HOLLOW, "ore_var": "", "hits_required": 0, "integrity": 1.0, "dist": new_dist,
		"hardness": hardness,
	}
	cell_changed.emit(col, row, depth)
	var result := { "ok": true, "done": true, "ore_var": ore_var, "amount": amount }
	if new_band > _level_unlocked:
		_consume_band_gate(new_band)
		_level_unlocked = new_band
		result["level_unlocked"] = _level_unlocked
	var cave_w := check_cave_spring(key)
	if cave_w != "":
		result["cave_spring"] = cave_w
	if key == SPRING_CELL and discover_spring():
		result["spring_found"] = true
	return result

## True once the player's own intake ventilation pipe network physically
## reaches `spot` or a cell beside it — the "have you engineered out this far"
## gate for the Iron Seams, independent of the intake battery's charge.
func _door_infra_ready(spot: Vector3i) -> bool:
	if is_network_shorted():
		return false
	var reachable: Dictionary = _piped_reachable_from([INTAKE_ANCHOR])
	if reachable.has(spot):
		return true
	for off in NEIGHBOR_OFFSETS:
		if reachable.has(spot + off):
			return true
	return false

# ─── Band gates ───────────────────────────────────────────────────────────────
## "" if the player can dig down into `band` from `from`, else what's missing.
func band_gate_missing(band: int, from: Vector3i) -> String:
	if band <= 1 or band > BANDS.size():
		return ""
	var gate := String(BANDS[band - 1]["gate"])
	var inv = get_node_or_null("/root/CraftingInventory")
	var have := func(item: String, n: int) -> bool:
		return inv != null and int(inv.get_count(item)) >= n
	match gate:
		"intake":
			if not _door_infra_ready(from):
				return String(BANDS[band - 1]["gate_text"])
		"pump":
			if not have.call("sump_pump", 1):
				return String(BANDS[band - 1]["gate_text"])
		"lamps":
			if not have.call("mine_lamp", LAMPS_FOR_HOT_VENTS):
				return String(BANDS[band - 1]["gate_text"])
		"air":
			if not have.call("air_keg", AIR_KEGS_FOR_DEEP_DARK):
				return String(BANDS[band - 1]["gate_text"])
	return ""

## The gate's items get set at the shaft for good once you break through.
func _consume_band_gate(band: int) -> void:
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return
	match String(BANDS[band - 1]["gate"]):
		"pump":
			inv.remove("sump_pump", 1)
		"lamps":
			inv.remove("mine_lamp", LAMPS_FOR_HOT_VENTS)
		"air":
			inv.remove("air_keg", AIR_KEGS_FOR_DEEP_DARK)

## Deepest band dug into (1..5).
func current_unlocked_level() -> int:
	return _level_unlocked

## Level doors were replaced by band gates — kept so older callers still work.
func hinted_level_doors() -> Array:
	return []

func pending_level_doors() -> Array:
	return []

# ─── Floors reached + mine lifts ─────────────────────────────────────────────
## Call when the player stands on a floor — lifts can only take you to floors
## you've already reached on foot.
func note_floor_reached(row: int) -> void:
	if row > _deepest_row:
		_deepest_row = row

func deepest_row() -> int:
	return _deepest_row

func lift_built(band: int) -> bool:
	return _lifts.has(band)

## A built band lift stops at that band's LANDINGS you've reached (every 5th
## floor — user 12-02, the "make it to the next landing" push).
func lift_serves_row(row: int) -> bool:
	if row <= ENTRY_ROW or row > _deepest_row or not is_landing_row(row):
		return false
	return _lifts.has(band_of_row(row))

func lift_cost(band: int) -> Dictionary:
	return {"beam": 4 + 2 * band, "pipe": 3 * band, "steel_sheet": band}

## "" if this band's lift can be built now, else why not.
func lift_block_reason(band: int) -> String:
	if _lifts.has(band):
		return "Already built."
	var first := first_landing_row(band)
	if _deepest_row < first:
		return "Reach %s on foot first." % floor_name(first)
	var inv = get_node_or_null("/root/CraftingInventory")
	var cost := lift_cost(band)
	for item in cost:
		if inv == null or int(inv.get_count(String(item))) < int(cost[item]):
			return "Need %d %s." % [int(cost[item]), String(item).replace("_", " ")]
	return ""

func build_lift(band: int) -> String:
	var why := lift_block_reason(band)
	if why != "":
		return why
	var inv = get_node_or_null("/root/CraftingInventory")
	var cost := lift_cost(band)
	for item in cost:
		inv.remove(String(item), int(cost[item]))
	_lifts[band] = true
	for row in range(maxi(band_first_row(band), ENTRY_ROW + 1), band_last_row(band) + 1):
		cell_changed.emit(LIFT_COL, row, LIFT_DEPTH)
	return ""

## Rows the lift can take you to right now (Floor 1 first, then the OG's
## upper stops once it runs, then every band stop you've built + reached).
func lift_destinations() -> Array:
	var out: Array = [ENTRY_ROW]
	if og_lift_running():
		for row in range(ENTRY_ROW - 1, -1, -1):
			out.append(row)
	for row in range(ENTRY_ROW + 1, mini(_deepest_row, ROWS - 1) + 1):
		if lift_serves_row(row):
			out.append(row)
	return out

# ─── Beams / support ──────────────────────────────────────────────────────────
func place_beam(col: int, row: int, depth: int) -> bool:
	if not is_hollow(col, row, depth):
		return false
	var key := Vector3i(col, row, depth)
	_beams[key] = true
	var cell := get_cell(col, row, depth)
	cell["dist"] = 0
	cell["integrity"] = 1.0
	_modified[key] = cell
	_propagate_support(key, 0)
	cell_changed.emit(col, row, depth)
	return true

func remove_beam(col: int, row: int, depth: int) -> void:
	_beams.erase(Vector3i(col, row, depth))

func has_beam(col: int, row: int, depth: int) -> bool:
	return _beams.has(Vector3i(col, row, depth))

## Every beamed cell — for the pipe builder's legal-cell enumeration
## (CaveMapView spawns a clickable marker at every beamed-but-unpiped cell).
func beamed_cells() -> Array:
	return _beams.keys()

# ─── Pipes ─────────────────────────────────────────────────────────────────
# Small, ceiling-hung segments the player lays cell-by-cell. Real port graph
# (Pipe Builder v2): each piped cell stores exactly which of its 6-neighbor
# directions it actually has a physical connection stub facing — branching
# at a T/Cross cell only exists where a port was explicitly wired (via the
# builder's click-an-end + rotate flow, or a keyboard snapshot — see
# snapshot_adjacency_ports below), not wherever a piped neighbor happens to
# sit. VALVE is the one part type that changes traversal: a closed valve is a
# LOCAL gate blocking the flow-trace BFS from crossing that specific cell,
# splitting whichever network runs through it.
enum PipePartType { STRAIGHT, T_JUNCTION, CROSS_JUNCTION, VALVE, ELBOW }
var _pipe_cells: Dictionary = {}   # Vector3i -> {"part": PipePartType, "open": bool, "ports": Array[Vector3i]}

# ─── Pipe layers (user 12-23: "they all need to be able to share a square") ───
# A square can hold one AIR pipe (the small pipe the builder lays: the fresh-
# air Ventilation network from the intake anchor, or any other small line)
# AND one yeast VENT duct (the big galvanized duct the yeast-route planner
# lays from the cave mouth) — plus a water pipe, which is its own network.
# Every pipe function takes `layer` (default LAYER_AIR, so the builder and
# everything older work unchanged). The two layers never join each other.
const LAYER_AIR := "air"
const LAYER_VENT := "vent"
var _vent_cells: Dictionary = {}   # same entries as _pipe_cells, the yeast vent ducts

func _store(layer: String) -> Dictionary:
	return _vent_cells if layer == LAYER_VENT else _pipe_cells

## Any pipe at all in this square, either layer.
func is_piped_any(col: int, row: int, depth: int) -> bool:
	var k := Vector3i(col, row, depth)
	return _pipe_cells.has(k) or _vent_cells.has(k)

## The layers with a pipe in this square: [] / ["air"] / ["vent"] / both.
func pipe_layers_at(col: int, row: int, depth: int) -> Array:
	var k := Vector3i(col, row, depth)
	var out: Array = []
	if _vent_cells.has(k):
		out.append(LAYER_VENT)
	if _pipe_cells.has(k):
		out.append(LAYER_AIR)
	return out

# TEMPORARY — beams are not currently required to place a pipe (per user
# request). CaveState's beam/support-integrity system is untouched; this
# only skips the has_beam() gate below. Flip true to restore it.
const PIPES_REQUIRE_BEAM := false

# The cave has TWO independent header roles a pipe network can serve —
# Exhaust (cavern flavor -> Sour Warehouse, anchored at the entrance pocket,
# same as before) and Intake (fresh air -> suppresses the gas hazard along
# the network, new). A network is "shorted" (serves NEITHER role) if it's
# ever physically connected to both header anchors at once — see
# is_network_shorted() below. This is the whole reason running both jobs at
# once costs a second, separate network rather than being free on one.
# Deliberately placed OUTSIDE the entrance pocket's row band (rows
# depth band) rather than just past its edge — an anchor adjacent to
# the pocket's natural east-bound travel rows would get shorted by accident
# any time a player laid an ordinary exhaust run nearby; requiring a branch
# away from that band makes "build a second, separate network" a deliberate
# choice, not an easy-to-trip hazard.
const INTAKE_ANCHOR := Vector3i(F1X + 1, ENTRY_ROW, F1Z + 11)

## `ports` is the full, explicit set of NEIGHBOR_OFFSETS directions this
## cell physically connects toward — see port_options_for() for the valid
## shapes per part type. Never inferred from adjacency; the caller (the
## builder's rotate-then-confirm flow, or snapshot_adjacency_ports() for the
## keyboard flow) always decides this before calling.
func place_pipe_part(col: int, row: int, depth: int, part: int, ports: Array, layer: String = LAYER_AIR) -> bool:
	if not is_hollow(col, row, depth):
		return false
	if PIPES_REQUIRE_BEAM and not has_beam(col, row, depth):
		return false
	_store(layer)[Vector3i(col, row, depth)] = { "part": part, "open": true, "pct": 100, "ports": ports.duplicate(),
		"role": CavePipeRoles.ROLE_YEAST if layer == LAYER_VENT else "" }
	_invalidate_pipe_reachability()
	cell_changed.emit(col, row, depth)
	pipes_changed.emit()
	return true

## Every valid full port-set for `part` given a mandatory `src` direction —
## the direction back toward whichever open end this part is being attached
## to (always occupied). Index the result by rotation_steps to cycle
## through orientations: Straight/Valve always have exactly 1 option (no
## rotation, they just continue straight through); Elbow/T-Junction have 4
## (which of the 4 perpendicular directions bends/branches); Cross-Junction
## has 2 (which of the 2 remaining perpendicular AXES is fully crossed).
func port_options_for(part: int, src: Vector3i) -> Array:
	var perp: Array = []
	for off in NEIGHBOR_OFFSETS:
		if off != src and off != -src:
			perp.append(off)
	match part:
		PipePartType.STRAIGHT, PipePartType.VALVE:
			return [[src, -src]]
		PipePartType.ELBOW:
			var options: Array = []
			for p in perp:
				options.append([src, p])
			return options
		PipePartType.T_JUNCTION:
			var options2: Array = []
			for p in perp:
				options2.append([src, -src, p])
			return options2
		PipePartType.CROSS_JUNCTION:
			var options3: Array = []
			var used: Dictionary = {}
			for p in perp:
				if used.has(p):
					continue
				used[p] = true
				used[-p] = true
				options3.append([src, -src, p, -p])
			return options3
	return []

## Which of port_options_for(part, src)'s options best matches the tunnel
## the player already dug at `cell` — since pipes can only ever go in
## already-dug cells, an Elbow/T/Cross's "natural" orientation is whichever
## option has the MOST non-`src` ports pointing at an ALREADY-HOLLOW
## neighbor, not an arbitrary first option. Lets a player just click the
## part and get the sensible bend/branch for free most of the time, while
## still being free to rotate to something else afterward. Ties (or zero
## real matches, e.g. a fresh dead-end with nothing dug any other direction
## yet) just take the first option — deliberately simple, since a genuine
## multi-way junction where several dug pathways meet has no single
## "correct" guess anyway.
## The most recently DISCOVERED Wild Yeast Cavern's id — Dictionary
## insertion order doubles as discovery order here (check_discovery() only
## ever inserts a given cavern once, the moment it's first found), so the
## LAST key is simply the newest find. -1 if nothing's been discovered yet.
func latest_discovered_cavern_id() -> int:
	var keys: Array = _cavern_discovered.keys()
	return int(keys[-1]) if not keys.is_empty() else -1

func _manhattan(a: Vector3i, b: Vector3i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y) + absi(a.z - b.z)

## A representative cell of the latest-discovered cavern, or the sentinel
## Vector3i(-99999,-99999,-99999) if nothing's discovered yet.
func _latest_cavern_target_cell() -> Vector3i:
	var cid := latest_discovered_cavern_id()
	if cid == -1:
		return Vector3i(-99999, -99999, -99999)
	for c in _cavern_defs():
		if int(c["id"]) == cid:
			var cells: Array = c["cells"]
			return cells[0] if not cells.is_empty() else Vector3i(-99999, -99999, -99999)
	return Vector3i(-99999, -99999, -99999)

## Which of port_options_for(part, src)'s options best matches the tunnel
## the player already dug at `cell` — since pipes can only ever go in
## already-dug cells, an Elbow/T/Cross's "natural" orientation is whichever
## option has the MOST non-`src` ports pointing at an ALREADY-HOLLOW
## neighbor, not an arbitrary first option. When there's no real dug-tunnel
## evidence either way (a fresh dead-end — every option scores the same,
## typically 0), auto-pipe work falls back to steering toward whichever
## cavern was discovered MOST RECENTLY (players are usually routing toward
## their newest find right after finding it) rather than an arbitrary
## first option. The hollow-neighbor signal always dominates when it
## actually differs between options (weighted ×100) — the cavern-direction
## bias only ever breaks a tie. Lets a player just click the part and get
## the sensible bend/branch for free most of the time, while still being
## free to rotate to something else afterward — especially where two or
## more dug pathways meet and there's no single obviously-right guess.
func best_rotation_for(part: int, src: Vector3i, cell: Vector3i) -> int:
	var options: Array = port_options_for(part, src)
	var target := _latest_cavern_target_cell()
	var has_target: bool = target != Vector3i(-99999, -99999, -99999)
	var cur_dist: int = _manhattan(cell, target) if has_target else 0
	var best_idx := 0
	var best_score := -INF
	for i in range(options.size()):
		var hollow_score := 0
		var direction_bonus := 0.0
		for off in options[i]:
			if off == src:
				continue
			var n: Vector3i = cell + off
			if is_hollow(n.x, n.y, n.z):
				hollow_score += 1
			if has_target and _manhattan(n, target) < cur_dist:
				direction_bonus += 1.0
		var score: float = float(hollow_score) * 100.0 + direction_bonus
		if score > best_score:
			best_score = score
			best_idx = i
	return best_idx

## Reproduces today's old blanket-adjacency rule as a ONE-TIME static
## snapshot — every direction where the neighbor is already piped (any part)
## or a pocket/intake-anchor cell, taken at this exact moment. Used by (a)
## the keyboard pipe-placement flow, which has no rotation step, and (b)
## legacy-save migration for pipe entries saved before explicit ports
## existed. NOT live/dynamic — a neighbor piped later won't retroactively
## wire in, matching how a keyboard-placed T/Cross may need the builder's
## click+rotate flow to deliberately wire a 3rd/4th direction.
func snapshot_adjacency_ports(cell: Vector3i) -> Array:
	var ports: Array = []
	for off in NEIGHBOR_OFFSETS:
		var n: Vector3i = cell + off
		if _pipe_cells.has(n) or is_entrance_pocket(n.x, n.y, n.z) or n == INTAKE_ANCHOR:
			ports.append(off)
	return ports

func remove_pipe_part(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> void:
	_store(layer).erase(Vector3i(col, row, depth))
	_invalidate_pipe_reachability()
	pipes_changed.emit()

func pipe_part_at(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> int:
	var key := Vector3i(col, row, depth)
	var st := _store(layer)
	if not st.has(key):
		return -1
	return int(st[key]["part"])

func is_piped(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> bool:
	return _store(layer).has(Vector3i(col, row, depth))

## A placed part's full port set — used by the builder's "edit an existing
## part" flow to pick a stable direction to re-anchor a replacement part's
## rotation around. Empty if nothing's placed there.
func ports_at(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> Array:
	var key := Vector3i(col, row, depth)
	var st := _store(layer)
	if not st.has(key):
		return []
	return (st[key]["ports"] as Array).duplicate()

## Every piped cell (any part type) of a layer — for the cave map's pathway rendering.
func piped_cells(layer: String = LAYER_AIR) -> Array:
	return _store(layer).keys()

## Optional player tag: "cip" / "transfer" / "yeast" / "airflow". Empty = auto.
func pipe_role_at(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> String:
	var key := Vector3i(col, row, depth)
	var st := _store(layer)
	if not st.has(key):
		return ""
	return String(st[key].get("role", ""))

func set_pipe_role(col: int, row: int, depth: int, role: String, layer: String = LAYER_AIR) -> bool:
	var key := Vector3i(col, row, depth)
	var st := _store(layer)
	if not st.has(key):
		return false
	st[key]["role"] = role
	cell_changed.emit(col, row, depth)
	return true

func is_intake_cell(cell: Vector3i) -> bool:
	_rebuild_pipe_reachability()
	return _intake_reachable_cache.has(cell)

func is_exhaust_cell(cell: Vector3i) -> bool:
	_rebuild_pipe_reachability()
	return _exhaust_reachable_cache.has(cell)

## Every entrance-pocket cell's open ends — each {cell, dir} pair where dir
## leads OUTSIDE the pocket. These are the manifold's permanently-available
## glowing green ends a player can always start a run from — the literal
## "the manifold counts as the end of a part."
func pocket_open_ends() -> Array:
	var ends: Array = []
	for cell in entrance_pocket_cells():
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = cell + off
			if not is_entrance_pocket(n.x, n.y, n.z):
				ends.append({"cell": cell, "dir": off})
	return ends

## The Intake anchor's own open ends — same idea as pocket_open_ends() but
## for the single INTAKE_ANCHOR cell, needed so a player can start the
## separate Ventilation network from it under the port model (previously
## any beamed cell could serve as a start; now only cells with an actual
## exposed open end can).
func intake_anchor_open_ends() -> Array:
	var ends: Array = []
	for off in NEIGHBOR_OFFSETS:
		ends.append({"cell": INTAKE_ANCHOR, "dir": off})
	return ends

## A placed part's own UNUSED port directions — only directions it actually
## has a physical stub for (its "ports"), and only where nothing real is
## connected there YET. These are its fresh open ends once attached,
## letting the builder's click flow continue outward from the just-placed
## part.
func open_ends_for(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> Array:
	var key := Vector3i(col, row, depth)
	var st := _store(layer)
	if not st.has(key):
		return []
	var ports: Array = st[key]["ports"]
	var ends: Array = []
	for off in ports:
		var n: Vector3i = key + off
		if not _ports_connect(key, n, layer):
			ends.append(off)
	return ends

## Validates a bulk straight pipe run of `n` cells extending from `source`
## along `dir` — the pipe builder's "extend N straight from this open end"
## flow (a bulk run is just N Straights in a fixed axis, nothing to rotate).
## Rejects the WHOLE span (not partially) if any cell isn't hollow or
## already carries a pipe — no silent partial placement. Pure function, no
## side effects — safe to call speculatively before spending any inventory.
## Returns {"ok": bool, "cells": Array, "reason": String}.
func validate_bulk_from_end(source: Vector3i, dir: Vector3i, n: int) -> Dictionary:
	var cells: Array = []
	var cur := source
	for i in range(n):
		cur += dir
		cells.append(cur)
	for c in cells:
		if not is_hollow(c.x, c.y, c.z):
			return { "ok": false, "cells": [], "reason": "cell %s isn't dug out" % [c] }
		if is_piped(c.x, c.y, c.z):
			return { "ok": false, "cells": [], "reason": "cell %s already has a pipe" % [c] }
	return { "ok": true, "cells": cells, "reason": "" }

## Every cell that's currently open (walkable) and safe to show on a map
## without spoiling anything not yet found — the entrance, the pool and cellar
## rooms once your lamp has touched them, plus every
## player-dug HOLLOW cell that ISN'T part of a Wild Yeast Cavern. Cavern
## cells are handled separately by discovered_cavern_cells() so an
## UNDISCOVERED cavern's location is never leaked onto the map.
func revealed_grey_cells() -> Array:
	var out: Array = entrance_pocket_cells()
	for room in [POOL_ROOM, CELLAR_ROOM]:   # natural rooms: once you've seen them
		for col in range(room.position.x, room.end.x):
			for depth in range(room.position.y, room.end.y):
				if explore.is_explored(Vector3i(col, ENTRY_ROW, depth)):
					out.append(Vector3i(col, ENTRY_ROW, depth))
	out.append(lift_cell(ENTRY_ROW))
	for row in lift_destinations():
		if row != ENTRY_ROW:
			out.append(lift_cell(row))
	for key in _modified.keys():
		var cell: Dictionary = _modified[key]
		if int(cell.get("state", CellState.ROCK)) != CellState.HOLLOW:
			continue
		if is_cavern_cell(key.x, key.y, key.z):
			continue
		out.append(key)
	return out

## Every cell belonging to an ALREADY-DISCOVERED Wild Yeast Cavern — a
## cavern's cells are all pre-hollowed together, so once any part of it has
## been found, showing the rest of that same pocket isn't a spoiler.
func discovered_cavern_cells() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		if _cavern_discovered.has(int(c["id"])):
			out.append_array(c["cells"])
	return out

## True if col,row,depth is a cell the PLAYER actually dug — hollow AND NOT
## one of the natural pre-hollowed pockets (entrance/pool/cellar/other Wild
## Yeast Caverns). Those are hollow from the moment the seed generates them,
## with no player action involved — gating the hint/entrance-spotlight
## below on plain is_hollow() would wrongly fire the instant two naturally
## pre-hollowed features simply happen to sit next to each other, before the
## player has dug anywhere near either of them.
func _is_player_dug(col: int, row: int, depth: int) -> bool:
	return is_hollow(col, row, depth) and not _is_prehollowed(col, row, depth)

## How many dig-steps out from a cavern's own footprint counts as "close
## enough to sense it's there." A player can easily route a tunnel PAST a
## cavern's boundary entirely without ever touching it (every cell there
## except the one entrance looks like ordinary rock), getting zero warning
## until it's too late to backtrack cheaply — this gives some advance
## notice instead of requiring literal contact.
const CAVERN_SENSE_RADIUS := 4

## True once the player has dug ANYWHERE within CAVERN_SENSE_RADIUS steps of
## this cavern's own footprint (its interior cells AND its sealed boundary
## shell) — a bounded multi-source BFS outward from the cavern, stopping the
## instant it finds a player-dug cell. Deliberately NOT limited to direct
## boundary contact (an earlier version only checked that): every boundary
## cell except the one deterministic entrance is forced UNBREAKABLE, so a
## player pushing a tunnel toward a cavern always ends up hitting
## unbreakable rock one cell short of the interior — checking direct contact
## only gave the hint no earlier than the exact same moment the player was
## already stuck, too late to be useful as an early warning. This radius
## check fires while they're still a few cells out, while there's still
## room to adjust course.
func _cavern_within_sense_range(c: Dictionary, dug: Array = []) -> bool:
	if dug.is_empty():
		dug = _player_dug_cells()
	# Same answer as a radius-4 flood from the cavern's footprint + shell
	# (the flood ignores rock), done as a plain distance check so ~150 caverns
	# stay cheap: within CAVERN_SENSE_RADIUS steps of the shell = +1 of a cell.
	var lo: Vector3i = c["lo"]
	var hi: Vector3i = c["hi"]
	for p in dug:
		var dx: int = maxi(0, maxi(lo.x - p.x, p.x - hi.x))
		var dy: int = maxi(0, maxi(lo.y - p.y, p.y - hi.y))
		var dz: int = maxi(0, maxi(lo.z - p.z, p.z - hi.z))
		if dx + dy + dz <= CAVERN_SENSE_RADIUS + 1:
			return true
	return false

## Every hollow cell the player dug (not a natural chamber/cavern).
func _player_dug_cells() -> Array:
	var out: Array = []
	for k in _modified.keys():
		if _is_player_dug(k.x, k.y, k.z):
			out.append(k)
	return out

## Every cell of a Wild Yeast Cavern you haven't broken into, but the Echo Fork
## has heard — the map's dim "something's here" (user 12-28: finding them takes
## clues or the fork now; digging nearby used to put them on the map for free).
func pathway_hinted_cavern_cells() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		if explore.is_echoed(int(c["id"])) and not _cavern_discovered.has(int(c["id"])):
			out.append_array(c["cells"])
	return out

## The way in to any of those once your lamp has touched it — spotlights the one
## breakable cell of its shell.
func hinted_cavern_entrances() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		if explore.is_echoed(int(c["id"])) and not _cavern_discovered.has(int(c["id"])) and explore.is_explored(c["entrance"]):
			out.append(c["entrance"])
	return out

## Open = 100%, closed = 0%. Reopening a valve that was at 0% puts it back to
## 100% (the slider remembers nothing below "closed").
func set_valve_open(col: int, row: int, depth: int, open: bool, layer: String = LAYER_AIR) -> bool:
	return set_valve_percent(col, row, depth, 100 if open else 0, layer)

# ─── Percent valves (user 12-21: the yeast vents' blending valves) ─────────
# Every cave valve is a flow valve, 0–100% in VALVE_STEP steps; 0% is closed.
# "open" is kept in step (open = pct > 0) so everything that only cares about
# open/closed (reachability, the builder's art) works unchanged.
const VALVE_STEP := 5

func set_valve_percent(col: int, row: int, depth: int, pct: int, layer: String = LAYER_AIR) -> bool:
	var key := Vector3i(col, row, depth)
	var st := _store(layer)
	if not st.has(key) or int(st[key]["part"]) != PipePartType.VALVE:
		return false
	pct = clampi(int(round(float(pct) / VALVE_STEP)) * VALVE_STEP, 0, 100)
	st[key]["pct"] = pct
	st[key]["open"] = pct > 0
	_invalidate_pipe_reachability()
	cell_changed.emit(col, row, depth)
	pipes_changed.emit()
	return true

## 0–100. Non-valve cells (and empty cells) always pass 100%.
func valve_percent(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> int:
	var key := Vector3i(col, row, depth)
	var st := _store(layer)
	if not st.has(key) or int(st[key]["part"]) != PipePartType.VALVE:
		return 100
	var e: Dictionary = st[key]
	return int(e.get("pct", 100 if bool(e.get("open", true)) else 0))

## The valves on the yeast vents' lines.
func yeast_valve_cells() -> Array:
	var out: Array = []
	for k in _vent_cells:
		if int(_vent_cells[k]["part"]) == PipePartType.VALVE:
			out.append(k)
	return out

## True when the player has yeast vent valves and every one is shut (0%), so
## no cavern air reaches the vents (user 12-23: tell them, and before they
## leave the cave).
func all_yeast_valves_shut() -> bool:
	var valves := yeast_valve_cells()
	if valves.is_empty():
		return false
	for c in valves:
		if valve_percent(c.x, c.y, c.z, LAYER_VENT) > 0:
			return false
	return true

## Non-valve piped cells never block flow; a VALVE cell blocks only while
## closed (0%).
func is_valve_open(col: int, row: int, depth: int, layer: String = LAYER_AIR) -> bool:
	return valve_percent(col, row, depth, layer) > 0

# ─── Reachability (valve-gated flood fill from a header's origin cells) ────
# Cached and invalidated on any pipe/valve change rather than recomputed from
# scratch every frame — is_intake_suppressed_at() is called once per frame
# from cave_dig_controller._update_asphyxiation().
var _reachable_cache_dirty: bool = true
var _exhaust_reachable_cache: Dictionary = {}
var _intake_reachable_cache: Dictionary = {}
var _vent_reachable_cache: Dictionary = {}   # the yeast vent ducts, from the cave mouth

func _invalidate_pipe_reachability() -> void:
	_reachable_cache_dirty = true

## Origin cells are always in the reachable set regardless of whether they're
## piped (matches how the entrance pocket already worked pre-v2) — pipes only
## extend OUTWARD from a header, not into it.
## Two cells are only connected if BOTH sides actually have a matching port
## facing each other — real port graph, not blanket adjacency. The entrance
## pocket and the Intake anchor always "count" on their own side of the
## check regardless of their own ports (they're the fixed origins every
## network grows from — the literal "the manifold counts as the end of a
## part").
func _ports_connect(a: Vector3i, b: Vector3i, layer: String = LAYER_AIR) -> bool:
	var st := _store(layer)
	var off_ab: Vector3i = b - a
	var off_ba: Vector3i = a - b
	# the vents only start at the cave mouth; the intake anchor is the air pipes'
	var anchor_a: bool = is_entrance_pocket(a.x, a.y, a.z) or (a == INTAKE_ANCHOR and layer != LAYER_VENT)
	var anchor_b: bool = is_entrance_pocket(b.x, b.y, b.z) or (b == INTAKE_ANCHOR and layer != LAYER_VENT)
	var a_ok: bool = anchor_a or (st.has(a) and off_ab in st[a]["ports"])
	var b_ok: bool = anchor_b or (st.has(b) and off_ba in st[b]["ports"])
	return a_ok and b_ok

func _piped_reachable_from(origin_cells: Array, layer: String = LAYER_AIR) -> Dictionary:
	var st := _store(layer)
	var visited: Dictionary = {}
	var queue: Array = []
	for e in origin_cells:
		if visited.has(e):
			continue
		visited[e] = true
		queue.append(e)
	var head := 0
	while head < queue.size():
		var pos: Vector3i = queue[head]
		head += 1
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = pos + off
			if visited.has(n) or not st.has(n):
				continue
			if not is_valve_open(n.x, n.y, n.z, layer):
				continue
			if not _ports_connect(pos, n, layer):
				continue
			visited[n] = true
			queue.append(n)
	return visited

func _rebuild_pipe_reachability() -> void:
	if not _reachable_cache_dirty:
		return
	var exhaust_origin: Array = entrance_pocket_cells()
	_exhaust_reachable_cache = _piped_reachable_from(exhaust_origin)
	_intake_reachable_cache = _piped_reachable_from([INTAKE_ANCHOR])
	_vent_reachable_cache = _piped_reachable_from(exhaust_origin, LAYER_VENT)
	_reachable_cache_dirty = false

## A vent duct square that's flowing back to the cave mouth.
func is_vent_flowing(cell: Vector3i) -> bool:
	_rebuild_pipe_reachability()
	return _vent_reachable_cache.has(cell) and _vent_cells.has(cell)

## True if the Exhaust and Intake networks are ever physically joined by an
## unbroken, valve-open chain — a "dead short" that serves NEITHER role. This
## is the mechanical reason a single cheap network can only do one job: to
## run both at once, the two networks must stay physically disjoint (kept
## apart by distance, rock, or a closed valve where they'd otherwise meet).
func is_network_shorted() -> bool:
	_rebuild_pipe_reachability()
	var smaller: Dictionary = _exhaust_reachable_cache
	var other: Dictionary = _intake_reachable_cache
	if _intake_reachable_cache.size() < _exhaust_reachable_cache.size():
		smaller = _intake_reachable_cache
		other = _exhaust_reachable_cache
	for k in smaller.keys():
		if other.has(k):
			return true
	return false

## Requires the anchor cell ITSELF to actually be piped (not merely that the
## coordinate exists) — otherwise every fresh cave would trivially report
## "intake live" just because the anchor's own coordinate is always seeded
## into the BFS, with no pipe ever built.
func intake_is_live() -> bool:
	if not is_piped(INTAKE_ANCHOR.x, INTAKE_ANCHOR.y, INTAKE_ANCHOR.z):
		return false
	return not is_network_shorted()

## True if fresh air is actively suppressing the gas hazard AT this cell —
## requires the Intake network to be live (unshorted, reaches this cell) AND
## CaveAirline's independent intake battery to still have charge.
func is_intake_suppressed_at(col: int, row: int, depth: int) -> bool:
	if not intake_is_live():
		return false
	var al = get_node_or_null("/root/CaveAirline")
	if al == null or al.intake_days_left() <= 0.0:
		return false
	return _intake_reachable_cache.has(Vector3i(col, row, depth))

## True if an unbroken, valve-open chain connects the entrance pocket to any
## cell of the given cavern — false if that same network is also connected to
## the Intake anchor (a shorted network serves neither role).
func is_cavern_piped(cavern_id: int) -> bool:
	var shorted := is_network_shorted()   # (an air-pipe short; the vents can't short)
	var target_cells: Dictionary = {}
	for c in _cavern_defs():
		if int(c["id"]) == cavern_id:
			for cell in c["cells"]:
				target_cells[cell] = true
			break
	if target_cells.is_empty():
		return false
	_rebuild_pipe_reachability()
	for k in target_cells.keys():
		if _vent_reachable_cache.has(k) or (not shorted and _exhaust_reachable_cache.has(k)):
			return true
	return false

## discovered_notes() filtered down to only caverns actually piped back to
## the entrance — the list both manifolds show. Finding a cavern alone
## doesn't deliver its flavor anywhere; the player has to build the line.
func piped_notes() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		var cid: int = int(c["id"])
		if _cavern_discovered.has(cid) and is_cavern_piped(cid):
			out.append({ "note_key": String(c["note_key"]), "tier": int(c["tier"]) })
	return out

## Lesson polls ("cs:…"): has any Wild Yeast Cavern been found / piped yet?
func has_discovered_cavern() -> bool:
	return not _cavern_discovered.is_empty()

func any_cavern_on_vents() -> bool:
	return not piped_cavern_flows().is_empty()

## How much of the yeast vents' line each piped cell gets, 0.0–1.0: the BEST
## path back to the entrance pocket, multiplying every valve's % along it (a
## 50% valve on the trunk halves everything behind it). Widest-path search —
## fractions only ever shrink along a path, so taking cells in best-first
## order settles each one the first time it's taken.
func _exhaust_flow_map(layer: String = LAYER_VENT) -> Dictionary:
	var st := _store(layer)
	var best: Dictionary = {}
	var frontier: Array = []   # [flow, cell]
	for e in entrance_pocket_cells():
		best[e] = 1.0
		frontier.append([1.0, e])
	var done: Dictionary = {}
	while not frontier.is_empty():
		var bi := 0
		for i in range(1, frontier.size()):
			if float(frontier[i][0]) > float(frontier[bi][0]):
				bi = i
		var item: Array = frontier[bi]
		frontier.remove_at(bi)
		var pos: Vector3i = item[1]
		if done.has(pos):
			continue
		done[pos] = true
		var f: float = float(item[0])
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = pos + off
			if done.has(n) or not st.has(n) or not _ports_connect(pos, n, layer):
				continue
			var nf: float = f * float(valve_percent(n.x, n.y, n.z, layer)) / 100.0
			if nf <= 0.0:
				continue
			if nf > float(best.get(n, 0.0)):
				best[n] = nf
				frontier.append([nf, n])
	return best

## Every discovered, piped cavern with flow > 0 on the yeast vents:
## [{cavern_id, note_key, tier, flow}] — flow 0.0–1.0 (see _exhaust_flow_map).
func piped_cavern_flows() -> Array:
	var out: Array = []
	# the vent ducts, plus any old small yeast pipe from the cave mouth (not if
	# the air pipes are shorted to the intake)
	var fm: Dictionary = _exhaust_flow_map(LAYER_VENT)
	if not is_network_shorted():
		var fa: Dictionary = _exhaust_flow_map(LAYER_AIR)
		for k in fa:
			if not is_entrance_pocket(k.x, k.y, k.z):
				fm[k] = maxf(float(fm.get(k, 0.0)), float(fa[k]))
	for c in _cavern_defs():
		var cid: int = int(c["id"])
		if not _cavern_discovered.has(cid):
			continue
		var f := 0.0
		for cell in c["cells"]:
			f = maxf(f, float(fm.get(cell, 0.0)))
		if f > 0.0:
			out.append({ "cavern_id": cid, "note_key": String(c["note_key"]), "tier": int(c["tier"]), "flow": f,
				"air_f": floor_air_f(int(c["row"])) })
	return out

## What the yeast vents blow into the Sour Warehouse right now, from the
## valves: {mix: {note_key: share (sums to 1)}, strength: 0–1 (total flow,
## capped), tier: the main note's tier, air_f: the blended air's temperature,
## each cavern's floor temperature weighted by its share of the flow}. Empty
## mix = no cavern air reaches the entrance.
func current_blend() -> Dictionary:
	var flows: Array = piped_cavern_flows()
	var total := 0.0
	var by_note: Dictionary = {}
	var tier_of: Dictionary = {}
	for e in flows:
		var k := String(e["note_key"])
		by_note[k] = float(by_note.get(k, 0.0)) + float(e["flow"])
		tier_of[k] = maxi(int(tier_of.get(k, 0)), int(e["tier"]))
		total += float(e["flow"])
	var mix: Dictionary = {}
	var top := ""
	for k in by_note.keys():
		mix[k] = float(by_note[k]) / total
		if top == "" or float(mix[k]) > float(mix[top]):
			top = k
	var air_f: float = blend_air_f(flows)
	return { "mix": mix, "strength": minf(total, 1.0), "tier": int(tier_of.get(top, 1)), "air_f": air_f }

# ─── Auto pipe layer (user 12-21, Cave_Yeast_Pipework_Design.md §2) ──────────
# Walk into a discovered Wild Yeast Cavern and the game offers to lay the OG's
# yeast-vent pipe back to the network for you. The route only ever runs
# through squares the player has ALREADY dug, turns its own corners, and ends
# one square inside the cavern. It starts from the closest point of the yeast
# network the player already has (any piped, flowing cell reachable from the
# entrance pocket, or the pocket itself) — or from an existing pipe the player
# picks, which gets swapped for a T (or a Cross) for free. Waypoints let the
# player bend the route through any cleared square. Cost is 1 pipe a square;
# fittings and the cavern's own valve are free. Short on pipe? It lays what it
# can from the network end and remembers the rest (_pending_routes) to finish
# next visit.
#
# A route entry is {cell, part, ports}. Every route ends with a VALVE (at
# 100%) on its last square, inside the cavern: each cavern's own flow valve,
# so caverns can be balanced against each other no matter where later
# branches split off.
const ROUTE_NO_CELL := Vector3i(-99999, -99999, -99999)
const ROUTE_SEARCH_LIMIT := 40000
var _pending_routes: Array = []   # [{cavern_id, attach, cells: [{cell, part, ports}]}]

## Squares the yeast network can grow FROM: the entrance pocket, plus every
## piped cell that's flowing on the exhaust (yeast) side — not valves (a branch
## off a valve would muddle what the valve controls) and not cells tagged for
## another job (CIP / transfer).
func yeast_attach_cells() -> Array:
	var out: Array = entrance_pocket_cells().duplicate()
	_rebuild_pipe_reachability()
	for c in _vent_reachable_cache.keys():
		if not _vent_cells.has(c):
			continue
		if int(_vent_cells[c]["part"]) == PipePartType.VALVE:
			continue
		out.append(c)
	return out

func is_yeast_attach_cell(cell: Vector3i) -> bool:
	return yeast_attach_cells().has(cell)

## A square a route may pass through: dug, no vent duct in it yet (an air
## pipe there is fine: they share the square), not the pocket or the intake
## anchor.
func _route_cell_ok(c: Vector3i) -> bool:
	if c == INTAKE_ANCHOR or _vent_cells.has(c) or is_entrance_pocket(c.x, c.y, c.z):
		return false
	return is_hollow(c.x, c.y, c.z)

## Public: may a walked yeast-vent trail pass through this square?
func is_route_cell_ok(c: Vector3i) -> bool:
	return _route_cell_ok(c)

## The ports a pipe square's neighbours actually join to (its own ports minus
## its open ends).
func linked_ports(cell: Vector3i, layer: String = LAYER_AIR) -> Array:
	var st := _store(layer)
	if not st.has(cell):
		return []
	var ends: Array = open_ends_for(cell.x, cell.y, cell.z, layer)
	var out: Array = []
	for off in st[cell]["ports"]:
		if not ends.has(off):
			out.append(off)
	return out

## Swapping the part on a pipe square (user 12-21, "click a pipe to change
## it"): every way `part` could sit there, keeping as many of the square's
## current links as it can. More than one answer = the player picks which
## way the new opening faces.
func swap_port_options(cell: Vector3i, part: int, layer: String = LAYER_AIR) -> Array:
	var st := _store(layer)
	if not st.has(cell):
		return []
	var linked: Array = linked_ports(cell, layer)
	var srcs: Array = linked if not linked.is_empty() else (st[cell]["ports"] as Array)
	var options: Array = []
	var seen: Dictionary = {}
	for src in srcs:
		for opt in port_options_for(part, src):
			var names: Array = []
			for o in opt:
				names.append(str(o))
			names.sort()
			var key := ",".join(names)
			if seen.has(key):
				continue
			seen[key] = true
			options.append(opt)
	var best := -1
	for opt in options:
		best = max(best, linked.filter(func(l): return opt.has(l)).size())
	return options.filter(func(opt): return linked.filter(func(l): return opt.has(l)).size() == best)

## Breadth-first through dug squares from `starts` to the first cell that
## satisfies `is_goal` (a Callable(cell) -> bool). `starts` are NOT part of
## the path they return (they're the attach point or the previous waypoint);
## `avoid` cells are off limits. Returns [start, ..., goal] or [].
func _route_bfs(starts: Array, is_goal: Callable, avoid: Dictionary) -> Array:
	var prev: Dictionary = {}
	var queue: Array = []
	for st in starts:
		if not prev.has(st):
			prev[st] = st
			queue.append(st)
	var qi := 0
	while qi < queue.size():
		if prev.size() > ROUTE_SEARCH_LIMIT:
			return []
		var cur: Vector3i = queue[qi]
		qi += 1
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = cur + off
			if prev.has(n) or avoid.has(n) or not _route_cell_ok(n):
				continue
			prev[n] = cur
			if is_goal.call(n):
				var path: Array = [n]
				var back: Vector3i = cur
				while prev[back] != back:
					path.push_front(back)
					back = prev[back]
				path.push_front(back)
				return path
			queue.append(n)
	return []

func _cavern_cell_set(cavern_id: int) -> Dictionary:
	var out: Dictionary = {}
	for c in _cavern_defs():
		if int(c["id"]) == cavern_id:
			for cell in c["cells"]:
				out[cell] = true
			break
	return out

## Plan a yeast-vent pipe from the network to `cavern_id`.
##   waypoints   — squares the route must pass through, in order.
##   branch_from — an existing pipe (or pocket cell) to start from; ROUTE_NO_CELL
##                 = the closest point of the network.
## Returns {ok, reason, cavern_id, attach, cells: [{cell, part, ports}], cost}.
## Pure: changes nothing.
func plan_yeast_route(cavern_id: int, waypoints: Array = [], branch_from: Vector3i = ROUTE_NO_CELL) -> Dictionary:
	var fail := func(why: String) -> Dictionary:
		return { "ok": false, "reason": why, "cavern_id": cavern_id, "attach": ROUTE_NO_CELL, "cells": [], "cost": 0 }
	var target: Dictionary = _cavern_cell_set(cavern_id)
	if target.is_empty():
		return fail.call("No such cavern.")
	if is_cavern_piped(cavern_id):
		return fail.call("This cavern is already on the yeast vents.")
	var attach_set: Array = yeast_attach_cells()
	var starts: Array = attach_set
	if branch_from != ROUTE_NO_CELL:
		if not attach_set.has(branch_from):
			return fail.call("You can only branch off pipe that's already carrying yeast air (not a valve).")
		starts = [branch_from]
	var stops: Array = waypoints.duplicate()
	var avoid: Dictionary = {}
	var full: Array = []   # route cells only (no attach), in order
	var attach: Vector3i = ROUTE_NO_CELL
	var from: Array = starts
	for wi in range(stops.size() + 1):
		var goal: Callable
		if wi < stops.size():
			var w: Vector3i = stops[wi]
			if not _route_cell_ok(w):
				return fail.call("The pipe can only run through cleared, empty squares.")
			goal = func(c: Vector3i) -> bool: return c == w
		else:
			goal = func(c: Vector3i) -> bool: return target.has(c)
		var seg: Array = _route_bfs(from, goal, avoid)
		if seg.is_empty():
			if wi < stops.size():
				return fail.call("The pipe can't reach that square without doubling back.")
			if not stops.is_empty():
				return fail.call("From that square the pipe can't get on to the cavern without doubling back.")
			return fail.call("No dug path reaches this cavern from your pipes yet.")
		if wi == 0:
			attach = seg[0]
		for i in range(1, seg.size()):
			full.append(seg[i])
			avoid[seg[i]] = true
		avoid[seg[0]] = true
		from = [seg[-1]]
	var cells: Array = _route_entries(attach, full, target)
	return { "ok": true, "reason": "", "cavern_id": cavern_id, "attach": attach, "cells": cells, "cost": cells.size() }

## Shape a chain of route squares (attach side first) into pipe parts: a
## straight or elbow per square, and the cavern's own valve on the first
## square inside the cavern, where the route stops.
func _route_entries(attach: Vector3i, full: Array, target: Dictionary) -> Array:
	var cells: Array = []
	for i in full.size():
		var c: Vector3i = full[i]
		var back: Vector3i = (attach if i == 0 else full[i - 1]) - c
		var is_last: bool = i == full.size() - 1 or target.has(c)
		var ports: Array = [back, -back] if is_last else [back, full[i + 1] - c]
		var part: int = PipePartType.VALVE if is_last else (PipePartType.STRAIGHT if ports[0] == -ports[1] else PipePartType.ELBOW)
		cells.append({ "cell": c, "part": part, "ports": ports })
		if is_last:
			break
	return cells

## "Walk it" (user 12-21): the player walked `trail` from inside the cavern
## (trail[0]) to a square of the yeast network (trail[-1] — a flowing yeast
## pipe or the entrance pocket). Turn that walk into a plan like
## plan_yeast_route()'s, joining the network at trail[-1] (a pipe there gets
## its T / Cross). Steps must be one square apart; doubled-back squares
## should already be trimmed by the walker.
func plan_from_walk(cavern_id: int, trail: Array) -> Dictionary:
	var fail := func(why: String) -> Dictionary:
		return { "ok": false, "reason": why, "cavern_id": cavern_id, "attach": ROUTE_NO_CELL, "cells": [], "cost": 0 }
	var target: Dictionary = _cavern_cell_set(cavern_id)
	if target.is_empty():
		return fail.call("No such cavern.")
	if is_cavern_piped(cavern_id):
		return fail.call("This cavern is already on the yeast vents.")
	if trail.size() < 2:
		return fail.call("Walk from the cavern to a yeast pipe or the cave entrance.")
	var attach: Vector3i = trail[-1]
	if not yeast_attach_cells().has(attach):
		return fail.call("End the walk on a yeast pipe (not a valve) or at the cave entrance.")
	# Walk back from the network end; stop at the first cavern square.
	var full: Array = []
	var seen: Dictionary = { attach: true }
	for i in range(trail.size() - 2, -1, -1):
		var c: Vector3i = trail[i]
		var prev: Vector3i = attach if full.is_empty() else full[-1]
		if (c - prev).length_squared() != 1:
			return fail.call("The walk skipped a square — walk it again.")
		if seen.has(c):
			return fail.call("The walk crosses itself — walk it again.")
		if not _route_cell_ok(c):
			return fail.call("The pipe can't go through an occupied square on your walk.")
		seen[c] = true
		full.append(c)
		if target.has(c):
			break
	if full.is_empty() or not target.has(full[-1]):
		return fail.call("Start the walk inside the cavern.")
	var cells: Array = _route_entries(attach, full, target)
	return { "ok": true, "reason": "", "cavern_id": cavern_id, "attach": attach, "cells": cells, "cost": cells.size() }

## Every open, empty square a yeast-vent pipe could reach from the network —
## dug by the player or open already (the OG's haulage way, caverns). These
## are the route picker's clickable squares.
func yeast_route_region(limit: int = 4000) -> Array:
	var seen: Dictionary = {}
	var queue: Array = []
	for st in yeast_attach_cells():
		seen[st] = true
		queue.append(st)
	var out: Array = []
	var qi := 0
	while qi < queue.size() and out.size() < limit:
		var cur: Vector3i = queue[qi]
		qi += 1
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = cur + off
			if seen.has(n) or not _route_cell_ok(n):
				continue
			seen[n] = true
			out.append(n)
			queue.append(n)
	return out

## True if there's more than one way to route this cavern's pipe — some
## cleared square off the shortest route that a waypoint could send it
## through. (When false, the prompt skips the route picker.)
func yeast_route_has_choices(cavern_id: int) -> bool:
	var base: Dictionary = plan_yeast_route(cavern_id)
	if not bool(base.get("ok", false)):
		return false
	var on_route: Dictionary = {}
	for e in base["cells"]:
		on_route[e["cell"]] = true
	var tried := 0
	for c in yeast_route_region():
		if tried > 400:
			break
		if on_route.has(c) or not _route_cell_ok(c):
			continue
		tried += 1
		if bool(plan_yeast_route(cavern_id, [c]).get("ok", false)):
			return true
	return false

## Lay up to `max_cells` of a planned route, from the network end. The first
## square laid also wires the attach point: a pipe there grows a port toward
## the route and becomes a T (3 ways) or a Cross (4+), free. Returns how many
## squares were laid; the caller pays for them (1 pipe each). Stops early at
## a square that's no longer a clear, empty dug square.
func lay_yeast_route(attach: Vector3i, cells: Array, max_cells: int) -> int:
	var laid := 0
	for e in cells:
		if laid >= max_cells:
			break
		var c: Vector3i = e["cell"]
		if not _route_cell_ok(c):
			break
		var ports: Array = e["ports"]
		var back: Vector3i = ports[0]
		var behind: Vector3i = c + back
		if _vent_cells.has(behind):
			_wire_branch(behind, -back)
		elif behind != attach and not is_entrance_pocket(behind.x, behind.y, behind.z):
			break   # the square behind isn't connected any more
		_vent_cells[c] = { "part": int(e["part"]), "open": true, "pct": 100, "ports": ports.duplicate(), "role": CavePipeRoles.ROLE_YEAST }
		cell_changed.emit(c.x, c.y, c.z)
		laid += 1
	if laid > 0:
		_invalidate_pipe_reachability()
		pipes_changed.emit()
	return laid

## Give an existing pipe a port toward `dir` (if it hasn't one), reshaping it
## into a T / Cross by how many ways it now runs. Free, per the design.
func _wire_branch(cell: Vector3i, dir: Vector3i) -> void:
	var e: Dictionary = _vent_cells[cell]
	var ports: Array = e["ports"]
	if dir in ports:
		return
	ports.append(dir)
	if int(e["part"]) != PipePartType.VALVE:
		e["part"] = PipePartType.T_JUNCTION if ports.size() == 3 else (PipePartType.CROSS_JUNCTION if ports.size() >= 4 else int(e["part"]))
	cell_changed.emit(cell.x, cell.y, cell.z)

## Lay a plan with up to `pipes` pipe. What's left over is remembered as a
## pending route (shown as a ghost, finished next visit). Returns
## {laid, remaining}.
func lay_or_queue_yeast_route(plan: Dictionary, pipes: int) -> Dictionary:
	var cells: Array = plan.get("cells", [])
	var attach: Vector3i = plan.get("attach", ROUTE_NO_CELL)
	var laid: int = lay_yeast_route(attach, cells, pipes)
	var rest: Array = cells.slice(laid)
	_drop_pending_for(int(plan.get("cavern_id", -1)))
	if not rest.is_empty():
		var new_attach: Vector3i = attach if laid == 0 else (cells[laid - 1]["cell"] as Vector3i)
		_pending_routes.append({ "cavern_id": int(plan.get("cavern_id", -1)), "attach": new_attach, "cells": rest })
	return { "laid": laid, "remaining": rest.size() }

func _drop_pending_for(cavern_id: int) -> void:
	for i in range(_pending_routes.size() - 1, -1, -1):
		if int(_pending_routes[i]["cavern_id"]) == cavern_id:
			_pending_routes.remove_at(i)

func pending_yeast_routes() -> Array:
	return _pending_routes

func has_pending_route(cavern_id: int) -> bool:
	for r in _pending_routes:
		if int(r["cavern_id"]) == cavern_id:
			return true
	return false

## Every ghost square still waiting for pipe (for the map to draw).
func pending_route_cells() -> Array:
	var out: Array = []
	for r in _pending_routes:
		for e in r["cells"]:
			out.append(e["cell"])
	return out

## Finish pending routes with up to `pipes` pipe (called when the player comes
## back into the cave). A route whose next square got blocked is dropped.
## Returns [{cavern_id, laid, remaining, blocked}] for each route touched.
func continue_pending_routes(pipes: int) -> Array:
	var report: Array = []
	var i := 0
	while i < _pending_routes.size():
		var r: Dictionary = _pending_routes[i]
		var cells: Array = r["cells"]
		var laid := 0
		if pipes > 0:
			laid = lay_yeast_route(r["attach"], cells, pipes)
			pipes -= laid
		var rest: Array = cells.slice(laid)
		var blocked: bool = laid < cells.size() and pipes > 0
		if laid > 0 or blocked:
			report.append({ "cavern_id": int(r["cavern_id"]), "laid": laid, "remaining": rest.size(), "blocked": blocked })
		if rest.is_empty() or blocked:
			_pending_routes.remove_at(i)
			continue
		if laid > 0:
			r["attach"] = cells[laid - 1]["cell"]
			r["cells"] = rest
		i += 1
	return report

func _pending_routes_save() -> Array:
	var out: Array = []
	for r in _pending_routes:
		var cells: Array = []
		for e in r["cells"]:
			var ports: Array = []
			for p in e["ports"]:
				ports.append([p.x, p.y, p.z])
			var c: Vector3i = e["cell"]
			cells.append({ "cell": [c.x, c.y, c.z], "part": int(e["part"]), "ports": ports })
		var a: Vector3i = r["attach"]
		out.append({ "cavern_id": int(r["cavern_id"]), "attach": [a.x, a.y, a.z], "cells": cells })
	return out

func _pending_routes_load(arr: Array) -> void:
	_pending_routes.clear()
	for r in arr:
		var cells: Array = []
		for e in (r.get("cells", []) as Array):
			var ports: Array = []
			for p in (e.get("ports", []) as Array):
				ports.append(Vector3i(int(p[0]), int(p[1]), int(p[2])))
			var cc: Array = e.get("cell", [0, 0, 0])
			cells.append({ "cell": Vector3i(int(cc[0]), int(cc[1]), int(cc[2])), "part": int(e.get("part", 0)), "ports": ports })
		var aa: Array = r.get("attach", [0, 0, 0])
		_pending_routes.append({ "cavern_id": int(r.get("cavern_id", -1)),
			"attach": Vector3i(int(aa[0]), int(aa[1]), int(aa[2])), "cells": cells })

# ─── Placed Air Kegs ──────────────────────────────────────────────────────────
# A world object (distinct from the personal instant-crack handled entirely
# in cave_dig_controller.gd) — persisted so it's still there next visit, but
# its charge only counts down while the cave scene is actually loaded and
# ticking (see cave_dig_controller._process), same reasoning as the
# personal timer/asphyxiation meter being per-session.
var _placed_kegs: Array = []   # { col, row, depth, charge_sec }

func place_air_keg(col: int, row: int, depth: int, charge_sec: float) -> void:
	_placed_kegs.append({ "col": col, "row": row, "depth": depth, "charge_sec": charge_sec })

## True if (col,row,depth) is within `radius` (Chebyshev distance) of ANY
## placed keg that still has charge.
func is_within_placed_keg_radius(col: int, row: int, depth: int, radius: int) -> bool:
	for k in _placed_kegs:
		if float(k.get("charge_sec", 0.0)) <= 0.0:
			continue
		var dx: int = absi(col - int(k.get("col", 0)))
		var dy: int = absi(row - int(k.get("row", 0)))
		var dz: int = absi(depth - int(k.get("depth", 0)))
		if maxi(dx, maxi(dy, dz)) <= radius:
			return true
	return false

## Decrement every placed keg's charge by `delta` seconds; removes fully-
## depleted ones. Call once per frame while the cave scene is loaded.
func tick_placed_kegs(delta: float) -> void:
	for i in range(_placed_kegs.size() - 1, -1, -1):
		var k: Dictionary = _placed_kegs[i]
		k["charge_sec"] = maxf(0.0, float(k.get("charge_sec", 0.0)) - delta)
		if float(k["charge_sec"]) <= 0.0:
			_placed_kegs.remove_at(i)

func placed_kegs() -> Array:
	return _placed_kegs

func _propagate_support(origin: Vector3i, origin_dist: int) -> void:
	var queue: Array = [[origin, origin_dist]]
	var head := 0
	while head < queue.size():
		var cur: Array = queue[head]
		head += 1
		var pos: Vector3i = cur[0]
		var d: int = cur[1]
		if d >= MAX_SUPPORT_PROPAGATION:
			continue
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = pos + off
			var ncell := get_cell(n.x, n.y, n.z)
			if int(ncell.get("state", CellState.ROCK)) != CellState.HOLLOW:
				continue
			var nd: int = d + 1
			var existing: int = int(ncell.get("dist", 9999))
			if nd < existing:
				ncell["dist"] = nd
				_modified[n] = ncell
				queue.append([n, nd])

## Batch integrity tick — pass the small set of hollow cells worth checking
## right now (e.g. near the player, in true 3D space so tunnels stay "alive"
## even while the player is looking at the other view). Returns the Vector3i
## cells that collapsed to RUBBLE this tick, so the controller can re-render
## just those.
func tick_support(cells_to_check: Array) -> Array:
	var collapsed: Array = []
	for key in cells_to_check:
		var col: int = key.x
		var row: int = key.y
		var depth: int = key.z
		var cell := get_cell(col, row, depth)
		if int(cell.get("state", CellState.ROCK)) != CellState.HOLLOW:
			continue
		var dist: int = int(cell.get("dist", 0))
		if dist <= SAFE_RADIUS:
			continue
		# Harder ORIGINAL rock (before it was dug out) decays slower and is
		# less likely to actually collapse once integrity bottoms out —
		# carried forward from cell_at()/dig() into this now-hollow cell's
		# own "hardness" field. Legacy saves predating this feature simply
		# lack the key, defaulting to SOFT (today's unchanged behavior).
		var hardness: int = int(cell.get("hardness", RockHardness.SOFT))
		var mult: float = float(HARDNESS_COLLAPSE_MULT.get(hardness, 1.0))
		var integrity: float = float(cell.get("integrity", 1.0))
		integrity -= INTEGRITY_DECAY_PER_TICK * mult * float(dist - SAFE_RADIUS)
		if integrity <= 0.0:
			if randf() < COLLAPSE_CHANCE_PER_TICK * mult:
				_modified[key] = { "state": CellState.RUBBLE, "ore_var": "", "hits_required": 2 }
				collapsed.append(key)
				cell_changed.emit(col, row, depth)
				continue
			integrity = 0.0
		cell["integrity"] = integrity
		_modified[key] = cell
	return collapsed

# ─── Employee automation (the Planner's CAVE day + "trades" focus) ──────────
## Driven by end_day_hud.gd's sleep path (CaveState has no scene-loaded day
## roll of its own — see forest_state.gd's identical setup) — same "planned,
## not enforced" philosophy as auto-brew/auto-forest.
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_try_auto_mine()
	_renew_day()


## If today's WeeklyPlan focus is CAVE and someone's weekly focus is
## "trades", that employee spends the day mining off-screen — a "black box"
## day like auto-brew's/auto-forest's: it skips the real dig/cell/hardness
## simulation entirely (no specific cell is ever hollowed out) and just banks
## ore, the way a real digging day would.
func _try_auto_mine() -> void:
	var wp = get_node_or_null("/root/WeeklyPlan")
	var tm = get_node_or_null("/root/TimeManager")
	var sr = get_node_or_null("/root/StaffRoster")
	if wp == null or tm == null or sr == null:
		return
	if not wp.is_cave_day(tm.total_day_count()):
		return
	var miner_id: String = _find_auto_miner(sr, wp)
	if miner_id == "":
		return
	_run_auto_mine_day(miner_id)


## The trades-focused employee to credit today's mining to (lead preferred,
## same tie-break as BrewhouseManager._find_auto_brewer()). "" if nobody's on
## trades duty this week.
func _find_auto_miner(sr, wp) -> String:
	var candidates: Array = []
	for e in sr.all_employees():
		var emp: Employee = e
		if wp.get_worker_focus(emp.id) == "trades":
			candidates.append(emp)
	if candidates.is_empty():
		return ""
	for emp in candidates:
		if sr.is_lead(emp.id):
			return emp.id
	return String(candidates[0].id)


## Ore pool available to an off-screen miner, matching how far the player has
## actually dug (_level_unlocked) — same "don't hand out progress you
## haven't earned" rule as auto-brew only drawing on purchased stock. Deeper
## levels ADD to the pool rather than replacing it: a player who's broken
## into the deep tier can still turn up shallow ore along the way.
func _auto_mine_pool() -> Array:
	var pool: Array = ENTRANCE_ORES.duplicate()
	if _level_unlocked >= 2:
		pool.append_array(MID_ORES)
	if _level_unlocked >= 3:
		pool.append_array(DEEP_ORES)
	return pool


## Banks a day's worth of off-screen digging to CraftingInventory, scaled by
## `employee_id`'s "mining" skill (LearningSystem.skill_roll()), and grows
## that skill a little from the day's work.
func _run_auto_mine_day(employee_id: String) -> void:
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return
	var ls = get_node_or_null("/root/LearningSystem")
	var rp = get_node_or_null("/root/ResourcePriority")
	var roll: float = ls.skill_roll("mining", employee_id) if ls else 0.5
	var pool: Array = _auto_mine_pool()
	for i in range(AUTO_MINE_DIGS_PER_DAY):
		var ore: Dictionary = _pick_weighted_ore(pool, rp)
		var amount: int = int(round(AUTO_MINE_AMOUNT_PER_DIG * lerpf(0.6, 1.4, roll)))
		inv.add(String(ore.get("var", "")), amount)
	if ls:
		ls.add_practice("mining", 2.5, employee_id, roll)


## Weighted pick, boosted by any priority the player has set on an ore (see
## ResourcePriority) — e.g. marking Cobalt Ore "High" makes it turn up in
## more of the day's digging without making the others impossible to get.
func _pick_weighted_ore(pool: Array, rp: Node) -> Dictionary:
	var total := 0.0
	for p in pool:
		total += _ore_weight(p, rp)
	var r := randf() * total
	var acc := 0.0
	for p in pool:
		acc += _ore_weight(p, rp)
		if r <= acc:
			return p
	return pool[pool.size() - 1]


func _ore_weight(ore: Dictionary, rp: Node) -> float:
	var mult: float = rp.weight_mult(String(ore.get("var", ""))) if rp else 1.0
	return float(ore.get("w", 1)) * mult


# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var mod_out := {}
	for k in _modified.keys():
		mod_out["%d,%d,%d" % [k.x, k.y, k.z]] = _modified[k]
	var beams_out := {}
	for k in _beams.keys():
		beams_out["%d,%d,%d" % [k.x, k.y, k.z]] = true
	var disc_out := {}
	for k in _cavern_discovered.keys():
		disc_out[str(k)] = true
	var pipes_out := _pipes_save(_pipe_cells)
	return {
		"seed": _seed, "modified": mod_out, "beams": beams_out,
		"caverns_discovered": disc_out, "pipes": pipes_out,
		"placed_kegs": _placed_kegs.duplicate(true),
		"level_unlocked": _level_unlocked,
		"spring_found": _spring_found,
		"cave_springs": _cave_springs_found.keys(),
		"layout": LAYOUT_VERSION,
		"deepest_row": _deepest_row,
		"lifts": _lifts.keys(),
		"og_lift_tier": og_lift_tier,
		"push": push_save_data(),
		"pending_routes": _pending_routes_save(),
		"vent_pipes": _pipes_save(_vent_cells),
		"explore": explore.get_save_data(),
	}

func _pipes_save(st: Dictionary) -> Dictionary:
	var pipes_out := {}
	for k in st.keys():
		var entry: Dictionary = st[k]
		var ports_out: Array = []
		for p in (entry.get("ports", []) as Array):
			ports_out.append("%d,%d,%d" % [p.x, p.y, p.z])
		pipes_out["%d,%d,%d" % [k.x, k.y, k.z]] = {
			"part": int(entry.get("part", PipePartType.STRAIGHT)), "open": bool(entry.get("open", true)), "ports": ports_out,
			"role": String(entry.get("role", "")),
			"pct": int(entry.get("pct", 100 if bool(entry.get("open", true)) else 0)),
		}
	return pipes_out

## Saves from before the two layers kept the yeast vents with the air pipes:
## move every yeast pipe — the planner's (tagged yeast) and any line hooked
## to the cave mouth that isn't on the intake (fresh air) side — into the
## vent layer, where it draws as duct.
func _migrate_yeast_to_vents() -> void:
	var from_mouth: Dictionary = {}
	var queue: Array = []
	for e in entrance_pocket_cells():
		from_mouth[e] = true
		queue.append(e)
	var qi := 0
	while qi < queue.size():   # port-connected to the mouth, valves or not
		var pos: Vector3i = queue[qi]
		qi += 1
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = pos + off
			if from_mouth.has(n) or not _pipe_cells.has(n) or not _ports_connect(pos, n):
				continue
			from_mouth[n] = true
			queue.append(n)
	var intake: Dictionary = _piped_reachable_from([INTAKE_ANCHOR])
	for k in _pipe_cells.keys():
		var role := String(_pipe_cells[k].get("role", ""))
		var yeast: bool = role == CavePipeRoles.ROLE_YEAST or (from_mouth.has(k) and not intake.has(k)
			and role != CavePipeRoles.ROLE_CIP and role != CavePipeRoles.ROLE_TRANSFER and role != CavePipeRoles.ROLE_AIRFLOW)
		if yeast and not _vent_cells.has(k):
			var e: Dictionary = _pipe_cells[k]
			e["role"] = CavePipeRoles.ROLE_YEAST
			_vent_cells[k] = e
			_pipe_cells.erase(k)

func load_save_data(data: Dictionary) -> void:
	_seed = int(data.get("seed", _seed))
	_floor_masks.clear()   # the floor outlines come from the seed too
	# The cavern layout is derived purely from _seed — if a save carries a
	# different seed than whatever _ready() already rolled, any cached
	# layout/lookup built before this load would be stale. Clear and let it
	# regenerate lazily from the (possibly new) seed on next access.
	_cavern_cache.clear()
	_cavern_lookup_cache.clear()
	_cavern_sealed_boundary_cache.clear()
	_cavern_sealed_boundary_built = false
	_cavern_entrances_cache.clear()
	_cavern_entrances_built = false
	_spring_found = bool(data.get("spring_found", false))
	_cave_springs_found.clear()
	for w in (data.get("cave_springs", []) as Array):
		_cave_springs_found[String(w)] = true
	_level_unlocked = int(data.get("level_unlocked", 1))
	_deepest_row = int(data.get("deepest_row", ENTRY_ROW))
	_lifts.clear()
	for b in (data.get("lifts", []) as Array):
		_lifts[int(b)] = true
	og_lift_tier = int(data.get("og_lift_tier", 0))
	push_load_data(data.get("push", {}))
	if int(data.get("layout", 1)) < LAYOUT_VERSION:
		_reset_for_new_layout()
		explore.load_save_data({})
		return
	_modified.clear()
	var mod_in: Dictionary = data.get("modified", {})
	for k in mod_in.keys():
		var parts := String(k).split(",")
		_modified[Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))] = mod_in[k]
	_beams.clear()
	var beams_in: Dictionary = data.get("beams", {})
	for k in beams_in.keys():
		var parts2 := String(k).split(",")
		_beams[Vector3i(int(parts2[0]), int(parts2[1]), int(parts2[2]))] = true
	_cavern_discovered.clear()
	var disc_in: Dictionary = data.get("caverns_discovered", {})
	for k in disc_in.keys():
		_cavern_discovered[int(k)] = true
	_pipe_cells.clear()
	var needs_port_backfill: Array = []   # cells whose "ports" predate this model
	if data.has("pipes"):
		var pipes_in: Dictionary = data.get("pipes", {})
		for k in pipes_in.keys():
			var parts3 := String(k).split(",")
			var entry: Dictionary = pipes_in[k]
			var cell_key := Vector3i(int(parts3[0]), int(parts3[1]), int(parts3[2]))
			var ports: Array = []
			if entry.has("ports"):
				for ps in (entry["ports"] as Array):
					var pparts := String(ps).split(",")
					ports.append(Vector3i(int(pparts[0]), int(pparts[1]), int(pparts[2])))
			else:
				needs_port_backfill.append(cell_key)
			# Saves from before percent valves: open → 100%, closed → 0%.
			var was_open := bool(entry.get("open", true))
			var pct := int(entry.get("pct", 100 if was_open else 0))
			_pipe_cells[cell_key] = {
				"part": int(entry.get("part", PipePartType.STRAIGHT)), "open": pct > 0, "ports": ports,
				"role": String(entry.get("role", "")), "pct": pct,
			}
	else:
		# Legacy saves (pre-valve/junction pass) only had a flat "piped" bool
		# dict — migrate every legacy cell to a plain open STRAIGHT segment so
		# an existing player's laid pipe runs aren't silently deleted.
		var piped_in: Dictionary = data.get("piped", {})
		for k in piped_in.keys():
			var parts3b := String(k).split(",")
			var cell_key_b := Vector3i(int(parts3b[0]), int(parts3b[1]), int(parts3b[2]))
			_pipe_cells[cell_key_b] = { "part": PipePartType.STRAIGHT, "open": true, "ports": [] }
			needs_port_backfill.append(cell_key_b)
	# Any pipe cell saved before explicit ports existed gets a one-time
	# adjacency snapshot (today's old inferred-adjacency rule) so its
	# existing network keeps working exactly as before without a rebuild —
	# done as a SECOND pass since it depends on every other cell (and the
	# entrance pocket/intake anchor) already being loaded for neighbor checks.
	for cell_key in needs_port_backfill:
		_pipe_cells[cell_key]["ports"] = snapshot_adjacency_ports(cell_key)
	_vent_cells.clear()
	var vents_in: Dictionary = data.get("vent_pipes", {})
	for k in vents_in.keys():
		var pv := String(k).split(",")
		var ev: Dictionary = vents_in[k]
		var vports: Array = []
		for ps in (ev.get("ports", []) as Array):
			var pp := String(ps).split(",")
			vports.append(Vector3i(int(pp[0]), int(pp[1]), int(pp[2])))
		var vpct := int(ev.get("pct", 100 if bool(ev.get("open", true)) else 0))
		_vent_cells[Vector3i(int(pv[0]), int(pv[1]), int(pv[2]))] = {
			"part": int(ev.get("part", PipePartType.STRAIGHT)), "open": vpct > 0, "ports": vports,
			"role": CavePipeRoles.ROLE_YEAST, "pct": vpct,
		}
	if not data.has("vent_pipes"):
		_migrate_yeast_to_vents()
	_invalidate_pipe_reachability()
	_placed_kegs = (data.get("placed_kegs", []) as Array).duplicate(true)
	_pending_routes_load(data.get("pending_routes", []))
	explore.load_save_data(data.get("explore", {}))

## An older save's cave was a different shape (side view, 52×14×16) — its dug
## cells, pipes, beams, kegs and found caverns don't map onto the new floors,
## so it gets a FRESH cave from the same seed. The spring stays found (its
## crawlway re-opens on Floor 1) so the moonshine story keeps working.
func _reset_for_new_layout() -> void:
	_modified.clear()
	_beams.clear()
	_pipe_cells.clear()
	_vent_cells.clear()
	_invalidate_pipe_reachability()
	_placed_kegs = []
	_cavern_discovered.clear()
	_level_unlocked = 1
	_deepest_row = ENTRY_ROW
	_lifts.clear()
	if _spring_found:
		_open_spring_route()

# ─── Cave seasons: the fixed natural features (CaveSeasons runs the calendar) ─
# Generated once from the seed with the caverns. The LAYOUT never changes; what
# they do changes with the seasons (user 12-01):
#  • water CHANNELS — natural passages that lead up to some caverns' entrances;
#    after a run of spring rain they FLOOD (impassable).
#  • MUD SEAMS — one cell of that cavern's sealed shell, on the far side; it
#    softens (diggable) only in a wet spring — the other way in.
#  • the WATERFALL — a natural shaft between two floors; frozen in winter it's an
#    ice climb DOWN to a hidden ICE GROTTO (a winter-strain cavern) whose only way
#    in is that climb. Climbing back up is always possible.
var _channels: Dictionary = {}       # Vector3i -> cavern id
var _mud_seams: Dictionary = {}      # Vector3i -> cavern id
var _season_sealed: Dictionary = {}  # Vector3i -> true (round the waterfall's foot)
var waterfall_top: Vector3i = NO_CELL
var waterfall_bottom: Vector3i = NO_CELL
var grotto_id: int = -1

const CHANNEL_SHARE := 0.4           # of caverns (below the upper floors) that get a channel

func is_channel_cell(col: int, row: int, depth: int) -> bool:
	if _cavern_cache.is_empty():
		_cavern_defs()
	return _channels.has(Vector3i(col, row, depth))

func is_mud_seam(col: int, row: int, depth: int) -> bool:
	if _cavern_cache.is_empty():
		_cavern_defs()
	return _mud_seams.has(Vector3i(col, row, depth))

func is_waterfall_cell(col: int, row: int, depth: int) -> bool:
	if _cavern_cache.is_empty():
		_cavern_defs()
	var c := Vector3i(col, row, depth)
	return c == waterfall_top or c == waterfall_bottom

## A flooded channel square (spring) — water you can't walk through.
func is_flooded(col: int, row: int, depth: int) -> bool:
	if not is_channel_cell(col, row, depth):
		return false
	var sea = get_node_or_null("/root/CaveSeasons")
	return sea != null and sea.is_wet()

## Going DOWN the waterfall only works while it's frozen into an ice climb.
func waterfall_blocks(from: Vector3i, to: Vector3i) -> bool:
	if from != waterfall_top or to != waterfall_bottom:
		return false
	var sea = get_node_or_null("/root/CaveSeasons")
	return sea == null or not sea.is_frozen()

func _build_seasonal() -> void:
	_channels.clear()
	_mud_seams.clear()
	_season_sealed.clear()
	waterfall_top = NO_CELL
	waterfall_bottom = NO_CELL
	grotto_id = -1
	var taken: Dictionary = {}
	for c in _cavern_cache:
		for cell in c["cells"]:
			taken[cell] = true
		for b in c["boundary"]:
			taken[b] = true
	_build_grotto(taken)
	for c in _cavern_cache:
		if int(c["row"]) < ENTRY_ROW or bool(c.get("grotto", false)):
			continue
		if _rand01(int(c["id"]), 0, 0, 500) >= CHANNEL_SHARE:
			continue
		_build_channel(c, taken)

## A natural channel running out from cavern `c`'s entrance, plus a mud seam on
## the far side of its shell.
func _build_channel(c: Dictionary, taken: Dictionary) -> void:
	var e: Vector3i = c["entrance"]
	var lo: Vector3i = c["lo"]
	var hi: Vector3i = c["hi"]
	var mid := Vector3i((lo.x + hi.x) / 2, e.y, (lo.z + hi.z) / 2)
	var out := Vector3i(signi(e.x - mid.x), 0, signi(e.z - mid.z))
	if out.x != 0 and out.z != 0:
		out.z = 0
	if out == Vector3i.ZERO:
		return
	var side := Vector3i(out.z, 0, out.x)   # a sideways bend partway
	var length: int = 6 + int(_rand01(int(c["id"]), 0, 0, 501) * 7.0)
	var bend_at: int = 2 + int(_rand01(int(c["id"]), 0, 0, 502) * 3.0)
	var cells: Array = []
	var cur: Vector3i = e
	for i in length:
		cur += side if i == bend_at else out
		if not in_floor(cur) or taken.has(cur) or _reserved(cur) or _channels.has(cur):
			break
		cells.append(cur)
	if cells.size() < 4:
		return
	for cell in cells:
		_channels[cell] = int(c["id"])
		taken[cell] = true
	# the mud seam: the shell cell straight across the cavern from its entrance
	var far := Vector3i(lo.x + hi.x - e.x, e.y, lo.z + hi.z - e.z)
	var best: Vector3i = NO_CELL
	for b in c["boundary"]:
		if b.y != e.y or b == e:
			continue
		if best == NO_CELL or _manhattan(b, far) < _manhattan(best, far):
			best = b
	if best != NO_CELL and in_floor(best):
		_mud_seams[best] = int(c["id"])

## The waterfall + its ice grotto: on a band-1 floor below the entrance.
func _build_grotto(taken: Dictionary) -> void:
	var lo_row: int = ENTRY_ROW + 3
	var hi_row: int = band_last_row(1)
	var row: int = lo_row + int(_rand01(0, 0, 0, 510) * float(hi_row - lo_row + 1))
	var rect := floor_rect(row)
	var note: String = CAVERN_TIER3_NOTES[int(_rand01(0, 0, 0, 511) * CAVERN_TIER3_NOTES.size()) % CAVERN_TIER3_NOTES.size()]
	var id: int = _cavern_cache.size()
	for attempt in 40:
		var a := Vector3i(rect.position.x + 2 + int(_rand01(attempt, 0, 0, 512) * float(maxi(1, rect.size.x - 9))), row,
				rect.position.y + 2 + int(_rand01(attempt, 0, 0, 513) * float(maxi(1, rect.size.y - 9))))
		var cav := _cavern_shape(id, 3, note, a, taken, 9, 5)
		if cav.is_empty():
			continue
		# the waterfall's foot = the cavern's way in; the lip is straight above it
		var foot: Vector3i = cav["entrance"]
		var lip: Vector3i = foot + Vector3i(0, -1, 0)
		if not in_floor(lip) or taken.has(lip) or _reserved(lip) or taken.has(foot):
			continue
		var seal: Array = [foot + Vector3i(0, 1, 0)]
		var ok := true
		for o in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var n: Vector3i = foot + o
			if (cav["cells"] as Array).has(n):
				continue
			if _reserved(n):
				ok = false
			seal.append(n)
		if not ok:
			continue
		cav["grotto"] = true
		_cavern_cache.append(cav)
		grotto_id = id
		waterfall_bottom = foot
		waterfall_top = lip
		for s in seal:
			_season_sealed[s] = true
			taken[s] = true
		for cell in cav["cells"]:
			taken[cell] = true
		for b in cav["boundary"]:
			taken[b] = true
		taken[lip] = true
		_cavern_lookup_cache.clear()
		_cavern_sealed_boundary_cache.clear()
		_cavern_sealed_boundary_built = false
		_cavern_entrances_cache.clear()
		_cavern_entrances_built = false
		return

# ─── Push your luck (user 12-02) ─────────────────────────────────────────────
# LANDINGS every 5 floors: a big natural chamber round the lift shaft on Lower
# Level 5, 10, 15 … 45. A band's lift only stops at its landings, so a trip is
# "can I make the next landing?" (like the mines' elevator floors). Running out
# of light / air / time = a BLACKOUT, and some of this trip's finds stay in the
# dark (blackout_loss). The OG left a CAMP at the bottom of every band (his
# notes + what he stashed), and some finds come back: guano piles + saltpeter
# crusts build up again, crystals regrow on the dripstone, and a wet spring
# washes nuggets down the natural channels.
const LANDING_EVERY := 5
const LANDING_RADIUS := 2            # the chamber is 5×5 round the shaft
const BLACKOUT_LOSS := 0.5           # share of this trip's finds dropped in the dark

var _trip_loot: Dictionary = {}      # item -> amount dug since you came into the cave (not saved)

static func is_landing_row(row: int) -> bool:
	return row > ENTRY_ROW and (row - ENTRY_ROW) % LANDING_EVERY == 0

static func first_landing_row(band: int) -> int:
	for row in range(maxi(band_first_row(band), ENTRY_ROW + 1), band_last_row(band) + 1):
		if is_landing_row(row):
			return row
	return band_first_row(band)

func is_landing_cell(col: int, row: int, depth: int) -> bool:
	return is_landing_row(row) and absi(col - LIFT_COL) <= LANDING_RADIUS and absi(depth - LIFT_DEPTH) <= LANDING_RADIUS

func start_trip() -> void:
	_trip_loot.clear()

func trip_loot() -> Dictionary:
	return _trip_loot.duplicate()

## Blacked out: half (rounded up) of each thing dug this trip is left behind.
## Returns what was lost.
func blackout_loss() -> Dictionary:
	var inv = get_node_or_null("/root/CraftingInventory")
	var lost := {}
	for item in _trip_loot:
		var n: int = int(ceil(float(_trip_loot[item]) * BLACKOUT_LOSS))
		if inv:
			n = mini(n, int(inv.get_count(String(item))))
			if n > 0:
				inv.remove(String(item), n)
		if n > 0:
			lost[item] = n
	_trip_loot.clear()
	return lost

## Climbing down into an already-open square (a landing, a channel, a shaft)
## still has to pass the band gate the first time — "" = fine (and the band
## is now open), else what's missing.
func enter_band_check(from: Vector3i, to: Vector3i) -> String:
	if to.y != from.y + 1 or band_of_row(to.y) <= _level_unlocked:
		return ""
	var band := band_of_row(to.y)
	var why := band_gate_missing(band, from)
	if why != "":
		return why
	_consume_band_gate(band)
	_level_unlocked = band
	return ""

# ── The OG's camps (a milestone at the bottom of each band) ─────────────────
const CAMPS := {
	1: {"title": "The OG's first camp", "items": {"portable_battery": 2, "zinc_ore": 3},
		"text": "A bedroll, a dead lantern, two of his homemade batteries wrapped in oilcloth. A page pinned under a rock: \"Ninth floor down and the limestone's still sweet. Copper and zinc in the same seam — two of those and a lump of clay makes a cell. Light's the whole game down here. Don't come down without a spare.\""},
	2: {"title": "The OG's guano camp", "items": {"bat_guano": 6, "ochre": 2},
		"text": "Sacks of bat droppings stacked like sandbags. \"The bats come in through the north side. Their mess is the best thing I ever put on the hop yard — the piles build back if you leave them a week. Red earth here too. Painted the mash tun with it once. He hated it.\""},
	3: {"title": "The OG's cold camp", "items": {"rock_salt": 4, "manganese_ore": 3},
		"text": "Cold enough to see your breath. A rack of empty keg shells, a salt crust on everything. \"Right under the brewery, this. Cold as the walk-in and twice the size. If I'd had a way to get kegs down here without the hill I'd never have needed the cooler. Somebody should sink a shaft.\""},
	4: {"title": "The OG's last good camp", "items": {"silver_ore": 2, "azurite": 2},
		"text": "Tools laid out neat. Blue stone in a jar. \"Silver in the galena. Blue in the copper. Hot down here and the air bites. I keep thinking about the tanks up top — wild in the clean beer, batch after batch. I came down to get away from it. That's not a plan.\""},
	5: {"title": "The OG's deepest camp", "items": {"lithium_ore": 2, "quartz_crystal": 2, "gold_dust": 3},
		"text": "One lamp, still with a little charge, pointed at a wall of clear crystal. \"Nobody's been this deep. Glass you could read through. Light that lasts all day if you build the cell right. I meant to bring the brewery back with what's down here. If you're reading this, it's yours now. Do better than I did.\""},
}
var _camps_found: Dictionary = {}    # SAVED — band -> true

## Out along the lift corridor (always inside the floor), clear of the shaft and
## (except in Band 3) of the farm, which no other band reaches under.
static var _camp_cache: Dictionary = {}

static func camp_center(band: int) -> Vector3i:
	if _camp_cache.has(band):
		return _camp_cache[band]
	var out := _camp_center_calc(band)
	_camp_cache[band] = out
	return out

static func _camp_center_calc(band: int) -> Vector3i:
	var row := band_last_row(band)
	var r := floor_rect(row)
	var c := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	var farm := _cells_under(FARM_AREA)
	var tries: Array = [c, Vector2i((LIFT_COL + c.x) / 2, c.y), Vector2i(LIFT_COL, (LIFT_DEPTH + c.y) / 2), Vector2i(LIFT_COL, c.y)]
	for t in tries:
		var p: Vector2i = t
		var near_lift: bool = absi(p.x - LIFT_COL) <= 4 and absi(p.y - LIFT_DEPTH) <= 4
		if near_lift or (band != 3 and farm.grow(2).has_point(p)) or not r.grow(-3).has_point(p):
			continue
		return Vector3i(p.x, row, p.y)
	# fallback: a little up the corridor from the shaft
	return Vector3i(LIFT_COL, row, LIFT_DEPTH + (6 if c.y >= LIFT_DEPTH else -6))

static func camp_band_at(c: Vector3i) -> int:
	if c.y <= ENTRY_ROW or (c.y - ENTRY_ROW) % FLOORS_PER_BAND != FLOORS_PER_BAND - 1:
		return 0   # camps are only on each band's last floor
	for b in CAMPS:
		var cc := camp_center(int(b))
		if cc.y == c.y and absi(cc.x - c.x) <= 1 and absi(cc.z - c.z) <= 1:
			return int(b)
	return 0

func camp_found(band: int) -> bool:
	return _camps_found.has(band)

## Standing in a camp: the first time, take his stash. Returns the camp dict or {}.
func check_camp(c: Vector3i) -> Dictionary:
	var b := camp_band_at(c)
	if b == 0 or _camps_found.has(b) or not is_hollow(c.x, c.y, c.z):
		return {}
	_camps_found[b] = true
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		for item in CAMPS[b]["items"]:
			inv.add(String(item), int(CAMPS[b]["items"][item]))
	return CAMPS[b]

# ── Finds that come back ─────────────────────────────────────────────────────
const RENEWABLE := {"bat_guano": 7, "saltpeter": 14, "quartz_crystal": 28}   # item -> days to come back
var _renew: Dictionary = {}          # SAVED — Vector3i -> {"item", "ready"} (ready = total day)
var _channel_wash: Dictionary = {}   # SAVED — cavern id -> true (nuggets waiting in its channel)

func _today_day() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 1

func _note_renewable(c: Vector3i, item: String) -> void:
	if RENEWABLE.has(item):
		_renew[c] = {"item": item, "ready": _today_day() + int(RENEWABLE[item])}

func renew_spots_on(row: int) -> Array:
	var out: Array = []
	for c in _renew:
		if c.y == row:
			out.append([c, String(_renew[c]["item"]), _today_day() >= int(_renew[c]["ready"])])
	return out

## Walked onto a spot that's built back up: collect it. Returns [item, n] or [].
func collect_renewable(c: Vector3i) -> Array:
	if not _renew.has(c) or _today_day() < int(_renew[c]["ready"]):
		return []
	var item := String(_renew[c]["item"])
	_renew[c]["ready"] = _today_day() + int(RENEWABLE[item])
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		inv.add(item, 2)
	_trip_loot[item] = int(_trip_loot.get(item, 0)) + 2
	return [item, 2]

## A wet spring washes nuggets down every natural channel.
func _renew_day() -> void:
	var sea = get_node_or_null("/root/CaveSeasons")
	if sea and sea.has_method("is_wet") and sea.is_wet():
		_cavern_defs()
		for c in _channels:
			_channel_wash[int(_channels[c])] = true

func channel_has_nuggets(c: Vector3i) -> bool:
	return _channels.has(c) and _channel_wash.has(int(_channels[c])) and not is_flooded(c.x, c.y, c.z)

func collect_nuggets(c: Vector3i) -> Dictionary:
	if not channel_has_nuggets(c):
		return {}
	_channel_wash.erase(int(_channels[c]))
	var got := {"gold_dust": 1, "copper": 2}
	if band_of_row(c.y) >= 4:
		got["silver_ore"] = 1
	var inv = get_node_or_null("/root/CraftingInventory")
	for item in got:
		if inv:
			inv.add(String(item), int(got[item]))
		_trip_loot[item] = int(_trip_loot.get(item, 0)) + int(got[item])
	return got

func _key(c: Vector3i) -> String:
	return "%d,%d,%d" % [c.x, c.y, c.z]

static func _unkey(s: String) -> Vector3i:
	var p := s.split(",")
	return Vector3i(int(p[0]), int(p[1]), int(p[2]))

func push_save_data() -> Dictionary:
	var rn := {}
	for c in _renew:
		rn[_key(c)] = (_renew[c] as Dictionary).duplicate()
	return {"camps": _camps_found.keys(), "renew": rn, "wash": _channel_wash.keys()}

func push_load_data(d: Dictionary) -> void:
	_camps_found.clear()
	for b in (d.get("camps", []) as Array):
		_camps_found[int(b)] = true
	_renew.clear()
	var rn: Dictionary = d.get("renew", {})
	for k in rn:
		_renew[_unkey(String(k))] = (rn[k] as Dictionary).duplicate()
	_channel_wash.clear()
	for cid in (d.get("wash", []) as Array):
		_channel_wash[int(cid)] = true
