extends Node
## PatioState (autoload) — the OUTDOOR TAPROOM (user 12-04): a fenced patio on the
## building's east side, reached through a second door in the tap wall.
##   • a shipping-container bar: taps on its front (normal taproom taps, saved in
##     FixtureMover.added_taps like any added tap), kegs kept cold at its open end
##   • its own glass storage + glass sink (same inventory as inside)
##   • picnic tables in the taproom style, umbrellas (shade) and heaters (heat)
##   • the drinking area = the patio floor (gravel / flagstone / pavers / deck) inside
##     the fence; everything outside the fence (lawn) + the staff strip is off limits.
##
## All positions are ROOM-LOCAL (World/Taproom is turned — TaproomView): the patio is
## "north" of the old back-bar wall, i.e. room y < 0 (world x > 2004).
##
## Weather decides which tables guests will use: nobody sits out in rain/snow, a COLD
## day needs a heater near the table, a HOT sunny day needs an umbrella.

signal changed

# ── layout (room-local px) ───────────────────────────────────────────────────
## Container bar (user 12-07): the taps come straight out of the container's front
## wall (kegs inside), a staff lane in front of them, then a bar top with stools and a
## serving mat — the indoor bar's exact geometry, 670 px further out (indoor tap wall
## y 70 → container front −600). Glass storage stands against the container's closed
## (west) end; a service gate east of the bar leads to its roll-up door.
const AREA := Rect2(1600, -890, 900, 782)          # the fenced patio (guests + staff yard)
const LAWN := Rect2(1322, -900, 1208, 792)         # visible ground around it (off limits)
const WALL_Y := -108.0                              # outer face of the tap wall
const DOOR_X0 := 2292.0                             # the patio door in the tap wall
const DOOR_X1 := 2388.0
const DOOR_IN := Vector2(2340, 150)                 # inside, in front of the door
const DOOR_OUT := Vector2(2340, -150)               # outside, in front of the door
## Walk-in REEFER container (user 12-08, replacing the 12-07 double-wide): ONE 20 ft-
## style box "that can hold 1x4 pallets with the player being able to walk in with
## pallets". A row of 4 pallet bays along the front (tap) wall, a walking aisle behind
## them, and the whole east (+x) end rolls open, so a pallet jack drives straight down
## the bay row. Each bay feeds the ONE tap in front of it; a pallet keeps its beer on
## that tap until every keg of that beer on it is empty (PatioKegBays). The reefer unit
## sits on the roof at the closed west end (seen from every view).
const CONTAINER_C := Vector2(2048, -684)            # container footprint centre
const CONTAINER_SIZE := Vector2(420, 168)           # 7.68 x 3.07 m
const CONTAINER_FRONT_Y := -600.0                   # its front wall = the tap wall
const CT_WALL := 8.0                                # wall thickness (px)
const INTERIOR := Rect2(1846, -760, 412, 152)       # inside the walls, door end open
const BAY_X0 := 1862.0                              # 4 bays, 96 px each (a 64x90 pallet + room)
const BAY_W := 96.0
const LANE := Vector2(-708, -608)                   # y range of the bay row (against the tap wall)
const AISLE := Vector2(-760, -708)                  # the walking aisle behind the bays
const BAYS := 4
## The reefer unit sits on the ROOF at the west (cold) end — art only, no floor space.
const OLD_CONTAINER_FRONT_Y := -440.0               # 12-06 layout (saved taps move over)
const OLD_TAP_DX := 160.0
const OLD_TAP_X0 := 1840.0                          # 12-07 #1 layout: 6 taps from here
const OLD2_TAP_X0 := 1823.0                         # 12-07 #2 double-wide: 8 taps 50 px apart
const OLD2_TAP_DX := 50.0
const OLD2_INTERIOR := Rect2(1798, -859, 440, 251)   # the double-wide's inside (layout_v 2)
const TAP_X0 := 1910.0                              # 4 taps, one in front of each bay
const TAP_DX := 96.0
const TAP_SLOTS := 4
const KEG_COOLER := INTERIOR                        # the whole inside stays cold
const LAYOUT_V := 3                                 # 3 = single reefer container (12-08)
## "To the patio" drop pad (user 12-07 #3), on the brewery side of the patio door: set
## a pallet of kegs down here and a picker asks which container bay it goes to.
const PATIO_DROP := Rect2(2180, 30, 100, 100)        # just up-wall of the door (forklift parks at 2230,220)
const SINK_POS := Vector2(2450, -548)               # staff yard, east of the service gate
const STORAGE_POS := Vector2(1621, -700)            # backed onto the west fence, facing the container end
const STORAGE_FACING := "east"
const BAR_C := Vector2(1965, -455)                  # bar counter centre (500 x 30, like inside)
const BAR_HALF := 250.0
const BAR_SEAT_Y := -427.0                          # stools (indoor 258 → same reach maths)
const BAR_SEAT_X0 := 1757.0                         # 8 stool spots, 60 px apart
const BAR_TOP_Y := -478.0                           # glasses stand here (indoor 207)
const STATION_SLOTS := 1                            # serving mat: 5 pints, eats the last stool
const STAFF := Rect2(1600, -890, 900, 420)          # staff floor: container, yard, lane behind the bar
const DIVIDER_Y := -455.0                           # low fence either side of the bar
const DIVIDER_GAP := Vector2(2215, 2400)            # service gate: bar end → container door (jack-wide)
const TABLE_SLOTS := [
	Vector2(1720, -290), Vector2(1930, -290), Vector2(2140, -290),
	Vector2(1720, -180), Vector2(1930, -180), Vector2(2140, -180),
]
const HEATER_SPOTS := [Vector2(1620, -235), Vector2(1825, -235), Vector2(2035, -235), Vector2(2245, -235)]
const HEATER_REACH := 175.0
## Picnic table seats around the table centre: 3 per bench, benches at +-34. The far
## bench sits at -48: a guest stands at their seat feet-first, so -48 = the far bench
## SEAT (0.45 m up = 14 px on screen) puts their legs behind the top, not on it.
const SEAT_OFFSETS := [Vector2(-33, -48), Vector2(0, -48), Vector2(33, -48),
		Vector2(-33, 34), Vector2(0, 34), Vector2(33, 34)]

# ── catalogue ────────────────────────────────────────────────────────────────
const FLOORS := {"gravel": "Gravel", "flagstone": "Flagstone", "pavers": "Patio Pavers", "deck": "Wood Deck"}
const FLOOR_ORDER := ["gravel", "flagstone", "pavers", "deck"]
const FLOOR_COST := {"gravel": 300.0, "flagstone": 1200.0, "pavers": 900.0, "deck": 1500.0}
const FENCES := {"split_rail": "Split Rail", "corten": "Corten Steel", "iron": "Wrought Iron",
		"slat": "Cedar Slat", "deco": "Deco Railing", "stave": "Barrel Stave", "picket": "White Picket"}
const FENCE_ORDER := ["split_rail", "corten", "iron", "slat", "deco", "stave", "picket"]
const FENCE_COST := 800.0
## Each taproom style's own fence (used until the player picks one).
const STYLE_FENCE := {"rustic": "split_rail", "industrial": "corten", "pub": "iron",
		"modern": "slat", "deco": "deco", "barrel": "stave"}
const TABLE_COST := 450.0          # or one crafted Outdoor Picnic Table from storage
const UMBRELLA_COST := 180.0
const HEATER_COST := 350.0

# ── weather thresholds ───────────────────────────────────────────────────────
const COLD_F := 55.0
const HOT_F := 82.0

# ── state ────────────────────────────────────────────────────────────────────
var floor_kind: String = "pavers"
var fence: String = ""              # "" = the taproom style's fence
var tables: Array = [true, true, false, false, false, false]
var umbrellas: Array = [false, false, false, false, false, false]
var heaters: Array = [false, false, false, false]
var taps_seeded: bool = false       # the two starter taps on the container
## Beer each container bay last fed its tap — a pallet keeps pouring THIS beer until
## every keg of it in the bay is empty, then moves on (PatioKegBays).
var bay_beer: Array = ["", "", "", ""]
## Backup pallets: bay_backup[x] = the bay whose tap the pallet parked in bay x backs up
## (-1 = none). When that tap's beer runs dry, the backup rolls in (PatioKegBays).
var bay_backup: Array = [-1, -1, -1, -1]
## Saved layout version; < LAYOUT_V means kegs + pallets in the old container get
## moved into the new one on the first tick (PatioKegBays._migrate_layout).
var layout_v: int = LAYOUT_V


# ── the outside map (user 12-08: "the outside view needs to show the tables and
# storage container") ─────────────────────────────────────────────────────────────
func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)

func _on_node_added(n: Node) -> void:
	if n.get_parent() == get_tree().root and String(n.scene_file_path) == "res://scenes/outside.tscn":
		PatioArea.ensure_outside.call_deferred(n)

func fence_style() -> String:
	if fence != "" and FENCES.has(fence):
		return fence
	var gm := get_node_or_null("/root/GameManager")
	var st: String = str(gm.bar_style) if gm else "rustic"
	return str(STYLE_FENCE.get(st, "split_rail"))

func bar_style() -> String:
	var gm := get_node_or_null("/root/GameManager")
	return str(gm.bar_style) if gm else "rustic"

func is_patio_point(room_p: Vector2) -> bool:
	return room_p.y < WALL_Y + 4.0 and LAWN.has_point(room_p)

func table_count() -> int:
	return tables.count(true)

func set_floor(kind: String) -> void:
	if FLOORS.has(kind):
		floor_kind = kind
		changed.emit()

func set_fence(kind: String) -> void:
	if FENCES.has(kind):
		fence = kind
		changed.emit()

## Next empty table slot, or -1.
func free_table_slot() -> int:
	return tables.find(false)

func add_table(slot: int) -> void:
	if slot >= 0 and slot < tables.size():
		tables[slot] = true
		changed.emit()

func set_umbrella(slot: int, on: bool) -> void:
	if slot >= 0 and slot < umbrellas.size():
		umbrellas[slot] = on
		changed.emit()

func set_heater(spot: int, on: bool) -> void:
	if spot >= 0 and spot < heaters.size():
		heaters[spot] = on
		changed.emit()

# ── weather ──────────────────────────────────────────────────────────────────
func _wm() -> Node:
	return get_node_or_null("/root/WeatherManager")

func air_temp_f() -> float:
	var wm := _wm()
	return float(wm.current_air_temp_f()) if wm and wm.has_method("current_air_temp_f") else 65.0

func is_wet() -> bool:
	var wm := _wm()
	if wm == null:
		return false
	var c: int = int(wm.condition)
	return c == wm.Condition.RAINY or c == wm.Condition.SNOW

func is_cold() -> bool:
	return air_temp_f() < COLD_F

func is_hot() -> bool:
	var wm := _wm()
	var sunny: bool = wm == null or int(wm.condition) == wm.Condition.CLEAR or int(wm.condition) == wm.Condition.HOT \
			or int(wm.condition) == wm.Condition.DROUGHT
	return sunny and air_temp_f() >= HOT_F

## ── the container bar ──
func bar_right() -> float:
	return BAR_C.x + BAR_HALF

func station_x0() -> float:
	return bar_right() - 60.0 * STATION_SLOTS

## Stool x's (room-local) the serving mat leaves open.
func bar_seat_xs() -> Array:
	var out: Array = []
	for k in 8:
		var x: float = BAR_SEAT_X0 + 60.0 * k
		if x < station_x0():
			out.append(x)
	return out

## A tap at this room-local spot sits in the container's front wall.
func is_container_tap(p: Vector2) -> bool:
	return absf(p.y - CONTAINER_FRONT_Y) < 2.0 \
			and absf(p.x - CONTAINER_C.x) <= CONTAINER_SIZE.x * 0.5

## ── the walk-in keg container ──
func container_rect() -> Rect2:
	return Rect2(CONTAINER_C - CONTAINER_SIZE * 0.5, CONTAINER_SIZE)

## Bay k (0..3) feeds the k-th tap from the west (the tap right in front of it).
func bay_rect(k: int) -> Rect2:
	return Rect2(BAY_X0 + BAY_W * k, LANE.x, BAY_W, LANE.y - LANE.x)

func bay_tap_pos(k: int) -> Vector2:
	return Vector2(TAP_X0 + TAP_DX * k, CONTAINER_FRONT_Y)

## Which bay a room-local point is in, or -1.
func bay_at(p: Vector2) -> int:
	for k in BAYS:
		if bay_rect(k).has_point(p):
			return k
	return -1

## The tap at this room-local spot on the container front → its bay, or -1.
func bay_for_tap(p: Vector2) -> int:
	if not is_container_tap(p):
		return -1
	var k := int(round((p.x - TAP_X0) / TAP_DX))
	return k if k >= 0 and k < BAYS and absf(p.x - (TAP_X0 + TAP_DX * k)) < 6.0 else -1

func in_container(p: Vector2) -> bool:
	return INTERIOR.has_point(p)

## A WORLD point inside the container (kegs ask before snapping to a tap).
func world_in_container(gp: Vector2) -> bool:
	var room := _room()
	return room != null and in_container(room.to_local(gp))

func _room() -> Node2D:
	var sc := get_tree().current_scene if get_tree() else null
	return sc.get_node_or_null("World/Taproom") as Node2D if sc else null

func point_heated(p: Vector2) -> bool:
	for i in heaters.size():
		if heaters[i] and (HEATER_SPOTS[i] as Vector2).distance_to(p) <= HEATER_REACH:
			return true
	return false

## "" when guests will sit at the container bar today. The awning shades it, so only
## rain/snow and (without a heater in reach of that stool) the cold keep them off.
func bar_block_reason(seat: Vector2) -> String:
	if is_wet():
		return "too wet out"
	if is_cold() and not point_heated(seat):
		return "too cold — needs a heater"
	return ""

func table_heated(slot: int) -> bool:
	if slot < 0 or slot >= TABLE_SLOTS.size():
		return false
	var c: Vector2 = TABLE_SLOTS[slot]
	for i in heaters.size():
		if heaters[i] and (HEATER_SPOTS[i] as Vector2).distance_to(c) <= HEATER_REACH:
			return true
	return false

## "" when guests will sit at this patio table today, else why not.
func table_block_reason(slot: int) -> String:
	if slot < 0 or slot >= tables.size() or not tables[slot]:
		return "no table"
	if is_wet():
		return "too wet out"
	if is_cold() and not table_heated(slot):
		return "too cold — needs a heater"
	if is_hot() and not umbrellas[slot]:
		return "too sunny — needs an umbrella"
	return ""

func table_usable(slot: int) -> bool:
	return table_block_reason(slot) == ""

func usable_table_count() -> int:
	var n := 0
	for i in tables.size():
		if table_usable(i):
			n += 1
	return n

## One-line status for the computer / signs.
func weather_line() -> String:
	var t := air_temp_f()
	if is_wet():
		return "%d°F and wet — nobody will sit outside today." % int(t)
	if is_cold():
		return "%d°F — cold. Only tables next to a heater get used." % int(t)
	if is_hot():
		return "%d°F and sunny — only shaded tables (umbrella) get used." % int(t)
	return "%d°F — nice patio weather." % int(t)

# ── save ─────────────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {"floor": floor_kind, "fence": fence, "tables": tables.duplicate(),
			"umbrellas": umbrellas.duplicate(), "heaters": heaters.duplicate(), "taps_seeded": taps_seeded, "bay_beer": bay_beer.duplicate(), "bay_backup": bay_backup.duplicate(), "layout_v": layout_v}

func load_save_data(data: Dictionary) -> void:
	floor_kind = str(data.get("floor", "pavers"))
	if not FLOORS.has(floor_kind):
		floor_kind = "pavers"
	fence = str(data.get("fence", ""))
	tables = _bools(data.get("tables", null), [true, true, false, false, false, false])
	umbrellas = _bools(data.get("umbrellas", null), [false, false, false, false, false, false])
	heaters = _bools(data.get("heaters", null), [false, false, false, false])
	taps_seeded = bool(data.get("taps_seeded", false))
	layout_v = int(data.get("layout_v", 2))
	bay_beer = ["", "", "", ""]
	bay_backup = [-1, -1, -1, -1]
	if layout_v < LAYOUT_V:
		changed.emit()      # old double-wide: bays mean something else — PatioKegBays re-sorts
		return
	var bb = data.get("bay_beer", null)
	if bb is Array:
		for i in mini((bb as Array).size(), BAYS):
			bay_beer[i] = str(bb[i])
	var bk = data.get("bay_backup", null)
	if bk is Array:
		for i in mini((bk as Array).size(), BAYS):
			bay_backup[i] = int(bk[i])
	changed.emit()

func _bools(v, def: Array) -> Array:
	var out := def.duplicate()
	if v is Array:
		for i in mini((v as Array).size(), out.size()):
			out[i] = bool(v[i])
	return out
