# cave_state.gd — Autoload "CaveState".
#
# Data model for the diggable 3D cave volume. Cells are generated
# deterministically from a stored seed (cell_at) rather than stored in full —
# only cells the player has changed (dug, collapsed, beamed) live in
# `_modified`. This keeps the save small no matter how much gets carved out.
#
# Coordinates are (col, row, depth) grid cells, NOT pixels.
# scripts/cave/cave_dig_controller.gd owns the pixel<->cell conversion,
# rendering, and which 2 of these 3 axes are currently walkable (Front View =
# col/row at a fixed depth; Side View = depth/row at a fixed col — same
# shared volume, just re-sliced).
extends Node

signal cell_changed(col: int, row: int, depth: int)

enum CellState { ROCK, HOLLOW, RUBBLE }

const COLS := 52
const ROWS := 14
const DEPTH := 16

# Pre-hollowed starting pocket at the west edge, surface depth only (this is
# the literal mouth of the cave / where the bridge lets out).
const ENTRANCE_COLS := 3
const ENTRANCE_ROW_LO := 5
const ENTRANCE_ROW_HI := 8

# Column bands re-use the same tiering as before — continuous instead of
# three discrete rooms.
const MID_TIER_COL := 15
const DEEP_TIER_COL := 35

# Base ore chance at the surface (depth 0); rises with depth to reward
# tunneling in via Side View, capped so it never dominates.
const ORE_CHANCE_BASE := 0.3
const ORE_CHANCE_PER_DEPTH := 0.02
const ORE_CHANCE_MAX := 0.6

const ENTRANCE_ORES: Array = [
	{"var": "copper", "w": 3},
	{"var": "quartz", "w": 2},
]
const MID_ORES: Array = [
	{"var": "iron_ore", "w": 4},
	{"var": "nickel_ore", "w": 3},
	{"var": "limestone", "w": 3},
	{"var": "clay", "w": 3},
	{"var": "gravel", "w": 3},
	{"var": "large_stone", "w": 2},
	{"var": "pebbles", "w": 3},
]
const DEEP_ORES: Array = [
	{"var": "tin_ore", "w": 3},
	{"var": "zinc_ore", "w": 2},
	{"var": "cobalt_ore", "w": 1},
]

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
const CAVERN_COUNT := 12
const CAVERN_TIER1_NOTES: Array = ["citrus", "green_apple", "yogurt", "lemon", "white_grape", "mineral"]
const CAVERN_TIER2_NOTES: Array = ["barnyard", "red_wine", "moss", "saline", "wet_hay", "wood", "leather", "spicy", "earthy"]
const CAVERN_TIER3_NOTES: Array = ["funky_peach", "chocolate", "blue_cheese", "marzipan", "mango", "smoked_clove", "vinegar"]

# Pre-hollowed natural chambers on the surface plane (depth 0) — reachable by
# digging east through the mid/deep tiers in Front View, not randomly buried.
# cave_dig_controller.gd anchors GoldPanSpot / CellarZone at their centers.
const POOL_ROOM := Rect2i(44, 3, 3, 4)      # cols 44-46, rows 3-6
const CELLAR_ROOM := Rect2i(48, 9, 3, 4)    # cols 48-50, rows 9-12

const SAFE_RADIUS := 4                    # cells this close to support never decay
const INTEGRITY_DECAY_PER_TICK := 0.02
const COLLAPSE_CHANCE_PER_TICK := 0.05
const MAX_SUPPORT_PROPAGATION := 24       # bound on the beam-placement BFS

const NEIGHBOR_OFFSETS: Array = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

# ─── Cave levels — spherical distance tiers from the entrance ─────────────────
# "Levels" aren't depth bands (that only rewards digging straight down the
# Side-View axis) — they're concentric spheres centered near the entrance, so
# exploring outward in ANY direction (col, row, or depth) counts toward
# reaching a deeper level. Distance is measured in the SAME per-axis-
# normalized space CaveMapView._axis_norm() already uses for its 3D box
# (((v+0.5)/count)-0.5, range -0.5..+0.5 per axis) — reusing that exact
# mapping means a "sphere of radius R" computed here lines up EXACTLY with a
# sphere of radius R later drawn in CaveMapView's already-normalized
# unit-cube space, no extra conversion factor anywhere.
const LEVEL_ORIGIN := Vector3i(0, (ENTRANCE_ROW_LO + ENTRANCE_ROW_HI) / 2, 0)
const LEVEL_RADII := [0.0, 0.40, 0.75, 1.10, 999.0]   # 4 levels; last is open-ended

func _level_radius(col: int, row: int, depth: int) -> float:
	var dc: float = (float(col) + 0.5) / float(COLS) - (float(LEVEL_ORIGIN.x) + 0.5) / float(COLS)
	var dr: float = (float(row) + 0.5) / float(ROWS) - (float(LEVEL_ORIGIN.y) + 0.5) / float(ROWS)
	var dd: float = (float(depth) + 0.5) / float(DEPTH) - (float(LEVEL_ORIGIN.z) + 0.5) / float(DEPTH)
	return sqrt(dc * dc + dr * dr + dd * dd)

## 1-based level index (1..LEVEL_RADII.size()-1) a cell falls into, purely
## from its radial distance from LEVEL_ORIGIN — never dependent on whether
## the player has actually unlocked that far yet.
func level_of(col: int, row: int, depth: int) -> int:
	var r := _level_radius(col, row, depth)
	for i in range(LEVEL_RADII.size() - 1, 0, -1):
		if r >= LEVEL_RADII[i]:
			return i + 1
	return 1

## Public wrapper — same as level_of(), named for external callers that don't
## already have col/row/depth split out.
func level_of_cell(col: int, row: int, depth: int) -> int:
	return level_of(col, row, depth)

## How many dig-steps out from a door's own cell counts as "close enough to
## sense it's there" — same reasoning/technique as
## _cavern_within_sense_range(): a player can walk right past a level door
## without ever touching it (everywhere else on that level's boundary is
## forced UNBREAKABLE), so this gives some advance notice via a hint marker,
## separate from the actual completion gate (_door_infra_ready).
const DOOR_SENSE_RADIUS := 4

var _level_defs_cache: Array = []   # [{level:int, door:Vector3i}, ...] one per interior threshold
var _level_doors_cache: Dictionary = {}   # Vector3i -> level_needed
var _level_doors_built: bool = false

## One door cell per level transition (LEVEL_RADII's interior thresholds),
## picked deterministically from _seed — mirrors _cavern_defs()'s own
## entrance-selection technique, just scanning the whole grid once (~11.6k
## cells, a one-time cost) instead of one small cavern's boundary. Cached in
## memory only, like every other seed-derived layout in this file — never
## saved, regenerates identically from _seed alone.
func _level_defs() -> Array:
	if not _level_defs_cache.is_empty():
		return _level_defs_cache
	for transition_i in range(1, LEVEL_RADII.size() - 1):
		var threshold: float = LEVEL_RADII[transition_i]
		var candidates: Array = []
		for col in range(COLS):
			for row in range(ROWS):
				for depth in range(DEPTH):
					if absf(_level_radius(col, row, depth) - threshold) < 0.02 and not _is_prehollowed(col, row, depth):
						candidates.append(Vector3i(col, row, depth))
		if not candidates.is_empty():
			var idx: int = int(_rand01(transition_i, 0, 0, 210) * float(candidates.size())) % candidates.size()
			_level_defs_cache.append({"level": transition_i + 1, "door": candidates[idx]})
	return _level_defs_cache

## Flattened Vector3i -> level_needed lookup over _level_defs(), for O(1)
## per-cell checks from _rock_hardness()/dig() — same shape as
## _cavern_lookup().
func _level_doors() -> Dictionary:
	if not _level_doors_built:
		for d in _level_defs():
			_level_doors_cache[d["door"]] = int(d["level"])
		_level_doors_built = true
	return _level_doors_cache

# ─── Rock hardness ─────────────────────────────────────────────────────────
# A 4th, orthogonal axis alongside column-tier (ore) and depth (gas/cavern) —
# an independent per-cell weighted roll, same _rand01 hashing family (new
# salt 2). Darker rendering (cave_dig_controller.gd) = harder = more hits to
# dig AND (once hollowed) less likely for that tunnel to ever collapse; the
# rarest tier can't be dug at all. At a 5% independent per-cell rate, the
# odds every one of some pocket's 6 neighbors is simultaneously unbreakable
# are astronomically small (~1.5e-8) — no realistic risk of sealing anything
# off.
enum RockHardness { SOFT, MEDIUM, HARD, UNBREAKABLE }
const HARDNESS_WEIGHTS: Array = [
	{"tier": RockHardness.SOFT, "w": 45},
	{"tier": RockHardness.MEDIUM, "w": 32},
	{"tier": RockHardness.HARD, "w": 18},
	{"tier": RockHardness.UNBREAKABLE, "w": 5},
]
const HARDNESS_HITS_BONUS := {
	RockHardness.SOFT: 0, RockHardness.MEDIUM: 1, RockHardness.HARD: 3, RockHardness.UNBREAKABLE: 0,
}
const HARDNESS_COLLAPSE_MULT := {
	RockHardness.SOFT: 1.0, RockHardness.MEDIUM: 0.6, RockHardness.HARD: 0.25, RockHardness.UNBREAKABLE: 0.0,
}
## Per-level hardness odds — level 1 keeps HARDNESS_WEIGHTS' exact numbers (no
## regression for the starting area); levels 2-4 shift progressively toward
## HARD/UNBREAKABLE, so deeper levels are mechanically tougher to dig, not
## just re-colored.
const HARDNESS_WEIGHTS_BY_LEVEL := {
	1: HARDNESS_WEIGHTS,
	2: [
		{"tier": RockHardness.SOFT, "w": 35}, {"tier": RockHardness.MEDIUM, "w": 32},
		{"tier": RockHardness.HARD, "w": 26}, {"tier": RockHardness.UNBREAKABLE, "w": 7},
	],
	3: [
		{"tier": RockHardness.SOFT, "w": 25}, {"tier": RockHardness.MEDIUM, "w": 30},
		{"tier": RockHardness.HARD, "w": 33}, {"tier": RockHardness.UNBREAKABLE, "w": 12},
	],
	4: [
		{"tier": RockHardness.SOFT, "w": 15}, {"tier": RockHardness.MEDIUM, "w": 25},
		{"tier": RockHardness.HARD, "w": 40}, {"tier": RockHardness.UNBREAKABLE, "w": 20},
	],
}

func _rock_hardness(col: int, row: int, depth: int) -> int:
	var key := Vector3i(col, row, depth)
	if key == SPRING_CELL:
		return RockHardness.MEDIUM   # the spring is always reachable — never sealed in
	if _cavern_sealed_boundary().has(key):
		return RockHardness.UNBREAKABLE
	var lvl := level_of(col, row, depth)
	# Everything beyond the currently-unlocked level is sealed UNBREAKABLE
	# except that level's own one door cell — same "force unbreakable except
	# the one exception" shape as the cavern boundary above, just keyed off
	# level instead of a per-cavern footprint.
	if lvl > _level_unlocked and int(_level_doors().get(key, -1)) != lvl:
		return RockHardness.UNBREAKABLE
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
			# A cavern's ONE guaranteed entrance must never independently
			# roll UNBREAKABLE via the normal weighted chance either —
			# otherwise the cavern would end up with zero breakable sides
			# at all. Falls back to HARD (still tough, just not impossible).
			# Same guarantee for a level's own door cell.
			if tier == RockHardness.UNBREAKABLE and (_cavern_entrances().has(key) or _guaranteed_open.has(key)
					or int(_level_doors().get(key, -1)) == lvl):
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
var _level_unlocked: int = 1   # SAVED — highest cave level the player has dug their way into so far
var _cavern_sealed_boundary_cache: Dictionary = {}   # Vector3i -> true (forced UNBREAKABLE)
var _cavern_sealed_boundary_built: bool = false
var _cavern_entrances_cache: Dictionary = {}   # Vector3i -> true (guaranteed NEVER unbreakable)
var _cavern_entrances_built: bool = false

func _ready() -> void:
	if _seed == 0:
		_seed = randi()

# ─── Deterministic generation ────────────────────────────────────────────────
func _is_entrance(col: int, row: int, depth: int) -> bool:
	return depth == 0 and col < ENTRANCE_COLS and row >= ENTRANCE_ROW_LO and row <= ENTRANCE_ROW_HI

## Public wrapper for _is_entrance — the Cave Entrance Manifold's pipe network
## is always free-standing at every one of these cells (the exhaust BFS's
## unconditional origin, see is_cavern_piped), so the pipe builder UI uses
## this to mark them as the fixed starting anchor a player builds outward from.
func is_entrance_pocket(col: int, row: int, depth: int) -> bool:
	return _is_entrance(col, row, depth)

## Every cell in the entrance pocket band (depth 0, col < ENTRANCE_COLS, row
## in ENTRANCE_ROW_LO..HI) — same shape as piped_cells()/beamed_cells(), for
## the pipe builder to render the anchor and compute frontier adjacency from.
func entrance_pocket_cells() -> Array:
	var cells: Array = []
	for col in range(ENTRANCE_COLS):
		for row in range(ENTRANCE_ROW_LO, ENTRANCE_ROW_HI + 1):
			cells.append(Vector3i(col, row, 0))
	return cells

## True for the entrance pocket, either pre-hollowed natural chamber, or a
## Wild Yeast Cavern — all always open regardless of what the random rock
## generator would otherwise place there.
func _is_prehollowed(col: int, row: int, depth: int) -> bool:
	if _is_entrance(col, row, depth):
		return true
	if depth == 0 and (POOL_ROOM.has_point(Vector2i(col, row)) or CELLAR_ROOM.has_point(Vector2i(col, row))):
		return true
	return is_cavern_cell(col, row, depth)

func pool_room_center() -> Vector3i:
	return Vector3i(POOL_ROOM.position.x + POOL_ROOM.size.x / 2, POOL_ROOM.position.y + POOL_ROOM.size.y / 2, 0)

func cellar_room_center() -> Vector3i:
	return Vector3i(CELLAR_ROOM.position.x + CELLAR_ROOM.size.x / 2, CELLAR_ROOM.position.y + CELLAR_ROOM.size.y / 2, 0)

# ─── Secret limestone spring (Deepstone Dark) + the old pipe + back exit ─────
# (user 11-21) The moonshine still's water. Hidden in solid rock a few cells in
# (level 1, depth 3) — the player has to FIND it by digging (or by breaking
# into it through a cavern). Once found, an old iron pipe someone laid long ago
# shows up running from the spring back to depth 0 and up to the cave's top
# wall, where a BACK EXIT climbs out into the forest right beside the hidden
# still. The pipe's run is an old miner's crawlway — it opens up (walkable) the
# moment the spring is found, so the back exit is easy to find, but ONLY after
# the spring. Before that the run is ordinary rock and the exit isn't there.
# The forest side (MoonshineState.CAVE_EXIT_POS) stays hidden until then too.
const SPRING_CELL := Vector3i(11, 9, 3)
const BACK_EXIT_CELL := Vector3i(11, 0, 0)
const SPRING_HINT_RADIUS := 3       # dig within this many cells → "you hear dripping water"
const SPRING_WATER := "limestone"   # WaterState type: Deepstone Dark

## The OG's hidden PANTRY (user 11-26): a door off the old pipe's crawlway, one
## cell west of the pipe, opens into a brewery-style storeroom (scenes/pantry.tscn,
## PantryState). Found with the spring. Its barrel racks age in the cave cellar
## at PANTRY_RACK_CELLS (the room sits behind the door, so it shares that air).
const PANTRY_DOOR_CELL := Vector3i(10, 3, 0)
const PANTRY_RACK_CELLS := [Vector3i(10, 3, 0), Vector3i(10, 3, 1), Vector3i(10, 3, 2), Vector3i(10, 3, 3)]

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

## The old pipe's run, spring → back exit: straight back along depth to the
## front face (depth 0), then straight up the column to the top wall.
static func spring_pipe_route() -> Array:
	var out: Array = []
	for d in range(SPRING_CELL.z, -1, -1):
		out.append(Vector3i(SPRING_CELL.x, SPRING_CELL.y, d))
	for r in range(SPRING_CELL.y - 1, BACK_EXIT_CELL.y - 1, -1):
		out.append(Vector3i(SPRING_CELL.x, r, 0))
	return out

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
	for c in spring_pipe_route():
		var cell := get_cell(c.x, c.y, c.z)
		_modified[c] = {
			"state": CellState.HOLLOW, "ore_var": "", "hits_required": 0, "integrity": 1.0, "dist": 0,
			"hardness": int(cell.get("hardness", RockHardness.SOFT)),
		}
	for c in spring_pipe_route():
		cell_changed.emit(c.x, c.y, c.z)
	force_hollow(PANTRY_DOOR_CELL)
	return true

## Standing in the spring cell (e.g. it happened to sit inside a cavern you
## walked into) also counts as finding it.
func check_spring_discovery(col: int, row: int, depth: int) -> bool:
	if _spring_found or Vector3i(col, row, depth) != SPRING_CELL:
		return false
	if not is_hollow(col, row, depth):
		return false
	return discover_spring()

# ─── Wild Yeast Caverns ────────────────────────────────────────────────────
## Lazily builds + caches every cavern's tier/note/footprint from the seed.
## Cached in memory only — regenerates identically from _seed, so it's never
## saved (only which ones got DISCOVERED is persisted, see below).
func _cavern_defs() -> Array:
	if not _cavern_cache.is_empty():
		return _cavern_cache
	for i in CAVERN_COUNT:
		var r_tier := _rand01(i, 0, 0, 100)
		var tier := 1
		if r_tier >= 0.80:
			tier = 3
		elif r_tier >= 0.45:
			tier = 2

		# Tier biases where a cavern lands along the DEPTH axis specifically —
		# Tier 3 skews deep, making Side View digging the real path to it.
		var depth_lo := 0
		var depth_hi := 4
		if tier == 2:
			depth_lo = 3
			depth_hi = 10
		elif tier == 3:
			depth_lo = 9
			depth_hi = DEPTH

		var col: int = clampi(3 + int(_rand01(i, 0, 0, 101) * float(COLS - 6)), 1, COLS - 3)
		var row: int = clampi(1 + int(_rand01(i, 0, 0, 102) * float(ROWS - 3)), 1, ROWS - 3)
		var depth: int = clampi(depth_lo + int(_rand01(i, 0, 0, 103) * float(maxi(1, depth_hi - depth_lo))), 0, DEPTH - 2)

		var pool: Array = CAVERN_TIER1_NOTES
		if tier == 3:
			pool = CAVERN_TIER3_NOTES
		elif tier == 2:
			pool = CAVERN_TIER2_NOTES
		var note: String = pool[int(_rand01(i, 0, 0, 104) * float(pool.size())) % pool.size()]

		var cells: Array = []
		for dc in range(2):
			for dr in range(3):
				for dd in range(2):
					cells.append(Vector3i(col + dc, row + dr, depth + dd))

		# Exactly ONE entrance into this cavern — every other cell touching
		# it (its full 6-neighbor boundary shell) gets forced UNBREAKABLE in
		# _rock_hardness(), so a player can only ever reach it from this one
		# deterministic direction, never accidentally break in from another
		# side. Boundary is deduped via a Dictionary (GDScript Dictionaries
		# preserve insertion order) so the candidate list stays deterministic
		# from the seed alone.
		var cell_set: Dictionary = {}
		for c in cells:
			cell_set[c] = true
		var boundary: Array = []
		var boundary_set: Dictionary = {}
		for c in cells:
			for off in NEIGHBOR_OFFSETS:
				var n: Vector3i = c + off
				if cell_set.has(n) or boundary_set.has(n):
					continue
				if n.x < 0 or n.x >= COLS or n.y < 0 or n.y >= ROWS or n.z < 0 or n.z >= DEPTH:
					continue
				boundary_set[n] = true
				boundary.append(n)
		var entrance := Vector3i(-99999, -99999, -99999)
		if not boundary.is_empty():
			var idx: int = int(_rand01(i, 0, 0, 105) * float(boundary.size())) % boundary.size()
			entrance = boundary[idx]

		_cavern_cache.append({
			"id": i, "tier": tier, "note_key": note, "cells": cells,
			"entrance": entrance, "boundary": boundary,
		})
	_ensure_starter_cavern()
	return _cavern_cache

# ─── Starter cavern guarantee ──────────────────────────────────────────────
# Every cave must give the player at least one Wild Yeast Cavern they can dig
# to from the start — inside level 1, no level doors. ~1 in 8 random seeds
# didn't (every cavern landed past level 1 or behind unbreakable rock). Seeds
# that already have one come out of this untouched; otherwise cavern 0 is
# moved into level 1 as a tier-1 cavern and the rock along its route is kept
# from ever rolling UNBREAKABLE (it can still roll HARD).
var _guaranteed_open: Dictionary = {}   # Vector3i -> true (never UNBREAKABLE)

## Kept a margin inside the level-1 radius so a route never touches a level
## door (doors sit within 0.02 of the threshold).
const STARTER_RADIUS: float = 0.37

func _ensure_starter_cavern() -> void:
	_guaranteed_open.clear()
	# Same test the player's dig hints use. Fine to call here: _cavern_cache is
	# already full, so the lookups it builds match the final layout.
	for cid in _cavern_cache.size():
		if not shortest_pathway_to_cavern(cid).is_empty():
			return
	var moved := _relocate_to_level_one(_cavern_cache[0])
	if moved.is_empty():
		push_warning("[CaveState] Couldn't place a starter cavern for seed %d" % _seed)
		return
	_cavern_cache[0] = moved
	# Everything built from the old layout during the check above is stale now.
	_cavern_lookup_cache.clear()
	_cavern_sealed_boundary_cache.clear()
	_cavern_sealed_boundary_built = false
	_cavern_entrances_cache.clear()
	_cavern_entrances_built = false
	_level_defs_cache.clear()
	_level_doors_cache.clear()
	_level_doors_built = false
	for cell in _starter_route(moved, false):
		_guaranteed_open[cell] = true

func _in_starter_zone(p: Vector3i) -> bool:
	return p.x >= 0 and p.x < COLS and p.y >= 0 and p.y < ROWS and p.z >= 0 and p.z < DEPTH \
		and _level_radius(p.x, p.y, p.z) < STARTER_RADIUS

## True for the always-open rooms (entrance pocket, pool room, cellar room).
## Deliberately avoids is_cavern_cell() — this runs while caverns are being built.
func _is_fixed_room(p: Vector3i) -> bool:
	if _is_entrance(p.x, p.y, p.z):
		return true
	return p.z == 0 and (POOL_ROOM.has_point(Vector2i(p.x, p.y)) or CELLAR_ROOM.has_point(Vector2i(p.x, p.y)))

## Would this cell roll UNBREAKABLE on the ordinary weighted chance? (Same roll
## as _rock_hardness(), without the cavern/level overrides.)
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
			return int(w["tier"]) == RockHardness.UNBREAKABLE
	return false

## Diggable route (entrance pocket → `cav`'s entrance) staying inside level 1 and
## clear of every cavern's cells and sealed shell. `respect_rock` also refuses
## cells that would roll UNBREAKABLE. Empty if there's no such route.
func _starter_route(cav: Dictionary, respect_rock: bool) -> Array:
	var target: Vector3i = cav["entrance"]
	if not _in_starter_zone(target):
		return []
	var blocked: Dictionary = {}
	var entrances: Dictionary = {}
	for c in _cavern_cache:
		entrances[c["entrance"]] = true
	for c in _cavern_cache:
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
			var n: Vector3i = cur + off
			if prev.has(n) or not _in_starter_zone(n) or blocked.has(n):
				continue
			if respect_rock and n != target and not _is_fixed_room(n) and _rolls_unbreakable(n):
				continue
			prev[n] = cur
			queue.append(n)
	return []

## Rebuild `cav` as a tier-1 cavern somewhere fully inside level 1 that doesn't
## touch the fixed rooms or another cavern, with a route back to the entrance.
## Picks deterministically from the seed. {} if nowhere fits.
func _relocate_to_level_one(cav: Dictionary) -> Dictionary:
	var taken: Dictionary = {}
	for c in _cavern_cache:
		if int(c["id"]) == int(cav["id"]):
			continue
		for cell in c["cells"]:
			taken[cell] = true
		for b in c["boundary"]:
			taken[b] = true
	var anchors: Array = []
	for depth in range(0, DEPTH - 1):
		for col in range(ENTRANCE_COLS + 1, COLS - 2):
			for row in range(1, ROWS - 3):
				anchors.append(Vector3i(col, row, depth))
	if anchors.is_empty():
		return {}
	var start: int = int(_rand01(int(cav["id"]), 0, 0, 106) * float(anchors.size())) % anchors.size()
	for k in anchors.size():
		var a: Vector3i = anchors[(start + k) % anchors.size()]
		var cells: Array = []
		var ok := true
		for dc in range(2):
			for dr in range(3):
				for dd in range(2):
					var p := Vector3i(a.x + dc, a.y + dr, a.z + dd)
					if not _in_starter_zone(p) or _is_fixed_room(p) or taken.has(p):
						ok = false
					cells.append(p)
		if not ok:
			continue
		var cell_set: Dictionary = {}
		for c in cells:
			cell_set[c] = true
		var boundary: Array = []
		var bset: Dictionary = {}
		for c in cells:
			for off in NEIGHBOR_OFFSETS:
				var n: Vector3i = c + off
				if cell_set.has(n) or bset.has(n):
					continue
				if n.x < 0 or n.x >= COLS or n.y < 0 or n.y >= ROWS or n.z < 0 or n.z >= DEPTH:
					continue
				if taken.has(n) or _is_fixed_room(n):
					ok = false
				bset[n] = true
				boundary.append(n)
		if not ok:
			continue
		# Entrance: the shell cell nearest the cave mouth, so the dig is short.
		var entrance: Vector3i = boundary[0]
		for b in boundary:
			if _in_starter_zone(b) and (not _in_starter_zone(entrance)
					or _level_radius(b.x, b.y, b.z) < _level_radius(entrance.x, entrance.y, entrance.z)):
				entrance = b
		var note: String = CAVERN_TIER1_NOTES[int(_rand01(int(cav["id"]), 0, 0, 107) * float(CAVERN_TIER1_NOTES.size())) % CAVERN_TIER1_NOTES.size()]
		var moved := {"id": cav["id"], "tier": 1, "note_key": note, "cells": cells,
			"entrance": entrance, "boundary": boundary}
		if not _starter_route(moved, false).is_empty():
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
	var found := visited.has(target)
	var qi := 0
	while qi < queue.size() and not found:
		var cur: Vector3i = queue[qi]
		qi += 1
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = cur + off
			if n.x < 0 or n.x >= COLS or n.y < 0 or n.y >= ROWS or n.z < 0 or n.z >= DEPTH:
				continue
			if visited.has(n):
				continue
			if n != target and _rock_hardness(n.x, n.y, n.z) == RockHardness.UNBREAKABLE:
				continue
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

func _ore_chance(depth: int) -> float:
	return minf(ORE_CHANCE_MAX, ORE_CHANCE_BASE + ORE_CHANCE_PER_DEPTH * float(depth))

## The generated default for a cell that hasn't been modified by the player.
func cell_at(col: int, row: int, depth: int) -> Dictionary:
	if _is_prehollowed(col, row, depth):
		# Natural chambers (entrance / pool / cellar) are stable bedrock, not
		# player-dug tunnel — always treated as fully supported.
		return { "state": CellState.HOLLOW, "ore_var": "", "hits_required": 0, "integrity": 1.0, "dist": 0 }
	var hardness := _rock_hardness(col, row, depth)
	if hardness == RockHardness.UNBREAKABLE:
		# No ore roll — never accessible, so never worth placing ore here.
		return { "state": CellState.ROCK, "ore_var": "", "hits_required": -1, "hardness": hardness }
	var bonus: int = int(HARDNESS_HITS_BONUS.get(hardness, 0))
	var r0 := _rand01(col, row, depth, 0)
	if r0 > _ore_chance(depth):
		return { "state": CellState.ROCK, "ore_var": "", "hits_required": 1 + bonus, "hardness": hardness }
	var pool: Array = ENTRANCE_ORES
	var tier := 1
	if col >= DEEP_TIER_COL:
		pool = DEEP_ORES
		tier = 3
	elif col >= MID_TIER_COL:
		pool = MID_ORES
		tier = 2
	var ov := _pick_weighted(pool, _rand01(col, row, depth, 1))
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

## True for a cell the PLAYER actually dug (not a natural pre-hollowed
## chamber) whose hollow 6-neighbor set isn't a simple straight line through
## it — an L-bend, T-junction, or X-crossing in their own tunnel network,
## never a plain corridor or dead end. Used purely as a navigation aid (the
## 2D view glows these white) so backtracking through a maze of self-dug
## tunnels is easier; pre-hollowed rooms/caverns are excluded since those
## aren't a "corner the player made."
##
## Reverted from an earlier "only col+depth (cross-view) bends count"
## restriction — in practice most corners a player actually makes while just
## tunneling around in one view are ordinary same-view L-bends, so that
## restriction cut out the majority of what used to glow and read as "the
## white corners stopped working" even though the cross-view-only logic
## itself was correct. Flag every real corner again.
func is_corner(col: int, row: int, depth: int) -> bool:
	if not is_hollow(col, row, depth) or _is_prehollowed(col, row, depth):
		return false
	var dirs: Array = []
	for off in NEIGHBOR_OFFSETS:
		var n: Vector3i = Vector3i(col, row, depth) + off
		if is_hollow(n.x, n.y, n.z):
			dirs.append(off)
	if dirs.size() < 2:
		return false
	if dirs.size() == 2 and dirs[0] == -dirs[1]:
		return false   # a plain straight corridor, not a corner
	return true

# ─── Gas hazard ───────────────────────────────────────────────────────────────
# Zero at the surface (depth 0), rising with depth — the same axis already
# driving ore/cavern rarity via Side View. Natural chambers (entrance/pool/
# cellar/Wild Yeast Caverns) always have clean air.
const GAS_CHANCE_MAX := 0.65
## CO2 problems now scale with cave LEVEL (radial distance from the
## entrance) rather than raw depth — level 1 (the starting area) stays
## completely clean air, level 2+ gets progressively worse, matching "level
## 2 and above will have more CO2 problems" directly instead of only
## rewarding straight-down Side-View digging.
const GAS_CHANCE_BY_LEVEL := {1: 0.0, 2: 0.15, 3: 0.35, 4: 0.55}

func is_gassy(col: int, row: int, depth: int) -> bool:
	if _is_prehollowed(col, row, depth):
		return false
	if is_water_pipe_cell(col, row, depth) or is_spring_cell(col, row, depth) or (_spring_found and Vector3i(col, row, depth) in PANTRY_RACK_CELLS):
		return false   # the old crawlway draws fresh air down from the back exit
	var chance: float = minf(GAS_CHANCE_MAX, float(GAS_CHANCE_BY_LEVEL.get(level_of(col, row, depth), GAS_CHANCE_MAX)))
	return _rand01(col, row, depth, 6) < chance

# ─── Digging ──────────────────────────────────────────────────────────────────
## Apply one hit to (col,row,depth). `from` is the adjacent hollow cell the
## player dug it from (used to seed the new cell's distance-from-support) —
## pass Vector3i(-99999,-99999,-99999) (the default) if unknown/not applicable.
func dig(col: int, row: int, depth: int, from: Vector3i = Vector3i(-99999, -99999, -99999)) -> Dictionary:
	var key := Vector3i(col, row, depth)
	var cell := get_cell(col, row, depth)
	var state: int = int(cell.get("state", CellState.ROCK))
	if state == CellState.HOLLOW:
		return { "ok": false, "reason": "already open" }
	if state == CellState.ROCK and int(cell.get("hardness", RockHardness.SOFT)) == RockHardness.UNBREAKABLE:
		return { "ok": false, "reason": "too hard" }
	var door_level: int = int(_level_doors().get(key, -1))
	if door_level > 0 and not _door_infra_ready(key):
		return { "ok": false, "reason": "needs_infra" }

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

	var new_dist := 9999
	if _is_prehollowed(col, row, depth):
		new_dist = 0
	elif from.x > -99999:
		var fcell := get_cell(from.x, from.y, from.z)
		if int(fcell.get("state", CellState.ROCK)) == CellState.HOLLOW:
			new_dist = int(fcell.get("dist", 0)) + 1

	_modified[key] = {
		"state": CellState.HOLLOW, "ore_var": "", "hits_required": 0, "integrity": 1.0, "dist": new_dist,
		"hardness": int(cell.get("hardness", RockHardness.SOFT)),
	}
	cell_changed.emit(col, row, depth)
	var result := { "ok": true, "done": true, "ore_var": ore_var, "amount": amount }
	if door_level > _level_unlocked:
		_level_unlocked = door_level
		result["level_unlocked"] = _level_unlocked
	if key == SPRING_CELL and discover_spring():
		result["spring_found"] = true
	return result

## True once the player's own intake ventilation pipe network physically
## reaches a door's edge — i.e. any of the door's 6 neighbors is in the
## intake header's port-connected reachable set. Reuses the exact BFS
## is_cavern_piped()/intake_is_live() already call (_piped_reachable_from),
## just seeded from INTAKE_ANCHOR and checked against a door cell instead of
## a cavern's interior. A structural "have you engineered out this far"
## gate, independent of whether the intake battery currently has charge.
func _door_infra_ready(door: Vector3i) -> bool:
	if is_network_shorted():
		return false
	var reachable: Dictionary = _piped_reachable_from([INTAKE_ANCHOR])
	for off in NEIGHBOR_OFFSETS:
		if reachable.has(door + off):
			return true
	return false

## Cells of a not-yet-unlocked level's door the player has dug anywhere
## within DOOR_SENSE_RADIUS of — a discoverability hint (separate from
## _door_infra_ready, the actual completion gate), same
## _cavern_within_sense_range() bounded-BFS technique used for cavern hints,
## just seeded from a single door cell instead of a cavern's whole
## footprint+boundary.
func hinted_level_doors() -> Array:
	var out: Array = []
	for d in _level_defs():
		var door: Vector3i = d["door"]
		if int(d["level"]) <= _level_unlocked:
			continue
		var visited: Dictionary = {door: true}
		var queue: Array = [door]
		var dist: Dictionary = {door: 0}
		var qi := 0
		var found := false
		while qi < queue.size():
			var cur: Vector3i = queue[qi]
			qi += 1
			if _is_player_dug(cur.x, cur.y, cur.z):
				found = true
				break
			var dd: int = dist[cur]
			if dd >= DOOR_SENSE_RADIUS:
				continue
			for off in NEIGHBOR_OFFSETS:
				var n: Vector3i = cur + off
				if visited.has(n):
					continue
				if n.x < 0 or n.x >= COLS or n.y < 0 or n.y >= ROWS or n.z < 0 or n.z >= DEPTH:
					continue
				visited[n] = true
				dist[n] = dd + 1
				queue.append(n)
		if found:
			out.append(door)
	return out

func current_unlocked_level() -> int:
	return _level_unlocked

func pending_level_doors() -> Array:
	var out: Array = []
	for d in _level_defs():
		if int(d["level"]) > _level_unlocked:
			out.append(d["door"])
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
# ENTRANCE_ROW_LO..HI) rather than just past its edge — an anchor adjacent to
# the pocket's natural east-bound travel rows would get shorted by accident
# any time a player laid an ordinary exhaust run nearby; requiring a branch
# away from that band makes "build a second, separate network" a deliberate
# choice, not an easy-to-trip hazard.
const INTAKE_ANCHOR := Vector3i(1, 10, 0)

## `ports` is the full, explicit set of NEIGHBOR_OFFSETS directions this
## cell physically connects toward — see port_options_for() for the valid
## shapes per part type. Never inferred from adjacency; the caller (the
## builder's rotate-then-confirm flow, or snapshot_adjacency_ports() for the
## keyboard flow) always decides this before calling.
func place_pipe_part(col: int, row: int, depth: int, part: int, ports: Array) -> bool:
	if not is_hollow(col, row, depth):
		return false
	if PIPES_REQUIRE_BEAM and not has_beam(col, row, depth):
		return false
	_pipe_cells[Vector3i(col, row, depth)] = { "part": part, "open": true, "ports": ports.duplicate() }
	_invalidate_pipe_reachability()
	cell_changed.emit(col, row, depth)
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

func remove_pipe_part(col: int, row: int, depth: int) -> void:
	_pipe_cells.erase(Vector3i(col, row, depth))
	_invalidate_pipe_reachability()

func pipe_part_at(col: int, row: int, depth: int) -> int:
	var key := Vector3i(col, row, depth)
	if not _pipe_cells.has(key):
		return -1
	return int(_pipe_cells[key]["part"])

func is_piped(col: int, row: int, depth: int) -> bool:
	return _pipe_cells.has(Vector3i(col, row, depth))

## A placed part's full port set — used by the builder's "edit an existing
## part" flow to pick a stable direction to re-anchor a replacement part's
## rotation around. Empty if nothing's placed there.
func ports_at(col: int, row: int, depth: int) -> Array:
	var key := Vector3i(col, row, depth)
	if not _pipe_cells.has(key):
		return []
	return (_pipe_cells[key]["ports"] as Array).duplicate()

## Every piped cell (any part type) — for the cave map's pathway rendering.
func piped_cells() -> Array:
	return _pipe_cells.keys()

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
func open_ends_for(col: int, row: int, depth: int) -> Array:
	var key := Vector3i(col, row, depth)
	if not _pipe_cells.has(key):
		return []
	var ports: Array = _pipe_cells[key]["ports"]
	var ends: Array = []
	for off in ports:
		var n: Vector3i = key + off
		if not _ports_connect(key, n):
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
## without spoiling anything not yet found — the entrance/pool/cellar's
## static natural chambers (always open, no discovery mechanic) plus every
## player-dug HOLLOW cell that ISN'T part of a Wild Yeast Cavern. Cavern
## cells are handled separately by discovered_cavern_cells() so an
## UNDISCOVERED cavern's location is never leaked onto the map.
func revealed_grey_cells() -> Array:
	var out: Array = []
	for col in ENTRANCE_COLS:
		for row in range(ENTRANCE_ROW_LO, ENTRANCE_ROW_HI + 1):
			out.append(Vector3i(col, row, 0))
	for col in range(POOL_ROOM.position.x, POOL_ROOM.position.x + POOL_ROOM.size.x):
		for row in range(POOL_ROOM.position.y, POOL_ROOM.position.y + POOL_ROOM.size.y):
			out.append(Vector3i(col, row, 0))
	for col in range(CELLAR_ROOM.position.x, CELLAR_ROOM.position.x + CELLAR_ROOM.size.x):
		for row in range(CELLAR_ROOM.position.y, CELLAR_ROOM.position.y + CELLAR_ROOM.size.y):
			out.append(Vector3i(col, row, 0))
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
func _cavern_within_sense_range(c: Dictionary) -> bool:
	var visited: Dictionary = {}
	var queue: Array = []
	var dist: Dictionary = {}
	for cell in (c["cells"] as Array) + (c["boundary"] as Array):
		if visited.has(cell):
			continue
		visited[cell] = true
		dist[cell] = 0
		queue.append(cell)
	var qi := 0
	while qi < queue.size():
		var cur: Vector3i = queue[qi]
		qi += 1
		if _is_player_dug(cur.x, cur.y, cur.z):
			return true
		var d: int = dist[cur]
		if d >= CAVERN_SENSE_RADIUS:
			continue
		for off in NEIGHBOR_OFFSETS:
			var n: Vector3i = cur + off
			if visited.has(n):
				continue
			if n.x < 0 or n.x >= COLS or n.y < 0 or n.y >= ROWS or n.z < 0 or n.z >= DEPTH:
				continue
			visited[n] = true
			dist[n] = d + 1
			queue.append(n)
	return false

## Every cell of an UNDISCOVERED Wild Yeast Cavern the player has dug
## anywhere within CAVERN_SENSE_RADIUS of (see _cavern_within_sense_range) —
## the cavern's
## whole footprint, not just the touched side, since a cavern's cells are
## all pre-hollowed together and showing the rest of the same pocket once
## you've found its edge isn't really a spoiler of the note/tier itself,
## same reasoning as discovered_cavern_cells(). Rendered as a dim
## "something's here" hint, distinct from that function's bright reveal.
func pathway_hinted_cavern_cells() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		if _cavern_discovered.has(int(c["id"])):
			continue
		if _cavern_within_sense_range(c):
			out.append_array(c["cells"])
	return out

## The exact entrance cell for any cavern currently hinted (see
## pathway_hinted_cavern_cells above) — "a cavern is somewhere near here" on
## its own doesn't tell a player which one of many identical-looking rock
## cells around its boundary is actually breakable, so once a cavern is
## close enough to be hinted at all, spotlight the one cell that matters.
func hinted_cavern_entrances() -> Array:
	var out: Array = []
	for c in _cavern_defs():
		if _cavern_discovered.has(int(c["id"])):
			continue
		if _cavern_within_sense_range(c):
			out.append(c["entrance"])
	return out

func set_valve_open(col: int, row: int, depth: int, open: bool) -> bool:
	var key := Vector3i(col, row, depth)
	if not _pipe_cells.has(key) or int(_pipe_cells[key]["part"]) != PipePartType.VALVE:
		return false
	_pipe_cells[key]["open"] = open
	_invalidate_pipe_reachability()
	cell_changed.emit(col, row, depth)
	return true

## Non-valve piped cells never block flow; a VALVE cell blocks only while
## closed.
func is_valve_open(col: int, row: int, depth: int) -> bool:
	var key := Vector3i(col, row, depth)
	if not _pipe_cells.has(key) or int(_pipe_cells[key]["part"]) != PipePartType.VALVE:
		return true
	return bool(_pipe_cells[key]["open"])

# ─── Reachability (valve-gated flood fill from a header's origin cells) ────
# Cached and invalidated on any pipe/valve change rather than recomputed from
# scratch every frame — is_intake_suppressed_at() is called once per frame
# from cave_dig_controller._update_asphyxiation().
var _reachable_cache_dirty: bool = true
var _exhaust_reachable_cache: Dictionary = {}
var _intake_reachable_cache: Dictionary = {}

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
func _ports_connect(a: Vector3i, b: Vector3i) -> bool:
	var off_ab: Vector3i = b - a
	var off_ba: Vector3i = a - b
	var a_ok: bool = is_entrance_pocket(a.x, a.y, a.z) or a == INTAKE_ANCHOR \
		or (_pipe_cells.has(a) and off_ab in _pipe_cells[a]["ports"])
	var b_ok: bool = is_entrance_pocket(b.x, b.y, b.z) or b == INTAKE_ANCHOR \
		or (_pipe_cells.has(b) and off_ba in _pipe_cells[b]["ports"])
	return a_ok and b_ok

func _piped_reachable_from(origin_cells: Array) -> Dictionary:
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
			if visited.has(n) or not _pipe_cells.has(n):
				continue
			if not is_valve_open(n.x, n.y, n.z):
				continue
			if not _ports_connect(pos, n):
				continue
			visited[n] = true
			queue.append(n)
	return visited

func _rebuild_pipe_reachability() -> void:
	if not _reachable_cache_dirty:
		return
	var exhaust_origin: Array = []
	for col in ENTRANCE_COLS:
		for row in range(ENTRANCE_ROW_LO, ENTRANCE_ROW_HI + 1):
			exhaust_origin.append(Vector3i(col, row, 0))
	_exhaust_reachable_cache = _piped_reachable_from(exhaust_origin)
	_intake_reachable_cache = _piped_reachable_from([INTAKE_ANCHOR])
	_reachable_cache_dirty = false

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
	if is_network_shorted():
		return false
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
		if _exhaust_reachable_cache.has(k):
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
	var pipes_out := {}
	for k in _pipe_cells.keys():
		var entry: Dictionary = _pipe_cells[k]
		var ports_out: Array = []
		for p in (entry.get("ports", []) as Array):
			ports_out.append("%d,%d,%d" % [p.x, p.y, p.z])
		pipes_out["%d,%d,%d" % [k.x, k.y, k.z]] = {
			"part": int(entry.get("part", PipePartType.STRAIGHT)), "open": bool(entry.get("open", true)), "ports": ports_out,
		}
	return {
		"seed": _seed, "modified": mod_out, "beams": beams_out,
		"caverns_discovered": disc_out, "pipes": pipes_out,
		"placed_kegs": _placed_kegs.duplicate(true),
		"level_unlocked": _level_unlocked,
		"spring_found": _spring_found,
	}

func load_save_data(data: Dictionary) -> void:
	_seed = int(data.get("seed", _seed))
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
	_level_defs_cache.clear()
	_level_doors_cache.clear()
	_level_doors_built = false
	_level_unlocked = int(data.get("level_unlocked", 1))
	_spring_found = bool(data.get("spring_found", false))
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
			_pipe_cells[cell_key] = {
				"part": int(entry.get("part", PipePartType.STRAIGHT)), "open": bool(entry.get("open", true)), "ports": ports,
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
	_invalidate_pipe_reachability()
	_placed_kegs = (data.get("placed_kegs", []) as Array).duplicate(true)
