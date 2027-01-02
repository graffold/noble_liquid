# site_grid.gd — Autoload "SiteGrid".
#
# The UNIFIED TILE GRID that models buildable space across the site: the brewery
# interior, the cold storage room, the taproom, and (later) the outside ground.
# Every buildable rule the player cares about lives here:
#
#   • ZONE     — what a cell is claimed as (brewery floor, cold room, taproom,
#                farm, outdoor brew pad, or unclaimed dirt).
#   • SURFACE  — what's laid down on it (dirt / gravel / concrete / epoxy /
#                cold-room floor). "Part of the brewery" requires EPOXY.
#   • ELEV     — elevation tier. The brewery footprint must stay FLAT (all elev 0);
#                outside farm ground downhill of the brewery needs less water.
#   • DRAIN    — a floor drain sits on the cell (needed for a valid brewery bay).
#
# WALLS ARE DERIVED, not stored: a wall exists on any edge between a claimed
# brewery/cold cell and a cell of a different zone (or off the grid). Expanding
# the brewery = claiming an adjacent cell; the shared wall vanishes and new
# perimeter wall springs up around the new footprint. The renderer / build-mode
# node reads perimeter_edges() and paints geometry to match.
#
# This autoload is the AUTHORITY (saved via SaveSystem key "site_grid"). It owns
# only DATA — no scene nodes. The static "core" walls hardcoded in main.tscn are
# left in place as the seed perimeter; expansion grows OUTWARD from the core so
# no already-placed equipment is ever stranded outside a wall.
extends Node

signal changed

const CELL: float = 100.0   # world px per grid cell (square)

enum Zone { UNCLAIMED, BREWERY, COLD, TAPROOM, FARM, BREW_PAD }
enum Surface { NONE, DIRT, GRAVEL, CONCRETE, EPOXY, COLD_FLOOR }

# The four edges of a cell, as unit steps to the neighbour across that edge.
const DIR_STEP := {
	0: Vector2i(0, -1),   # 0 = North (top edge)
	1: Vector2i(1, 0),    # 1 = East  (right edge)
	2: Vector2i(0, 1),    # 2 = South (bottom edge)
	3: Vector2i(-1, 0),   # 3 = West  (left edge)
}

# Sparse per-cell records, keyed by Vector2i(col, row):
#   { "zone": int, "surface": int, "elev": int, "drain": bool }
# Absent key ⇒ UNCLAIMED dirt at elevation 0, no drain.
var _cells: Dictionary = {}

# Cells backed by the hardcoded main.tscn core walls. These can't be un-claimed
# and their outer walls are the static scene nodes (the renderer skips them).
var _core: Dictionary = {}   # Vector2i -> true

# ─── Concrete build state (pixel space) ─────────────────────────────────────
# The abstract cell grid above drives the RULES (zoning, epoxy validity, flatness,
# farm/downhill). The geometry the player actually sees is authored in real pixels
# by brewery_build.gd, and its state is persisted HERE so there's one saved
# authority. brewery_build reads/writes these and regenerates walls/floor to match.

# Brewery expansion bays the player has claimed: bay_id(String) -> build progress.
#   { "surface": Surface.CONCRETE|EPOXY, "drain": bool }
# A bay only counts as usable brewery floor once surface==EPOXY AND drain==true.
var bays: Dictionary = {}

# Outside pads the player has PREPPED (cleared + gravel base) — the step between
# leveling the ground and pouring the foundation. bay_id -> true.
var pad_prepped: Dictionary = {}

# Cold-room footprint in world px: [x, y, w, h]. Grows when the player extends it.
# Its north edge sits flush on the building's top wall (inner edge y=20); its west
# wall runs right up to the parts sink (sink's east edge x=990) and it's deep enough
# to park full pallets of kegs + cases.
const COLD_DEFAULT_RECT := [1000.0, 20.0, 350.0, 340.0]
const COLD_LEGACY_TOP := 60.0
# Untouched defaults from older layouts — upgraded straight to COLD_DEFAULT_RECT.
const COLD_OLD_DEFAULTS := [[1050.0, 60.0, 300.0, 200.0], [1050.0, 20.0, 300.0, 240.0]]
# Layout version stored in saves. v2 = flush north edge + the behind-the-bar
# (east) door. v3 = bigger pallet-sized room out to the parts sink.
const COLD_LAYOUT_V := 3
var cold_rect: Array = COLD_DEFAULT_RECT.duplicate()

# ── Cold box COOLING CAPACITY ────────────────────────────────────────────────
# Each ceiling evaporator (cooling unit) covers COLD_SQFT_PER_UNIT of floor. The
# default room (~298 sq ft) needs 1; extending past 320 sq ft needs a 2nd, etc.
# Under-cooled rooms still help (kegs lose quality slowly instead of fast), but
# only a fully cooled room keeps kegs fresh and slows case aging.
const COLD_PX_PER_FT := 20.0
const COLD_SQFT_PER_UNIT := 320.0
const COLD_UNITS_MAX := 8
var cold_units: int = 1

func cold_sqft() -> float:
	return (float(cold_rect[2]) / COLD_PX_PER_FT) * (float(cold_rect[3]) / COLD_PX_PER_FT)

func cold_units_needed() -> int:
	return clampi(ceili(cold_sqft() / COLD_SQFT_PER_UNIT), 1, COLD_UNITS_MAX)

func cold_is_cooled() -> bool:
	return cold_units >= cold_units_needed()

func cold_box_rect() -> Rect2:
	return Rect2(float(cold_rect[0]), float(cold_rect[1]), float(cold_rect[2]), float(cold_rect[3]))

## Install one more cooling unit (Build Mode). False when already at the max.
func add_cold_unit() -> bool:
	if cold_units >= COLD_UNITS_MAX:
		return false
	cold_units += 1
	changed.emit()
	return true

# First-expansion tutorial (BuildGuide). `guide_active` arms once the player opens
# a build mode; `guide_done` latches true when the first bay is finished (or the
# player dismisses it, or a veteran save already has a usable bay).
var guide_active: bool = false
var guide_done: bool = false

# Which SIDES of the cold box hold a door: 0=North, 1=East, 2=South, 3=West.
# Rule: a side may hold a door only if it faces brewery interior (never the
# building's outside wall). The interior/exterior test lives in brewery_build
# (it knows the wall geometry); SiteGrid only stores + enforces "≥1 door".
var cold_door_sides: Dictionary = {}   # side_index(int) -> true

var _seeded: bool = false

func _ready() -> void:
	if not _seeded:
		_seed_default()

# ─── Coordinate helpers ─────────────────────────────────────────────────────

func cell_of(world_pos: Vector2) -> Vector2i:
	return Vector2i(floori(world_pos.x / CELL), floori(world_pos.y / CELL))

func cell_rect(c: Vector2i) -> Rect2:
	return Rect2(c.x * CELL, c.y * CELL, CELL, CELL)

func cell_center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * CELL, (c.y + 0.5) * CELL)

# ─── Per-cell accessors ─────────────────────────────────────────────────────

func _rec(c: Vector2i) -> Dictionary:
	return _cells.get(c, {})

func zone_of(c: Vector2i) -> int:
	return int(_rec(c).get("zone", Zone.UNCLAIMED))

func surface_of(c: Vector2i) -> int:
	return int(_rec(c).get("surface", Surface.NONE))

func elev_of(c: Vector2i) -> int:
	return int(_rec(c).get("elev", 0))

func has_drain(c: Vector2i) -> bool:
	return bool(_rec(c).get("drain", false))

func is_core(c: Vector2i) -> bool:
	return _core.has(c)

func _ensure(c: Vector2i) -> Dictionary:
	if not _cells.has(c):
		_cells[c] = {"zone": Zone.UNCLAIMED, "surface": Surface.NONE, "elev": 0, "drain": false}
	return _cells[c]

func set_zone(c: Vector2i, z: int) -> void:
	_ensure(c)["zone"] = z
	# Rule #4: the brewery footprint is always dead flat.
	if z == Zone.BREWERY or z == Zone.COLD:
		_cells[c]["elev"] = 0
	changed.emit()

func set_surface(c: Vector2i, s: int) -> void:
	_ensure(c)["surface"] = s
	changed.emit()

func set_elev(c: Vector2i, e: int) -> void:
	_ensure(c)["elev"] = e
	changed.emit()

func set_drain(c: Vector2i, on: bool) -> void:
	_ensure(c)["drain"] = on
	changed.emit()

# ─── "Part of the brewery" rule ─────────────────────────────────────────────
# A cell functions as real brewery floor only if it is claimed BREWERY, resurfaced
# in EPOXY, and enclosed (see is_enclosed). The bay it belongs to also needs a
# drain somewhere — checked at the bay level by bay_is_valid().

func is_brewery_floor(c: Vector2i) -> bool:
	return zone_of(c) == Zone.BREWERY and surface_of(c) == Surface.EPOXY and is_enclosed(c)

## World-px bounding rect of ALL brewery-zone cells (the real buildable floor,
## including any expansions). Equipment placement uses this so its bounds always
## match the actual floor instead of a stale hard-coded rect. Empty if none.
func brewery_floor_bounds() -> Rect2:
	var got := false
	var r := Rect2()
	for c in _cells.keys():
		if int(_cells[c].get("zone", Zone.UNCLAIMED)) == Zone.BREWERY:
			var cr := cell_rect(c)
			r = cr if not got else r.merge(cr)
			got = true
	return r if got else Rect2()

## True if every open edge of the cell (an edge facing a different zone / off-grid)
## either faces another brewery/cold cell or would be walled by the derived
## perimeter. Since the perimeter is derived from exactly those boundaries, an
## isolated claimed cell is always enclosable — this guards against future
## "open frontage" surfaces (e.g. a loading bay) that opt out of walls.
func is_enclosed(c: Vector2i) -> bool:
	return zone_of(c) == Zone.BREWERY or zone_of(c) == Zone.COLD

## A brewery "bay" is valid (counts as usable brewery) when all its cells are
## epoxy AND at least one carries a drain. `cells` is the contiguous claimed group.
func bay_is_valid(cells: Array) -> bool:
	var any_drain := false
	for c in cells:
		if surface_of(c) != Surface.EPOXY:
			return false
		if has_drain(c):
			any_drain = true
	return any_drain

# ─── Elevation / flatness (rule #4) ─────────────────────────────────────────

## True if the whole brewery+cold footprint sits at one elevation (must, by rule).
func is_flat_footprint() -> bool:
	for c in _cells:
		var z: int = _cells[c]["zone"]
		if (z == Zone.BREWERY or z == Zone.COLD) and int(_cells[c]["elev"]) != 0:
			return false
	return true

# ─── Claiming / expansion ───────────────────────────────────────────────────

func all_cells_in_zone(z: int) -> Array:
	var out: Array = []
	for c in _cells:
		if int(_cells[c]["zone"]) == z:
			out.append(c)
	return out

## True if `c` is unclaimed and orthogonally adjacent to at least one cell already
## in `z` — i.e. a legal spot to grow that zone into.
func can_claim(c: Vector2i, z: int) -> bool:
	if zone_of(c) != Zone.UNCLAIMED:
		return false
	for dir in DIR_STEP:
		if zone_of(c + DIR_STEP[dir]) == z:
			return true
	return false

## Claim an adjacent cell into the brewery (raw dirt — the player still has to
## lay epoxy + a drain before it counts as usable floor). Returns false if illegal.
func claim(c: Vector2i, z: int) -> bool:
	if not can_claim(c, z):
		return false
	set_zone(c, z)
	set_surface(c, Surface.CONCRETE)   # poured slab first; epoxy is a later step
	return true

# ─── Derived walls ──────────────────────────────────────────────────────────
# A wall segment sits on edge `dir` of cell `a` when `a` is a claimed room cell
# (BREWERY or COLD) and the neighbour across that edge is a DIFFERENT zone.
# Between BREWERY↔COLD there IS a wall (the cold room is insulated); between two
# BREWERY cells there is none. Core-backed edges are flagged so the renderer can
# skip them (the hardcoded scene walls already cover those).

const ROOM_ZONES := [Zone.BREWERY, Zone.COLD]

func perimeter_edges() -> Array:
	var edges: Array = []
	for c in _cells:
		var z: int = _cells[c]["zone"]
		if not (z in ROOM_ZONES):
			continue
		for dir in DIR_STEP:
			var nb: Vector2i = c + DIR_STEP[dir]
			if zone_of(nb) == z:
				continue   # same room → no wall
			# Different zone (or unclaimed / off-grid / the other room) → wall.
			edges.append({
				"cell": c,
				"dir": dir,
				"core": is_core(c) and is_core(nb),
			})
	return edges

# ─── Brewery expansion bays ─────────────────────────────────────────────────
# Bays are named pixel regions attached to the outside of the building (see
# brewery_build.gd for their geometry). SiteGrid only tracks build PROGRESS so
# it persists and so the placement/validity rules can read it.

func bay_claimed(bay_id: String) -> bool:
	return bays.has(bay_id)

func bay_surface(bay_id: String) -> int:
	return int(bays.get(bay_id, {}).get("surface", Surface.NONE))

func bay_has_drain(bay_id: String) -> bool:
	return bool(bays.get(bay_id, {}).get("drain", false))

## Epoxy accessors — so callers don't reference the Surface enum through the
## SiteGrid autoload as a type (that fails when their script is used as a base class).
func bay_is_epoxied(bay_id: String) -> bool:
	return bay_surface(bay_id) == Surface.EPOXY

func set_bay_epoxied(bay_id: String) -> bool:
	return set_bay_surface(bay_id, Surface.EPOXY)

## Whether a claimed bay is usable. "interior"-finish bays (brewery) need epoxy AND
## a drain (rule #5); "slab"-finish bays (sour warehouse) are usable once poured.
func bay_usable(bay_id: String) -> bool:
	if not bay_claimed(bay_id):
		return false
	var bp: Array = ExpansionDefs.split_key(bay_id)
	if ExpansionDefs.finish_of(bp[0]) == "slab":
		return true
	return bay_surface(bay_id) == Surface.EPOXY and bay_has_drain(bay_id)

func is_pad_prepped(bay_id: String) -> bool:
	return pad_prepped.has(bay_id)

func set_pad_prepped(bay_id: String, on: bool) -> void:
	if on:
		pad_prepped[bay_id] = true
	else:
		pad_prepped.erase(bay_id)
	changed.emit()

## Pre-registry saves keyed bays by bare id ("west"); they all belonged to the
## brewery, so prefix any ":"-less key with "brewery:".
func _migrate_key(key: String) -> String:
	return key if key.find(":") != -1 else "brewery:" + key

func _migrate_bay_keys(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in src:
		out[_migrate_key(String(k))] = src[k]
	return out

func claim_bay(bay_id: String) -> bool:
	if bays.has(bay_id):
		return false
	bays[bay_id] = {"surface": Surface.CONCRETE, "drain": false}
	changed.emit()
	return true

func set_bay_surface(bay_id: String, s: int) -> bool:
	if not bays.has(bay_id):
		return false
	bays[bay_id]["surface"] = s
	changed.emit()
	return true

func set_bay_drain(bay_id: String, on: bool) -> bool:
	if not bays.has(bay_id):
		return false
	bays[bay_id]["drain"] = on
	changed.emit()
	return true

# ─── Outside-map representation of the buildings ────────────────────────────
# Each expandable building (see ExpansionDefs) is drawn in outside.tscn as a Roof
# rect. Claiming a bay's foundation GROWS that building on the matching side out
# there, and the reclaimed ground stops being farmable. All values are outside
# pixels; bays are keyed "<building>:<bay>".

## The OUTSIDE ground strip a bay is built on — checked flat + prepped before the
## foundation can be poured. `building`/`bay` are the bare ids (not the full key).
func outside_bay_region(building: String, bay: String) -> Rect2:
	var e: Dictionary = ExpansionDefs.bay_def(building, bay)
	if e.is_empty():
		return Rect2()
	var base: Rect2 = ExpansionDefs.outside_base(building)
	var px: float = float(e.px)
	match e.side:
		"W": return Rect2(base.position.x - px, base.position.y, px, base.size.y)
		"E": return Rect2(base.end.x, base.position.y, px, base.size.y)
		"N": return Rect2(base.position.x, base.position.y - px, base.size.x, px)
		"S": return Rect2(base.position.x, base.end.y, base.size.x, px)
	return Rect2()

## A building's current outside footprint (grows as its bays are claimed). Used by
## outside_building_sync (to redraw its roof/shell).
func outside_building_footprint(building: String) -> Rect2:
	var r: Rect2 = ExpansionDefs.outside_base(building)
	for bay in ExpansionDefs.bays_of(building):
		if not bay_claimed(ExpansionDefs.make_key(building, bay)):
			continue
		var e: Dictionary = ExpansionDefs.bay_def(building, bay)
		var px: float = float(e.px)
		match e.side:
			"W": r = Rect2(r.position.x - px, r.position.y, r.size.x + px, r.size.y)
			"E": r = Rect2(r.position.x, r.position.y, r.size.x + px, r.size.y)
			"N": r = Rect2(r.position.x, r.position.y - px, r.size.x, r.size.y + px)
			"S": r = Rect2(r.position.x, r.position.y, r.size.x, r.size.y + px)
	return r

## True if `rect` (world/outside space) sits under ANY building's footprint — used
## by farm_grid to stop planting on ground that's now a building.
func outside_building_blocks(rect: Rect2) -> bool:
	for b in ExpansionDefs.buildings():
		if outside_building_footprint(b).intersects(rect):
			return true
	for b in ExpansionDefs.buildings():
		for cell in claimed_squares(b):
			if out_cell_rect(cell).intersects(rect):
				return true
	return tank_farm_blocks(rect)

# ─── Per-square building expansion (100px OUTSIDE cells) ─────────────────────
# The player grows a building one 100px square at a time (outside is canonical —
# that's what they click). Each claimed square renders as floor + outer walls
# outside, and maps into an interior floor tile (interior_cell_rect).
const BCELL := 100.0
const _DIRS4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

# Claimed expansion squares per building: building -> { "col,row": true }.
var room_squares: Dictionary = {}

# Reinforced ground under the outside tank farm (per square), and the paid retrofit
# an existing roof square needs before it can carry a big tank.
const HEAVY_FOUNDATION_COST := 450.0
const ROOF_RETROFIT_COST := 350.0

# Reinforced earth under outdoor / roof-supported tank pads: "col,row" -> true.
var heavy_prep: Dictionary = {}
# Outside tank farm wings: [{ "rect": Rect2 (outside px), "door": Vector2 (where the
# way down to it sits inside the brewery) }]. Placed by TankFarmPlacer.
var tank_farms: Array = []
# Tank-ready roof sections: building -> { "col,row": true }.
var tank_roofs: Dictionary = {}
## 11-30 the sour warehouse moved north by this many outside cells (BCELL px each)
const SOUR_MOVE_CELLS := 5

func _bkey(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]

## World rect of an outside 100px grid cell.
func out_cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(cell.x * BCELL, cell.y * BCELL, BCELL, BCELL)

## The outside grid cell containing a world point.
func out_cell_at(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / BCELL), floori(p.y / BCELL))

## True if a cell is part of a building's hardcoded CORE footprint.
func _is_core_square(building: String, cell: Vector2i) -> bool:
	return ExpansionDefs.outside_base(building).intersects(out_cell_rect(cell).grow(-2.0))

func is_claimed_square(building: String, cell: Vector2i) -> bool:
	return room_squares.get(building, {}).has(_bkey(cell))

## Part of the building (core or a claimed expansion square).
func is_building_square(building: String, cell: Vector2i) -> bool:
	return _is_core_square(building, cell) or is_claimed_square(building, cell)

## Every 100px square that currently belongs to `building` (core + claimed).
func building_squares(building: String) -> Array:
	var out: Array = claimed_squares(building)
	var base: Rect2 = ExpansionDefs.outside_base(building)
	if base.size == Vector2.ZERO:
		return out
	var c0 := floori(base.position.x / BCELL) - 1
	var r0 := floori(base.position.y / BCELL) - 1
	var c1 := ceili(base.end.x / BCELL) + 1
	var r1 := ceili(base.end.y / BCELL) + 1
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			var cell := Vector2i(c, r)
			if _is_core_square(building, cell):
				out.append(cell)
	return out

## True if `rect` overlaps a tank farm wing. `door_room` also keeps the walk-up to its
## south door clear.
func tank_farm_blocks(rect: Rect2, door_room: float = 0.0) -> bool:
	for f in tank_farms:
		if (f.rect as Rect2).grow_individual(0.0, 0.0, 0.0, door_room).intersects(rect):
			return true
	return false

func add_tank_farm(rect: Rect2, door: Vector2) -> void:
	tank_farms.append({"rect": rect, "door": door})
	changed.emit()

func is_heavy_prep(cell: Vector2i) -> bool:
	return heavy_prep.has(_bkey(cell))

## Reinforced earth / foundation for heavy outdoor or roof-supported tanks.
func heavy_prep_square(cell: Vector2i) -> bool:
	if is_building_square("brewery", cell):
		return false
	if _in_no_build(cell):
		return false
	heavy_prep[_bkey(cell)] = true
	changed.emit()
	return true

func is_tank_roof(building: String, cell: Vector2i) -> bool:
	return tank_roofs.get(building, {}).has(_bkey(cell))

## Paid retrofit: flip an existing brewery roof square to tank-ready.
func retrofit_tank_roof(building: String, cell: Vector2i) -> bool:
	if not is_building_square(building, cell):
		return false
	if is_tank_roof(building, cell):
		return false
	if not tank_roofs.has(building):
		tank_roofs[building] = {}
	tank_roofs[building][_bkey(cell)] = true
	changed.emit()
	return true

## The building square whose INTERIOR tile holds this indoor point, or null.
func square_at_interior(building: String, world_pos: Vector2):
	var sq = expansion_square_at(building, world_pos)
	if sq != null:
		return sq
	for cell in building_squares(building):
		if interior_cell_rect(building, cell).has_point(world_pos):
			return cell
	return null

## True if the interior point sits under a retrofitted tank-ready roof square.
func is_tank_roof_at(building: String, world_pos: Vector2) -> bool:
	var sq = square_at_interior(building, world_pos)
	return sq != null and is_tank_roof(building, sq)

# Zones the player can't build on (the street/off-map — everything west of x80).
const NO_BUILD_ZONES := [Rect2(-8000.0, -8000.0, 8080.0, 20000.0)]

func _in_no_build(cell: Vector2i) -> bool:
	var r: Rect2 = out_cell_rect(cell)
	for z in NO_BUILD_ZONES:
		if z.intersects(r):
			return true
	return false

## Claimable if not already building, adjacent to a building square of THIS
## building, not overlapping another building's core, and not on a no-build zone.
##
## PLUS an interior-contiguity rule: the outside building footprint is a different
## SHAPE than the interior room (e.g. the brewery is short-and-wide outside but a
## tall room inside), so `interior_cell_rect` jumps discontinuously if expansion
## wraps around a corner past the core's row/col band. A claim is only legal if its
## interior tile actually joins the room — it either touches a room edge, or sits
## edge-to-edge with an existing claimed square's interior tile. That keeps the
## interior a single sealed blob (no floating tiles the player can walk out beside).
func can_claim_square(building: String, cell: Vector2i) -> bool:
	if is_building_square(building, cell):
		return false
	if _in_no_build(cell):
		return false
	for b in ExpansionDefs.buildings():
		if b != building and _is_core_square(b, cell):
			return false
	if tank_farm_blocks(out_cell_rect(cell), BCELL):
		return false
	var outside_adjacent: bool = false
	for d in _DIRS4:
		if is_building_square(building, cell + d):
			outside_adjacent = true
			break
	if not outside_adjacent:
		return false
	if _interior_touches_room_edge(building, cell):
		return true
	for d in _DIRS4:
		var nb: Vector2i = cell + d
		if is_claimed_square(building, nb) and _interior_edge_adjacent(building, cell, nb):
			return true
	return false

## True if two cells' interior tiles sit edge-to-edge (share a full side) — i.e. the
## player can walk between them with no wall.
## The step is normally exactly 100px, but the interior room is a little smaller than
## the outside footprint (e.g. brewery 1980x1180 vs 2000x1200), so where the in-band
## stepping meets the past-the-room-edge stepping (east/south) neighbouring tiles sit
## 100 - (mismatch) px apart and overlap slightly. Accept that seam too, otherwise the
## yard's far corner (east AND south of the building) can never be claimed.
func _interior_edge_adjacent(building: String, a: Vector2i, b: Vector2i) -> bool:
	var ra: Rect2 = interior_cell_rect(building, a)
	var rb: Rect2 = interior_cell_rect(building, b)
	var dx: float = absf(ra.position.x - rb.position.x)
	var dy: float = absf(ra.position.y - rb.position.y)
	var seam := _interior_seam(building)
	var step_x_ok: bool = absf(dx - BCELL) < 1.0 or (seam.x > 0.5 and absf(dx - (BCELL - seam.x)) < 1.0)
	var step_y_ok: bool = absf(dy - BCELL) < 1.0 or (seam.y > 0.5 and absf(dy - (BCELL - seam.y)) < 1.0)
	return (dx < 1.0 and step_y_ok) or (dy < 1.0 and step_x_ok)

## How much smaller (px) the interior room is than the outside footprint's whole
## cells on each axis — the overlap at the east/south seam (0 when they match).
func _interior_seam(building: String) -> Vector2:
	var base: Rect2 = ExpansionDefs.outside_base(building)
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	var cols := ceili(base.end.x / BCELL) - floori(base.position.x / BCELL)
	var rows := ceili(base.end.y / BCELL) - floori(base.position.y / BCELL)
	return Vector2(maxf(0.0, cols * BCELL - ir.size.x), maxf(0.0, rows * BCELL - ir.size.y))

## True if a cell's interior tile sits directly outside one of the room's four edges,
## fully within that edge's span — a valid attachment point to the room proper.
func _interior_touches_room_edge(building: String, cell: Vector2i) -> bool:
	var r: Rect2 = interior_cell_rect(building, cell)
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	# The last in-band column/row overhangs the room by the seam (see _interior_seam),
	# so allow that much past the far edge — else e.g. the south square under the
	# building's east-most column can never attach.
	var seam := _interior_seam(building)
	var y_in: bool = r.position.y >= ir.position.y - 1.0 and r.end.y <= ir.end.y + seam.y + 1.0
	var x_in: bool = r.position.x >= ir.position.x - 1.0 and r.end.x <= ir.end.x + seam.x + 1.0
	if absf(r.end.x - ir.position.x) < 1.0 and y_in:   # west of room
		return true
	if absf(r.position.x - ir.end.x) < 1.0 and y_in:   # east of room
		return true
	if absf(r.end.y - ir.position.y) < 1.0 and x_in:   # north of room
		return true
	if absf(r.position.y - ir.end.y) < 1.0 and x_in:   # south of room
		return true
	return false

## `style` is the finished floor's look (FLOOR_STYLES); "" leaves the default flake.
func claim_square(building: String, cell: Vector2i, wall: String = "wood", floor: String = "concrete", style: String = "") -> bool:
	if not can_claim_square(building, cell):
		return false
	if not room_squares.has(building):
		room_squares[building] = {}
	var data := {"wall": wall, "floor": floor}
	if style in FLOOR_STYLES:
		data["style"] = style
	room_squares[building][_bkey(cell)] = data
	changed.emit()
	return true

func _square_data(building: String, cell: Vector2i) -> Dictionary:
	var v = room_squares.get(building, {}).get(_bkey(cell), {})
	return v if v is Dictionary else {}

func square_wall(building: String, cell: Vector2i) -> String:
	return String(_square_data(building, cell).get("wall", "wood"))

func square_floor(building: String, cell: Vector2i) -> String:
	return String(_square_data(building, cell).get("floor", "concrete"))

func set_square_material(building: String, cell: Vector2i, wall: String, floor: String) -> void:
	if is_claimed_square(building, cell):
		var data := _square_data(building, cell).duplicate()   # keeps the floor's style + colour
		data["wall"] = wall
		data["floor"] = floor
		room_squares[building][_bkey(cell)] = data
		changed.emit()

## An expansion square's finished-floor look ("flake" unless set otherwise).
func square_floor_style(building: String, cell: Vector2i) -> String:
	return String(_square_data(building, cell).get("style", "flake"))

## An expansion square's floor colour as html-hex, or "" (the default floor teal).
func square_floor_color_str(building: String, cell: Vector2i) -> String:
	return String(_square_data(building, cell).get("color", ""))

## Finish an expansion square's floor, or restyle one that's already finished.
func set_square_finish(building: String, cell: Vector2i, style: String, color_hex: String) -> void:
	if not is_claimed_square(building, cell) or not (style in FLOOR_STYLES):
		return
	var data := _square_data(building, cell).duplicate()
	data["floor"] = "epoxy"
	data["style"] = style
	data["color"] = color_hex
	room_squares[building][_bkey(cell)] = data
	changed.emit()

# ─── Blank squares ───────────────────────────────────────────────────────────
# A square the player just added has blank walls + a blank floor (ExpansionDefs.BLANK)
# until both are picked. Squares with no outside edge have no walls to pick.

func is_floor_blank(building: String, cell: Vector2i) -> bool:
	return is_claimed_square(building, cell) and square_floor(building, cell) == ExpansionDefs.BLANK

func is_wall_blank(building: String, cell: Vector2i) -> bool:
	if not is_claimed_square(building, cell) or square_wall(building, cell) != ExpansionDefs.BLANK:
		return false
	for d in _DIRS4:
		if _wall_on_edge(building, cell, d):
			return true
	return false

func is_square_blank(building: String, cell: Vector2i) -> bool:
	return is_floor_blank(building, cell) or is_wall_blank(building, cell)

## Every square still waiting for walls or a floor.
func blank_squares(building: String) -> Array:
	return claimed_squares(building).filter(func(c): return is_square_blank(building, c))

## Fill in the blank parts of these squares ("" leaves that part blank). Anything
## already picked is kept.
func fill_squares(building: String, cells: Array, wall: String, floor: String, style: String = "") -> void:
	for cell in cells:
		if not is_claimed_square(building, cell):
			continue
		var data := _square_data(building, cell).duplicate()
		if wall != "" and is_wall_blank(building, cell):
			data["wall"] = wall
		if floor != "" and is_floor_blank(building, cell):
			data["floor"] = floor
			if style in FLOOR_STYLES:
				data["style"] = style
		room_squares[building][_bkey(cell)] = data
	changed.emit()

## What a square looks like from outside. One that's boxed in on every side never gets
## walls of its own, so it takes after a neighbour.
func square_wall_look(building: String, cell: Vector2i) -> String:
	var own := square_wall(building, cell)
	if own != ExpansionDefs.BLANK or is_wall_blank(building, cell):
		return own
	for d in _DIRS4:
		if is_claimed_square(building, cell + d) and square_wall(building, cell + d) != ExpansionDefs.BLANK:
			return square_wall(building, cell + d)
	return own

func claimed_squares(building: String) -> Array:
	var out: Array = []
	for k in room_squares.get(building, {}):
		var p: PackedStringArray = String(k).split(",")
		out.append(Vector2i(int(p[0]), int(p[1])))
	return out

## Which sides (W/E/N/S) have ANY claimed square just outside the core — so the
## interior controller knows which hardcoded core wall to retract.
func expanded_sides(building: String) -> Dictionary:
	var sides := {}
	var base: Rect2 = ExpansionDefs.outside_base(building)
	for cell in claimed_squares(building):
		var r: Rect2 = out_cell_rect(cell)
		if r.end.x <= base.position.x + 2: sides["W"] = true
		elif r.position.x >= base.end.x - 2: sides["E"] = true
		if r.end.y <= base.position.y + 2: sides["N"] = true
		elif r.position.y >= base.end.y - 2: sides["S"] = true
	return sides

## Outer wall edges of the claimed squares. A wall goes on an edge that faces a
## non-building cell OR faces a claimed square whose interior tile is drawn somewhere
## non-adjacent (a wrap-around discontinuity) — so that side still needs sealing even
## though the neighbour is "part of the building". Core neighbours are skipped: those
## edges open onto the room and are handled by the room-edge wall retraction.
func expansion_perimeter(building: String) -> Array:
	var edges: Array = []
	for cell in claimed_squares(building):
		for d in _DIRS4:
			if _wall_on_edge(building, cell, d):
				edges.append({"cell": cell, "dir": d})
	return edges

func _wall_on_edge(building: String, cell: Vector2i, d: Vector2i) -> bool:
	var nb: Vector2i = cell + d
	if not is_building_square(building, nb):
		return true
	return is_claimed_square(building, nb) and not _interior_edge_adjacent(building, cell, nb)

# ─── Interior mapping (outside square → interior floor rect) ─────────────────
# NOT an affine stretch (that made the interior look narrow-and-long because the
# room is much taller-per-width than the outside building). Instead each expansion
# square is a real 100px SQUARE, anchored to the matching interior room EDGE and
# stepped outward one BCELL per cell — so a square outside is a square inside.
func interior_cell_rect(building: String, cell: Vector2i) -> Rect2:
	var base: Rect2 = ExpansionDefs.outside_base(building)
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	var bc0 := floori(base.position.x / BCELL)
	var br0 := floori(base.position.y / BCELL)
	var bc1 := ceili(base.end.x / BCELL) - 1
	var br1 := ceili(base.end.y / BCELL) - 1
	var ix: float
	if cell.x < bc0:
		ix = ir.position.x - float(bc0 - cell.x) * BCELL
	elif cell.x > bc1:
		ix = ir.end.x + float(cell.x - bc1 - 1) * BCELL
	else:
		ix = ir.position.x + float(cell.x - bc0) * BCELL
	var iy: float
	if cell.y < br0:
		iy = ir.position.y - float(br0 - cell.y) * BCELL
	elif cell.y > br1:
		iy = ir.end.y + float(cell.y - br1 - 1) * BCELL
	else:
		iy = ir.position.y + float(cell.y - br0) * BCELL
	return Rect2(ix, iy, BCELL, BCELL)

# ─── Entrance doors follow SOUTH expansion ────────────────────────────────────
# Building squares straight south of the entrance pushes the building's south face
# out (the 3D exterior already draws the ENTER door on that new face — see
# exterior_builder.south_z). The walk-in door triggers (outside DoorToInside,
# inside DoorToOutside) and the spawn points must follow, or the door ends up
# buried under the new squares' solid collision and you can't get back in.
const OUTSIDE_DOOR_INSET := 12.0    # outside door trigger centre, past the south face
const LOADING_DOOR_X := 284.0       # the loading door, from the west corner (5.2 m, ExteriorBuilder)
const OUTSIDE_SPAWN_DROP := 88.0    # leaving the brewery: spawn this far below the door
const INTERIOR_DOOR_INSET := 4.0    # inside exit trigger centre, past the south edge
const INTERIOR_SPAWN_RISE := 54.0   # entering: spawn this far above (inside) the exit

## Squares claimed straight south of the core in outside column `col`, counted
## contiguously from the core's south edge (a gap ends the stack).
func south_stack_depth(building: String, col: int) -> int:
	var row0 := ceili(ExpansionDefs.outside_base(building).end.y / BCELL)
	var n := 0
	while is_claimed_square(building, Vector2i(col, row0 + n)):
		n += 1
		if n > 200:
			break
	return n

## Outside: where the brewery's walk-in DoorToInside belongs (centre). Column = the
## one under the door gap centre (x1100 → col 11, same column the exterior uses).
func outside_entrance_pos(building: String) -> Vector2:
	var gap = ExpansionDefs.def(building).get("door_gap", Vector2(1050, 1150))
	var x: float = (float(gap.x) + float(gap.y)) * 0.5
	var depth := south_stack_depth(building, floori(x / BCELL))
	var south: float = outside_building_footprint(building).end.y
	return Vector2(x, south + float(depth) * BCELL + OUTSIDE_DOOR_INSET)

## Outside: the brewery's loading door (centre of the wall it's in, at ground level). It's
## pushed south by the squares in front of it, like the entrance, so the dock goes with it
## (exterior_builder.gd draws the door at the same spot).
func outside_dock_pos(building: String) -> Vector2:
	var x: float = ExpansionDefs.outside_base(building).position.x + LOADING_DOOR_X
	return Vector2(x, outside_building_footprint(building).end.y + float(south_stack_depth(building, floori(x / BCELL))) * BCELL)

## Outside spawn point when the player walks out of the building.
func outside_exit_spawn(building: String) -> Vector2:
	return outside_entrance_pos(building) + Vector2(0, OUTSIDE_SPAWN_DROP)

## The outside column whose interior tiles sit under the interior exit door.
func interior_exit_col(building: String) -> int:
	var d: Dictionary = ExpansionDefs.def(building).get("exit_door", {})
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	var x: float = (float(d.get("lo", 0.0)) + float(d.get("hi", 0.0))) * 0.5
	var bc0 := floori(ExpansionDefs.outside_base(building).position.x / BCELL)
	return bc0 + floori((x - ir.position.x) / BCELL)

## How many squares are built straight south of the interior exit (0 = door on the
## room's own south wall, as authored).
func interior_exit_depth(building: String) -> int:
	var d: Dictionary = ExpansionDefs.def(building).get("exit_door", {})
	if String(d.get("side", "")) != "S":
		return 0
	return south_stack_depth(building, interior_exit_col(building))

## The square whose south face carries the moved interior exit (only when depth > 0).
func interior_exit_cell(building: String) -> Vector2i:
	var row0 := ceili(ExpansionDefs.outside_base(building).end.y / BCELL)
	return Vector2i(interior_exit_col(building), row0 + interior_exit_depth(building) - 1)

## Inside: where the DoorToOutside trigger belongs (centre).
func interior_exit_pos(building: String) -> Vector2:
	var d: Dictionary = ExpansionDefs.def(building).get("exit_door", {})
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	var x: float = (float(d.get("lo", 0.0)) + float(d.get("hi", 0.0))) * 0.5
	if interior_exit_depth(building) == 0:
		return Vector2(x, ir.end.y + INTERIOR_DOOR_INSET)
	var last: Rect2 = interior_cell_rect(building, interior_exit_cell(building))
	return Vector2(last.get_center().x, last.end.y + INTERIOR_DOOR_INSET)

## Inside spawn point when the player walks in from outside.
func interior_entry_spawn(building: String) -> Vector2:
	return interior_exit_pos(building) - Vector2(0, INTERIOR_SPAWN_RISE)

# ─── Interior floor surfaces + drains (the room's own 100px cells) ──────────
# Every shell building's interior has a per-cell FLOOR surface and an optional
# DRAIN. Cells are the room's own 100px grid: cell (c,r) → Rect2(ir.x + c*100,
# ir.y + r*100, 100, 100) with ir = ExpansionDefs.interior_rect (so (0,0) is the
# room's top-left). Surfaces: "concrete" (raw) / "epoxy" (finished brewery floor —
# tanks need epoxy). Drains form a CONNECTED network back to the seeded outlet
# trench: a new drain must sit on epoxy floor orthogonally adjacent to an existing
# drain. Tanks may sit OVER a drain (it's only a floor property, not collision).

var interior_floor: Dictionary = {}        # building -> { "c,r": "concrete"|"epoxy" }
var interior_floor_color: Dictionary = {}  # building -> { "c,r": html-hex }  (per-square
                                           # epoxy color; absent ⇒ use the brand color)
var interior_drains: Dictionary = {}       # building -> { "c,r": true }
# Per-square FINISH on finished (epoxy-surface) floor: "flake" (flake epoxy, the
# default — absent ⇒ flake) or "hex" (hex tile). Both count as finished floor for
# tanks/drains; it's only the look. Both are tinted by the square's colour.
var interior_floor_style: Dictionary = {}  # building -> { "c,r": "flake"|"hex"|"mosaic" }
const FLOOR_STYLES := ["flake", "hex", "mosaic"]

func _ifkey(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]

## Room size in cells (cols, rows), from the interior_rect.
func ifloor_dims(building: String) -> Vector2i:
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	return Vector2i(int(round(ir.size.x / BCELL)), int(round(ir.size.y / BCELL)))

func ifloor_cell_rect(building: String, cell: Vector2i) -> Rect2:
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	return Rect2(ir.position.x + cell.x * BCELL, ir.position.y + cell.y * BCELL, BCELL, BCELL)

func ifloor_cell_at(building: String, world_pos: Vector2) -> Vector2i:
	var ir: Rect2 = ExpansionDefs.interior_rect(building)
	return Vector2i(floori((world_pos.x - ir.position.x) / BCELL), floori((world_pos.y - ir.position.y) / BCELL))

func _in_room(building: String, cell: Vector2i) -> bool:
	var d: Vector2i = ifloor_dims(building)
	return cell.x >= 0 and cell.y >= 0 and cell.x < d.x and cell.y < d.y

func ifloor_surface(building: String, cell: Vector2i) -> String:
	return String(interior_floor.get(building, {}).get(_ifkey(cell), "concrete"))

func ifloor_is_epoxy(building: String, cell: Vector2i) -> bool:
	return ifloor_surface(building, cell) == "epoxy"

## The claimed expansion square whose interior tile contains `world_pos`, or null.
## (Expansion squares sit OUTSIDE the original room, so the room's ifloor grid
## doesn't know about them.)
func expansion_square_at(building: String, world_pos: Vector2):
	for cell in claimed_squares(building):
		if interior_cell_rect(building, cell).has_point(world_pos):
			return cell
	return null

## Is the floor at this interior world position finished (epoxy)? Inside the original
## room → that room cell's surface; on an expansion square → the floor the square was
## built with (or later epoxied). Tanks need this to be true under their feet.
func is_epoxy_at(building: String, world_pos: Vector2) -> bool:
	# Expansion first: the room's last row/column of cells overhangs the room by 20 px,
	# onto the squares built south/east of it.
	var sq = expansion_square_at(building, world_pos)
	if sq != null:
		return square_floor(building, sq) == "epoxy"
	var cell: Vector2i = ifloor_cell_at(building, world_pos)
	return _in_room(building, cell) and ifloor_is_epoxy(building, cell)

## Set a cell's surface. For epoxy, an optional `color_hex` stores that square's own
## epoxy color (so the player can color new expansion floor differently); "" leaves it
## on the brand-color default.
func set_ifloor_surface(building: String, cell: Vector2i, surf: String, color_hex: String = "") -> void:
	if not _in_room(building, cell):
		return
	if not interior_floor.has(building):
		interior_floor[building] = {}
	interior_floor[building][_ifkey(cell)] = surf
	if color_hex != "":
		if not interior_floor_color.has(building):
			interior_floor_color[building] = {}
		interior_floor_color[building][_ifkey(cell)] = color_hex
	changed.emit()

## This cell's stored epoxy color as an html-hex string, or "" (⇒ use the brand color).
func ifloor_color_str(building: String, cell: Vector2i) -> String:
	return String(interior_floor_color.get(building, {}).get(_ifkey(cell), ""))

## A finished square's look ("flake" unless set to "hex").
func ifloor_style(building: String, cell: Vector2i) -> String:
	return String(interior_floor_style.get(building, {}).get(_ifkey(cell), "flake"))

## Set one square's finish (and optionally its colour) in one grid update.
func set_ifloor_style(building: String, cell: Vector2i, style: String, color_hex: String = "") -> void:
	if not _in_room(building, cell) or not (style in FLOOR_STYLES):
		return
	if not interior_floor_style.has(building):
		interior_floor_style[building] = {}
	interior_floor_style[building][_ifkey(cell)] = style
	if color_hex != "":
		if not interior_floor_color.has(building):
			interior_floor_color[building] = {}
		interior_floor_color[building][_ifkey(cell)] = color_hex
	changed.emit()

## Restyle every finished square in this building at once (colour + finish),
## expansion squares included.
func set_all_epoxy_style(building: String, style: String, color_hex: String) -> void:
	if not (style in FLOOR_STYLES):
		return
	if not interior_floor_style.has(building):
		interior_floor_style[building] = {}
	if not interior_floor_color.has(building):
		interior_floor_color[building] = {}
	for k in interior_floor.get(building, {}):
		if String(interior_floor[building][k]) == "epoxy":
			interior_floor_style[building][k] = style
			interior_floor_color[building][k] = color_hex
	for cell in claimed_squares(building):
		if square_floor(building, cell) == "epoxy":
			var data := _square_data(building, cell).duplicate()
			data["style"] = style
			data["color"] = color_hex
			room_squares[building][_bkey(cell)] = data
	changed.emit()

## Repaint every epoxy cell in this building's interior to one color in a single
## grid update (used by the Build Mode "Change All Epoxy" button) — cheaper than
## calling set_ifloor_surface per cell, which would fire a full rebuild each time.
func set_all_epoxy_color(building: String, color_hex: String) -> void:
	if not interior_floor_color.has(building):
		interior_floor_color[building] = {}
	for k in interior_floor.get(building, {}):
		if String(interior_floor[building][k]) == "epoxy":
			interior_floor_color[building][k] = color_hex
	changed.emit()

## Every epoxy floor cell (for the renderer + placement checks).
func epoxy_cells(building: String) -> Array:
	var out: Array = []
	for k in interior_floor.get(building, {}):
		if String(interior_floor[building][k]) == "epoxy":
			var p: PackedStringArray = String(k).split(",")
			out.append(Vector2i(int(p[0]), int(p[1])))
	return out

func is_idrain(building: String, cell: Vector2i) -> bool:
	return interior_drains.get(building, {}).has(_ifkey(cell))

func idrain_cells(building: String) -> Array:
	var out: Array = []
	for k in interior_drains.get(building, {}):
		var p: PackedStringArray = String(k).split(",")
		out.append(Vector2i(int(p[0]), int(p[1])))
	return out

## A drain may be added on epoxy floor that is orthogonally adjacent to the existing
## drain network (which always traces back to the seeded outlet). Keeps drains one
## connected system running straight / 90° / T / cross (grid geometry gives those).
func can_place_idrain(building: String, cell: Vector2i) -> bool:
	if not _in_room(building, cell) or is_idrain(building, cell):
		return false
	if not ifloor_is_epoxy(building, cell):
		return false
	for d in _DIRS4:
		if is_idrain(building, cell + d):
			return true
	return false

func place_idrain(building: String, cell: Vector2i) -> bool:
	if not can_place_idrain(building, cell):
		return false
	if not interior_drains.has(building):
		interior_drains[building] = {}
	interior_drains[building][_ifkey(cell)] = true
	changed.emit()
	return true

## Distance (px) from a world point to the nearest drain cell centre (big number if
## there are none). Cleaning uses this — closer to a drain = faster cleanup.
func nearest_idrain_dist(building: String, world_pos: Vector2) -> float:
	var best: float = 1.0e9
	for cell in idrain_cells(building):
		best = minf(best, world_pos.distance_to(ifloor_cell_rect(building, cell).get_center()))
	return best

## World position of the nearest drain cell centre (or `world_pos` if there are none).
## Cleaning hoses the mess toward this point.
func nearest_idrain_pos(building: String, world_pos: Vector2) -> Vector2:
	var best_pos: Vector2 = world_pos
	var best: float = 1.0e9
	for cell in idrain_cells(building):
		var c: Vector2 = ifloor_cell_rect(building, cell).get_center()
		var d: float = world_pos.distance_to(c)
		if d < best:
			best = d
			best_pos = c
	return best_pos

## Seed the brewery interior floor: brewhouse (west) half starts as finished epoxy
## (so the starting tanks are legal), plus the outlet trench drain from main.tscn.
func _seed_interior_floor() -> void:
	interior_floor = {"brewery": {}}
	interior_floor_color = {"brewery": {}}   # seed epoxy uses the default floor teal
	interior_floor_style = {"brewery": {}}   # seed finish = flake epoxy
	interior_drains = {"brewery": {}}
	for c in range(0, 11):        # cols 0..10 = the brewhouse (west) side
		for r in range(0, 12):
			interior_floor["brewery"]["%d,%d" % [c, r]] = "epoxy"
	for c in range(0, 9):         # the loaded trench drain (World/Brewery/TrenchDrain)
		interior_drains["brewery"]["%d,2" % c] = true

# ─── Cold-room doors (rule: never opens to the outside) ─────────────────────
# Doors are tracked per SIDE of the cold box (0=N,1=E,2=S,3=W). Whether a side is
# allowed to hold a door (i.e. faces brewery interior, not the outside wall) is
# decided by brewery_build, which knows the wall geometry, and passed in.

func has_cold_door_side(side: int) -> bool:
	return cold_door_sides.has(side)

func cold_door_count() -> int:
	return cold_door_sides.size()

## Toggle a door on a cold-box side. `allowed` is the caller's interior test.
## Refuses illegal sides and refuses to remove the last door (≥1 required).
func set_cold_door_side(side: int, on: bool, allowed: bool) -> bool:
	if on:
		if not allowed:
			return false
		cold_door_sides[side] = true
	else:
		if not cold_door_sides.has(side):
			return false
		if cold_door_sides.size() <= 1:
			return false   # a cold room must keep at least one door
		cold_door_sides.erase(side)
	changed.emit()
	return true

## Called by brewery_build after the cold box is reshaped: drop doors that now sit
## on an exterior side. `allowed_sides` is the set of sides still facing interior.
func prune_cold_doors(allowed_sides: Array) -> void:
	var stale: Array = []
	for side in cold_door_sides:
		if not (side in allowed_sides):
			stale.append(side)
	for side in stale:
		cold_door_sides.erase(side)
	if not stale.is_empty():
		changed.emit()

# ─── Seeding ────────────────────────────────────────────────────────────────
# Approximates the current main.tscn footprint so expansion has a sensible
# starting shape and adjacency. Exact pixel match isn't needed — the static core
# walls stay in the scene; the grid only needs the right cells claimed.
#   Brewery interior ≈ world x 0..1100, y 0..1200  → cols 0..10, rows 0..11
#   Taproom          ≈ world x 1100..2000          → cols 11..19
#   Cold storage     ≈ world x 1050..1350, y 60..260 → cols 10..13, rows 0..1

func _seed_default() -> void:
	_cells.clear()
	_core.clear()
	bays.clear()
	cold_rect = COLD_DEFAULT_RECT.duplicate()
	cold_units = 1
	# South door faces the brewery floor; east door opens into the staff corridor
	# behind the bar so kegs/cases can be grabbed straight from the taproom side.
	cold_door_sides = {1: true, 2: true}
	for col in range(0, 11):
		for row in range(0, 12):
			var c := Vector2i(col, row)
			_cells[c] = {"zone": Zone.BREWERY, "surface": Surface.EPOXY, "elev": 0, "drain": (row == 11)}
			_core[c] = true
	for col in range(11, 20):
		for row in range(0, 12):
			_cells[Vector2i(col, row)] = {"zone": Zone.TAPROOM, "surface": Surface.CONCRETE, "elev": 0, "drain": false}
	# Cold room overrides its cells (insulated sub-room inside the north wall).
	for col in range(10, 14):
		for row in range(0, 2):
			var cc := Vector2i(col, row)
			_cells[cc] = {"zone": Zone.COLD, "surface": Surface.COLD_FLOOR, "elev": 0, "drain": false}
			_core[cc] = true
	_seed_interior_floor()
	_seeded = true

# ─── Save / load ────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	# Serialise cells as "col,row" → [zone, surface, elev, drain] to keep JSON small.
	var packed: Dictionary = {}
	for c in _cells:
		var r: Dictionary = _cells[c]
		packed["%d,%d" % [c.x, c.y]] = [
			int(r["zone"]), int(r["surface"]), int(r["elev"]), bool(r["drain"]),
		]
	var core_keys: Array = []
	for c in _core:
		core_keys.append("%d,%d" % [c.x, c.y])
	return {
		"cells": packed,
		"core": core_keys,
		"bays": bays.duplicate(true),
		"pad_prepped": pad_prepped.keys(),
		"cold_rect": cold_rect.duplicate(),
		"cold_door_sides": cold_door_sides.keys(),
		"cold_layout_v": COLD_LAYOUT_V,
		"cold_units": cold_units,
		"room_squares": room_squares.duplicate(true),
		"heavy_prep": heavy_prep.keys(),
		"tank_roofs": tank_roofs.duplicate(true),
		"tank_farms": tank_farms.map(func(f): return [f.rect.position.x, f.rect.position.y, f.rect.size.x, f.rect.size.y, f.door.x, f.door.y]),
		"cellar_slots": CellarSlots.get_save_data(),
		"sour_moved_v": 1,
		"interior_floor": interior_floor.duplicate(true),
		"interior_floor_color": interior_floor_color.duplicate(true),
		"interior_floor_style": interior_floor_style.duplicate(true),
		"interior_drains": interior_drains.duplicate(true),
		"guide_active": guide_active,
		"guide_done": guide_done,
	}

## True when `cr` is one of the older untouched default cold-box rects.
func _is_old_default_cold(cr: Array) -> bool:
	for od in COLD_OLD_DEFAULTS:
		var same := true
		for i in range(4):
			if absf(float(cr[i]) - float(od[i])) > 0.5:
				same = false
				break
		if same:
			return true
	return false

func load_save_data(d: Dictionary) -> void:
	if d == null or d.is_empty():
		return
	_cells.clear()
	_core.clear()
	var packed: Dictionary = d.get("cells", {})
	for key in packed:
		var parts: PackedStringArray = String(key).split(",")
		if parts.size() != 2:
			continue
		var c := Vector2i(int(parts[0]), int(parts[1]))
		var v: Array = packed[key]
		_cells[c] = {
			"zone": int(v[0]), "surface": int(v[1]),
			"elev": int(v[2]), "drain": bool(v[3]),
		}
	for key in d.get("core", []):
		var p: PackedStringArray = String(key).split(",")
		if p.size() == 2:
			_core[Vector2i(int(p[0]), int(p[1]))] = true
	bays = _migrate_bay_keys(d.get("bays", {}).duplicate(true))
	room_squares = d.get("room_squares", {}).duplicate(true)
	heavy_prep.clear()
	for hk in d.get("heavy_prep", []):
		heavy_prep[String(hk)] = true
	tank_roofs = d.get("tank_roofs", {}).duplicate(true)
	tank_farms.clear()
	for f in d.get("tank_farms", []):
		tank_farms.append({"rect": Rect2(f[0], f[1], f[2], f[3]), "door": Vector2(f[4], f[5])})
	CellarSlots.load_save_data(d.get("cellar_slots", {}))
	# The sour warehouse moved 400 px north (user 11-30): its expansion squares go with it.
	if int(d.get("sour_moved_v", 0)) < 1 and room_squares.has("sour"):
		var moved := {}
		for k in room_squares["sour"]:
			var p: PackedStringArray = str(k).split(",")
			if p.size() == 2:
				moved["%d,%d" % [int(p[0]), int(p[1]) - SOUR_MOVE_CELLS]] = room_squares["sour"][k]
		room_squares["sour"] = moved
	# Interior floor/drains: seed the defaults for older saves that predate them.
	if d.has("interior_floor"):
		interior_floor = d.get("interior_floor", {}).duplicate(true)
		interior_floor_color = d.get("interior_floor_color", {}).duplicate(true)
		interior_floor_style = d.get("interior_floor_style", {}).duplicate(true)   # absent ⇒ all flake
		interior_drains = d.get("interior_drains", {}).duplicate(true)
	else:
		_seed_interior_floor()
	pad_prepped.clear()
	for bid in d.get("pad_prepped", []):
		pad_prepped[_migrate_key(String(bid))] = true
	var cr: Array = d.get("cold_rect", [])
	if cr.size() == 4:
		cold_rect = [float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3])]
	cold_door_sides.clear()
	for side in d.get("cold_door_sides", []):
		cold_door_sides[int(side)] = true
	# Pre-v2 saves: close the dead gap above the cold box (its north edge was never
	# extendable, so a top of 60 is always the old default) and add the east door
	# into the behind-the-bar corridor.
	# Older saves predate cooling units: give them what their room needs so an
	# already-extended room isn't suddenly under-cooled.
	cold_units = int(d.get("cold_units", -1))
	var layout_v: int = int(d.get("cold_layout_v", 1))
	if layout_v < 3 and _is_old_default_cold(cold_rect):
		cold_rect = COLD_DEFAULT_RECT.duplicate()
	if layout_v < 2:
		if absf(float(cold_rect[1]) - COLD_LEGACY_TOP) < 0.5:
			var gap: float = COLD_LEGACY_TOP - float(COLD_DEFAULT_RECT[1])
			cold_rect[1] = float(COLD_DEFAULT_RECT[1])
			cold_rect[3] = float(cold_rect[3]) + gap
		cold_door_sides[1] = true
	if cold_units < 1:
		cold_units = cold_units_needed()
	guide_active = bool(d.get("guide_active", false))
	guide_done = bool(d.get("guide_done", false))
	# Veteran save that already expanded → the first-build tutorial is moot.
	for bay_id in bays:
		if bay_usable(bay_id):
			guide_done = true
	_seeded = true
	changed.emit()
