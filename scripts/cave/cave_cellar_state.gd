# cave_cellar_state.gd — Autoload "CaveCellarState" (class_name CaveAging).
#
# Barrel aging in the CAVE (user 11-23). Same engine as the brewery racks
# (BarrelPallet): oak comes from the wood BREATHING — every swing in temperature
# pushes spirit into the staves and pulls it back out with the oak. A cave sits
# near 55°F all year, so deep in the rock a barrel barely breathes: SLOW, SMOOTH,
# the most repeatable aging there is. The honey spots come from MOVING AIR, and
# because the player digs the cave, the player builds them:
#   • OPENINGS let the weather in — the entrance, the back exit (once the spring
#     is found) and any CHIMNEY you build. It fades with TUNNEL distance (the dug
#     path, not a straight line), so a twisty tunnel shelters barrels.
#   • DRAFTS — with two openings open, air flows between them; racks on that
#     corridor swing hard. A DOOR on an opening (wood bench oak) shuts it.
#   • CHIMNEY — a pipe from a cave cell straight up to the forest floor: air
#     circulates (stack effect). Its cap sticks out of the ground in the forest;
#     near a trail or a worn track someone notices it (suspicion every day).
#   • DEPTH — the top rows feel the seasons, deep rows stay steady.
#   • ROOM SIZE — a tiny pocket with a couple of barrels swings; a big packed
#     chamber buffers itself.
#   • DAMP vs DRY — near the spring / deep down it's damp: proof drifts DOWN,
#     little lost to the angels, but MOLD grows on the barrel heads (wipe them).
#     High in a draft it's dry: proof creeps UP and the angels take more.
# Racks: up to RACK_BARRELS per hollow cell. A barrel = a crafted Wooden Barrel,
# charred (charred wood) and filled with BARREL_JARS jars of a spirit. Empty it
# for "Barrel-aged …" jars (better star, more per jar; fewer jars to the angels).
# An emptied barrel waits by the cellar door and remembers what it held (BarrelWood).
# Sample with the nail any time (a little time; tells you oak, proof, loss, mold).
class_name CaveAging
extends Node

signal changed

const RACK_BARRELS := 4
const BARREL_JARS := 20
const CHAR_WOOD := 2                  # charred wood to char a fresh barrel
## Everything off the still ages in oak EXCEPT the clear spirits made to be clear.
const NOT_AGEABLE := ["vodka", "gin"]
const MIN_FILL_JARS := 5               # a barrel needs at least this many jars…
## (a part-filled barrel has headspace: oaks a little faster, loses more to the angels)
const HEADSPACE_OAK_MULT := 0.3
# swing model
const BASE_EXPOSURE := 0.03           # deep in solid rock
const OPENING_EXPOSURE := 0.55        # right at an open opening…
const OPENING_FALLOFF := 6.0          # …fading every tunnel step (e^-d/6)
const DRAFT_EXPOSURE := 0.35          # on the corridor air takes between two openings
const DRAFT_SLACK := 2                # cells off the shortest route that still feel it
const SHALLOW_EXPOSURE := 0.08        # top rows (seasons reach down)
const SHALLOW_ROWS := 2               # the upper floors (the mountain top) feel the seasons
const STILL_CAVE_SWING_F := 0.3       # °F a day even a sealed chamber cycles
const OAK_SCALE_F := 400.0            # same scale as the brewery racks
const HARSH_PER_DAY_F := 3.0          # felt swing per day above this = plank-juice risk
const POCKET_RADIUS := 2
# damp / dry
const DAMP_ROW := 22                  # Floor 21 down (the Flooded Galleries and below) is damp
const SPRING_DAMP_CELLS := 4
const PROOF_DRIFT_PER_30 := 1.5       # proof points / 30 days (damp down, dry up)
const ANGEL_PER_30 := {"damp": 0.008, "normal": 0.015, "dry": 0.03}
const SOAK_SHARE := 0.03              # a fresh barrel drinks this much in its first SOAK_DAYS
const SOAK_DAYS := 14
const SWING_ANGEL_MULT := 1.0         # full swing exposure doubles the breathing
const HEADSPACE_ANGEL_MULT := 1.0     # an empty-ish barrel loses up to 2×
const MOLD_DAYS := 14                 # damp + unwiped this long → musty
# chimneys + doors
const CHIMNEY_PIPE_PER_ROW := 2
const CHIMNEY_MINUTES := 120.0
const DOOR_OAK := 4
const CHIMNEY_SPOT_RADIUS := 260.0
const CHIMNEY_SUSPICION := 2.0
## Cave (col, depth) → forest floor above it: the cave runs under the woods
## round the still; the back exit comes up beside it at col 11, depth 0.
const SURFACE_ORIGIN := Vector2(1650.0, 5250.0)   # = Moonshine.STILL_POS
const SURFACE_PER_COL := 110.0
const SURFACE_PER_DEPTH := -110.0                  # deeper into the hill = further north

var racks: Dictionary = {}       # "c,r,d" → [barrel, …]
var chimneys: Dictionary = {}    # "c,r,d" → true
var beer_racks: Dictionary = {}  # "c,r,d" → [beer barrel] (BeerBarrels)
var beer_waiting: Array = []     # beer barrels by the cellar door, not on a rack
var used_barrels: Array = []     # empty ones that held something: BarrelWood + size_gal
var brew_racks: Dictionary = {}  # barrel racks on the brewery floor (BeerRack): id → {x, y, exposure, humidity}
var doors: Dictionary = {}       # opening id ("entrance" | "back_exit") → {"closed": bool}
var vat: Dictionary = {}         # the Blending Vat: {} = not built, else {"parts": [SpiritBlend part, …]}

var _dist_cache: Dictionary = {} # opening id → {Vector3i: steps}
var _cache_dirty := true

func _cs():
	return get_node_or_null("/root/CaveState")

func _ready() -> void:
	var cs = _cs()
	if cs and cs.has_signal("cell_changed"):
		cs.cell_changed.connect(func(_c, _r, _d): _cache_dirty = true)

static func key(c: Vector3i) -> String:
	return "%d,%d,%d" % [c.x, c.y, c.z]

static func unkey(k: String) -> Vector3i:
	var p := k.split(",")
	return Vector3i(int(p[0]), int(p[1]), int(p[2]))

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0

func _spend(m: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(m)

## The OG's pantry racks live at VIRTUAL cells outside the cave grid (user
## 11-26): pantry tile (x, y) → (PANTRY_X0 - x, 2..4, y). The room counts as
## 3 rows tall, as wide as its dug-out floor — a big pantry is a big, steady
## chamber. Air only gets in through the OG's hatch (PantryState.HATCH_TILE).
const PANTRY_X0 := -100
const PANTRY_HATCH_EXPOSURE := 0.2

static func is_pantry_cell(c: Vector3i) -> bool:
	return c.x <= PANTRY_X0 and c.x > BREWERY_X0

## The racks on the brewery floor (BeerRack) are virtual cells too: one per barrel.
const BREWERY_X0 := -1000

static func is_brewery_cell(c: Vector3i) -> bool:
	return c.x <= BREWERY_X0

static func brewery_cell(rack_id: int, slot: int) -> Vector3i:
	return Vector3i(BREWERY_X0 - rack_id, 0, slot)

func _brew_rack(c: Vector3i) -> Dictionary:
	return brew_racks.get(str(BREWERY_X0 - c.x), {})

static func pantry_cell_for(t: Vector2i) -> Vector3i:
	return Vector3i(PANTRY_X0 - t.x, 3, t.y)

func _pantry_hollow(c: Vector3i) -> bool:
	var p = get_node_or_null("/root/PantryState")
	return p != null and c.y >= 2 and c.y <= 4 and p.is_open(Vector2i(PANTRY_X0 - c.x, c.z))

func _hollow(c: Vector3i) -> bool:
	if is_pantry_cell(c):
		return _pantry_hollow(c)
	var cs = _cs()
	return cs != null and c.x >= 0 and c.y >= 0 and c.z >= 0 and c.x < CaveState.COLS and c.y < CaveState.ROWS \
			and c.z < CaveState.DEPTH and cs.is_hollow(c.x, c.y, c.z)

# ── Openings ─────────────────────────────────────────────────────────────────

## Every opening to the outside: id → its cave cells.
func openings() -> Dictionary:
	var out := {}
	var cs = _cs()
	out["entrance"] = cs.entrance_pocket_cells() if cs else []
	if cs and cs.has_method("spring_found") and cs.spring_found():
		out["back_exit"] = [CaveState.BACK_EXIT_CELL]
	for k in chimneys:
		out["chimney:" + str(k)] = [unkey(str(k))]
	return out

func is_open(id: String) -> bool:
	return not bool((doors.get(id, {}) as Dictionary).get("closed", false))

func open_openings() -> Array:
	var out: Array = []
	for id in openings():
		if is_open(str(id)):
			out.append(str(id))
	return out

## Tunnel distance (steps through hollow cells, 6-way) from an opening.
func _dist_from(id: String) -> Dictionary:
	if _cache_dirty:
		_dist_cache.clear()
		_cache_dirty = false
	if _dist_cache.has(id):
		return _dist_cache[id]
	var dist := {}
	var q: Array = []
	for c in openings().get(id, []):
		if _hollow(c) or id.begins_with("chimney:"):
			dist[c] = 0
			q.append(c)
	var i := 0
	while i < q.size():
		var c: Vector3i = q[i]
		i += 1
		if int(dist[c]) >= 60:
			continue
		for o in CaveState.NEIGHBOR_OFFSETS:
			var n: Vector3i = c + o
			if not dist.has(n) and _hollow(n):
				dist[n] = int(dist[c]) + 1
				q.append(n)
	_dist_cache[id] = dist
	return dist

func invalidate() -> void:
	_cache_dirty = true

# ── Conditions at a cell ─────────────────────────────────────────────────────

## On the corridor the air takes between two open openings?
func in_draft(c: Vector3i) -> bool:
	var open := open_openings()
	for a in open.size():
		for b in range(a + 1, open.size()):
			var da: Dictionary = _dist_from(open[a])
			var db: Dictionary = _dist_from(open[b])
			if not da.has(c) or not db.has(c):
				continue
			var best := INF
			for oc in openings()[open[b]]:
				if da.has(oc):
					best = minf(best, float(da[oc]))
			if best < INF and float(da[c]) + float(db[c]) <= best + DRAFT_SLACK:
				return true
	return false

## Hollow cells round `c` (how big the pocket is).
func pocket_size(c: Vector3i) -> int:
	var n := 0
	for dx in range(-POCKET_RADIUS, POCKET_RADIUS + 1):
		for dy in range(-POCKET_RADIUS, POCKET_RADIUS + 1):
			for dz in range(-POCKET_RADIUS, POCKET_RADIUS + 1):
				if _hollow(c + Vector3i(dx, dy, dz)):
					n += 1
	return n

func barrels_near(c: Vector3i) -> int:
	var n := 0
	for k in racks:
		var rc := unkey(str(k))
		if absi(rc.x - c.x) <= POCKET_RADIUS and absi(rc.y - c.y) <= POCKET_RADIUS and absi(rc.z - c.z) <= POCKET_RADIUS:
			n += (racks[k] as Array).size()
	for k in beer_racks:
		var bc := unkey(str(k))
		if absi(bc.x - c.x) <= POCKET_RADIUS and absi(bc.y - c.y) <= POCKET_RADIUS and absi(bc.z - c.z) <= POCKET_RADIUS:
			n += (beer_racks[k] as Array).size()
	return n

## Share of the outdoor temperature swing a barrel at `c` feels.
func swing_exposure(c: Vector3i) -> float:
	if is_brewery_cell(c):
		return float(_brew_rack(c).get("exposure", 0.0))
	if is_pantry_cell(c):
		var t := Vector2i(PANTRY_X0 - c.x, c.z)
		var hd: float = float(absi(t.x - Pantry.HATCH_TILE.x) + absi(t.y - Pantry.HATCH_TILE.y))
		var sp := BASE_EXPOSURE + PANTRY_HATCH_EXPOSURE * exp(-hd / OPENING_FALLOFF)
		var pk := pocket_size(c)
		var sm := 1.3 if pk < 10 else (0.8 if pk > 50 else 1.0)
		return sp * sm / (1.0 + 0.06 * float(maxi(0, barrels_near(c) - 1)))
	var s := BASE_EXPOSURE
	for id in open_openings():
		var d: Dictionary = _dist_from(id)
		if d.has(c):
			s += OPENING_EXPOSURE * exp(-float(d[c]) / OPENING_FALLOFF)
	if in_draft(c):
		s += DRAFT_EXPOSURE
	if c.y < SHALLOW_ROWS:
		s += SHALLOW_EXPOSURE
	var pocket := pocket_size(c)
	var size_mult := 1.3 if pocket < 10 else (0.8 if pocket > 50 else 1.0)
	var mass_mult := 1.0 / (1.0 + 0.06 * float(maxi(0, barrels_near(c) - 1)))
	return s * size_mult * mass_mult

## "damp" | "normal" | "dry"
func humidity(c: Vector3i) -> String:
	if is_brewery_cell(c):
		return str(_brew_rack(c).get("humidity", "normal"))
	var sp: Vector3i = CaveState.SPRING_CELL
	var near_spring := absi(c.x - sp.x) + absi(c.y - sp.y) + absi(c.z - sp.z) <= SPRING_DAMP_CELLS
	var in_cellar_room: bool = c.y == CaveState.ENTRY_ROW and CaveState.CELLAR_ROOM.has_point(Vector2i(c.x, c.z))
	if near_spring or in_cellar_room or c.y >= DAMP_ROW:   # the cellar room is a cold, damp chamber
		return "damp"
	if in_draft(c) and c.y < SHALLOW_ROWS + 2:
		return "dry"
	return "normal"

func conditions(c: Vector3i) -> Dictionary:
	var ex := swing_exposure(c)
	var word := "very steady" if ex < 0.1 else ("steady" if ex < 0.25 else ("lively" if ex < 0.5 else "wild swings"))
	return {"exposure": ex, "word": word, "draft": in_draft(c), "humidity": humidity(c), "pocket": pocket_size(c)}

# ── Racks + barrels ──────────────────────────────────────────────────────────

static func ageable(style: String) -> bool:
	return not style.begins_with("aged_") and not (style in NOT_AGEABLE) and Moonshine.STYLES.has(style)

func rack(c: Vector3i) -> Array:
	return racks.get(key(c), [])

func _fi():
	return get_node_or_null("/root/FloorInventory")

# ── Barrel sizes (user 11-30) ───────────────────────────────────────────────
# A small cask has much more wood per gallon than a full barrel, so it ages
# FASTER — and breathes more, so the angels take more. (oak + angels scale by
# (5 / gal)^⅓ against the small cask the cellar was tuned on.) A rack has
# RACK_SLOTS; bigger barrels take more of it.
const SIZES := {
	5:  {"item": "cask_5",        "name": "5-gal small cask",      "slots": 1, "char": 1},
	15: {"item": "cask_15",       "name": "15-gal quarter barrel", "slots": 2, "char": 1},
	53: {"item": "wooden_barrel", "name": "53-gal barrel",         "slots": 4, "char": 2},
}
const SIZE_ORDER := [5, 15, 53]
const RACK_SLOTS := 4
const LEGACY_SIZE := 5                    # barrels racked before sizes (20 jars) were small casks
const MIN_FILL_SHARE := 0.25              # at least a quarter full (and MIN_FILL_JARS)

static func capacity_quarts(size: int) -> int:
	return size * 4

static func size_name(size: int) -> String:
	return str((SIZES.get(size, SIZES[5]) as Dictionary).name)

## Oak pull + angels vs the 5-gal small cask: more wood per gallon in a small one.
static func size_mult(size: int) -> float:
	return pow(5.0 / float(maxi(size, 1)), 1.0 / 3.0)

static func min_fill_quarts(size: int) -> int:
	return maxi(MIN_FILL_JARS, int(ceil(capacity_quarts(size) * MIN_FILL_SHARE)))

static func barrel_size(b: Dictionary) -> int:
	return int(b.get("size_gal", LEGACY_SIZE))

func slots_used(c: Vector3i) -> int:
	var n: int = (beer_racks.get(key(c), []) as Array).size() * int(SIZES[BeerBarrels.SIZE].slots)
	for b in rack(c):
		n += int((SIZES.get(barrel_size(b), SIZES[5]) as Dictionary).slots)
	return n

func slots_free(c: Vector3i) -> int:
	return RACK_SLOTS - slots_used(c)

## Every empty barrel of a size, new and used.
func barrels_on_hand(size: int = 53) -> int:
	return new_barrels(size) + used_barrels.filter(func(u): return int(u.size_gal) == size).size()

func new_barrels(size: int = 53) -> int:
	var it: String = str((SIZES.get(size, SIZES[53]) as Dictionary).item)
	var fi = _fi()
	var n := int(fi.in_storage(it)) if fi and fi.has_method("in_storage") else 0
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci:
		n += int(ci.get_count(it))
	return n

## The empty barrels to choose from, the same ones together: [{ size_gal, used (-1 = new, else its place
## in used_barrels), wood, n }].
func barrel_choices() -> Array:
	var out: Array = []
	for sz in SIZE_ORDER:
		if new_barrels(sz) > 0:
			out.append({"size_gal": sz, "used": -1, "wood": {}, "n": new_barrels(sz)})
	for i in used_barrels.size():
		var u: Dictionary = used_barrels[i]
		var alike := out.filter(func(o): return int(o.used) >= 0 and BarrelWood.same(o.wood, u))
		if alike.is_empty():
			out.append({"size_gal": int(u.size_gal), "used": i, "wood": u, "n": 1})
		else:
			alike[0].n += 1
	return out

func _keep_used(size: int, wood: Dictionary) -> void:
	wood["size_gal"] = size
	used_barrels.append(wood)

func _take_barrel(size: int = 53) -> bool:
	var it: String = str((SIZES.get(size, SIZES[53]) as Dictionary).item)
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci and int(ci.get_count(it)) > 0:
		return ci.remove(it, 1)
	var fi = _fi()
	if fi and fi.has_method("in_storage") and int(fi.in_storage(it)) > 0:
		fi.counts[it]["storage"] = int(fi.counts[it]["storage"]) - 1
		fi.changed.emit()
		return true
	return false

## Jars of `style` on hand, best star first: [[star, n], …]
func jar_lots(style: String) -> Array:
	var out: Array = []
	var ms = get_node_or_null("/root/MoonshineState")
	if ms == null:
		return out
	for s in range(5, 0, -1):
		var n: int = int(ms.jars_of(style, s))
		if n > 0:
			out.append([s, n])
	return out

func jars_of_style(style: String) -> int:
	var t := 0
	for l in jar_lots(style):
		t += int(l[1])
	return t

## What filling a barrel with up to `want` jars of `style` takes (star = -1:
## any star, best jars first; else only that star). The barrel's star is the
## blend's average, rounded DOWN — one bad jar drags a barrel. Returns
## {n, star, take: [[star, n], …]}.
func fill_plan(style: String, star: int = -1, want: int = -1, size: int = LEGACY_SIZE) -> Dictionary:
	var cap := capacity_quarts(size)
	var limit := cap if want < 0 else mini(want, cap)
	var left := limit
	var take: Array = []
	var pts := 0
	for l in jar_lots(style):
		if left <= 0:
			break
		if star > 0 and int(l[0]) != star:
			continue
		var n: int = mini(int(l[1]), left)
		take.append([int(l[0]), n])
		pts += int(l[0]) * n
		left -= n
	var got := limit - left
	return {"n": got, "star": (pts / got) if got > 0 else 0, "take": take, "capacity": cap}

func fill_block_reason(c: Vector3i, style: String, star: int = -1, want: int = -1, size: int = LEGACY_SIZE, used: int = -1) -> String:
	if not _hollow(c):
		return "Stand in the open cave to set a rack."
	if not SIZES.has(size):
		return "No such barrel."
	var cs = get_node_or_null("/root/CaveState")
	if cs and cs.has_method("barrels_reach_row") and not cs.barrels_reach_row(c.y):
		return "You can't haul a barrel up the ladder — the OG's lift needs a barrel cage first."
	if int(SIZES[size].slots) > slots_free(c):
		return "No room on this rack for a %s (%d of %d spaces free)." % [size_name(size), slots_free(c), RACK_SLOTS]
	if not ageable(style):
		return "%s doesn't go in a barrel." % Moonshine.style_name(style)
	if int(fill_plan(style, star, want, size).n) < min_fill_quarts(size):
		return "A %s needs at least %d quarts (%.1f gal); it holds %d." % [size_name(size), min_fill_quarts(size),
				float(min_fill_quarts(size)) * Moonshine.QUART_GAL, capacity_quarts(size)]
	if used >= 0:
		return "" if used < used_barrels.size() and int(used_barrels[used].size_gal) == size else "No such barrel."
	if new_barrels(size) <= 0:
		return "You need a %s (wood bench)." % size_name(size)
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci == null or int(ci.get_count("charred_wood")) < int(SIZES[size].char):
		return "Charring a fresh %s takes %d charred wood." % [size_name(size), int(SIZES[size].char)]
	return ""

## Char a fresh barrel of `size` gal (or take `used`, its place in used_barrels, as it is), pour up to `want` quarts of `style` into it
## (best first, or only `star`; -1 = fill it) and rack it here. A part-filled
## barrel has HEADSPACE: more air on the spirit → it oaks a bit faster and the
## angels take more.
func fill_barrel(c: Vector3i, style: String, star: int = -1, want: int = -1, size: int = LEGACY_SIZE, used: int = -1) -> String:
	var why := fill_block_reason(c, style, star, want, size, used)
	if why != "":
		return why
	var plan := fill_plan(style, star, want, size)
	var wood := {}
	if used >= 0:
		wood = used_barrels.pop_at(used)
	else:
		_take_barrel(size)
		get_node_or_null("/root/CraftingInventory").remove("charred_wood", int(SIZES[size].char))
	var ms = get_node("/root/MoonshineState")
	var flavor := SpiritFlavor.mix((plan.take as Array).map(func(t): return {"flavor": ms.jar_flavor(style, int(t[0])), "quarts": t[1]}))
	for t in plan.take:
		ms.jars[Moonshine.jar_key(style, int(t[0]))] = ms.jars_of(style, int(t[0])) - int(t[1])
		if ms.jars_of(style, int(t[0])) <= 0:
			ms.jars.erase(Moonshine.jar_key(style, int(t[0])))
	ms.changed.emit()
	var r: Array = rack(c)
	r.append({"style": style, "star": int(plan.star), "jars": int(plan.n), "flavor": flavor, "size_gal": size, "start_day": _today(), "proof": 120.0,
			"last_wiped": _today(), "samples": 0, "wood": wood})
	racks[key(c)] = r
	_spend(20.0)
	changed.emit()
	return ""

# ── The angels' share (user 11-27) ──────────────────────────────────────────
# Spirit soaks into the wood and breathes out through it as vapour.
#   • SOAK: a fresh charred barrel DRINKS first — SOAK_SHARE over the first
#     SOAK_DAYS days, whatever the cellar (a used one already has).
#   • then a steady loss per 30 days by the air: damp cave ANGEL_PER_30.damp
#     (slow; proof drifts down), normal, dry draft (fast; proof creeps up).
#   • WIND: every bit of swing exposure (openings, drafts, chimneys) breathes
#     the barrel harder — up to +SWING_ANGEL_MULT× at full exposure.
#   • HEADSPACE: a part-filled barrel loses more (more air over the spirit).
# Game time is compressed (a whiskey's ready in months, not years), so the
# rates are a real cellar's few-%-a-year squeezed to match.
static func angels_per_30(hum: String, exposure: float, fill: float, size: int = LEGACY_SIZE) -> float:
	var rate: float = float(ANGEL_PER_30.get(hum, 0.02)) * (1.0 + SWING_ANGEL_MULT * clampf(exposure, 0.0, 1.0))
	rate *= 1.0 + HEADSPACE_ANGEL_MULT * (1.0 - clampf(fill, 0.0, 1.0))
	return rate * size_mult(size)

static func angels_share(days: int, hum: String, exposure: float, fill: float, size: int = LEGACY_SIZE, soaked: bool = false) -> float:
	var soak: float = 0.0 if soaked else SOAK_SHARE * size_mult(size) * clampf(float(days) / float(SOAK_DAYS), 0.0, 1.0)
	var steady_days: float = maxf(float(days - SOAK_DAYS), 0.0)
	return clampf(soak + angels_per_30(hum, exposure, fill, size) * steady_days / 30.0, 0.0, 0.6)

## Outdoor °F of day-to-day swing since `start` (same calendar replay as the brewery).
func _outdoor_swing(start: int) -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	var today := _today()
	if wm == null or not wm.has_method("air_temp_on_day") or today <= start:
		return 0.0
	var out := 0.0
	var prev: float = wm.air_temp_on_day(start)
	for d in range(start + 1, today + 1):
		var t: float = wm.air_temp_on_day(d)
		out += absf(t - prev)
		prev = t
	return out

## Everything about one barrel right now (the nail sample reads this).
func barrel_state(c: Vector3i, i: int) -> Dictionary:
	var b: Dictionary = rack(c)[i]
	var days := maxi(0, _today() - int(b.start_day))
	var size := barrel_size(b)
	var fill: float = clampf(float(b.jars) / float(capacity_quarts(size)), 0.0, 1.0)
	var exposure := swing_exposure(c)
	var wood: Dictionary = b.get("wood", {})
	var felt := (_outdoor_swing(int(b.start_day)) * exposure + STILL_CAVE_SWING_F * days) * (1.0 + HEADSPACE_OAK_MULT * (1.0 - fill)) * size_mult(size) * BarrelWood.oak_speed(wood)
	var extraction := 1.0 - exp(-felt / OAK_SCALE_F)
	var harsh := days > 0 and felt / float(days) > HARSH_PER_DAY_F and extraction > 0.85
	var hum := humidity(c)
	var drift := PROOF_DRIFT_PER_30 * float(days) / 30.0 * (-1.0 if hum == "damp" else (1.0 if hum == "dry" else 0.0))
	var lost: float = angels_share(days, hum, exposure, fill, size, BarrelWood.fills(wood) > 0)
	var musty: bool = hum == "damp" and _today() - int(b.get("last_wiped", b.start_day)) > MOLD_DAYS
	var kept: int = int(floor(float(b.jars) * (1.0 - lost)))
	var flavor := SpiritFlavor.aged(b.get("flavor", SpiritFlavor.of(str(b.style), int(b.star))), extraction, harsh, musty)
	var last := BarrelWood.carried(wood, days)
	for k in last:
		flavor[k] = minf(float(flavor.get(k, 0.0)) + float(last[k]), 1.0)
	return {"style": aged_style(str(b.style), wood), "wood": wood, "star": int(b.star), "days": days, "extraction": extraction, "harsh": harsh,
			"proof": float(b.proof) + drift, "angels": lost, "jars_left": maxi(kept - int(b.get("drawn", 0)), 0),
			"musty": musty, "humidity": hum, "fill": fill, "size_gal": size, "angels_per_30": angels_per_30(hum, exposure, fill, size), "angel_jars": int(b.jars) - kept,
			"flavor": flavor}

## Bourbon is only bourbon out of a new charred barrel.
static func aged_style(style: String, wood: Dictionary) -> String:
	return "corn_whiskey" if style == "bourbon" and BarrelWood.fills(wood) > 0 else style

## Pull the nail: a sample (5 min). Returns the barrel's state.
func sample(c: Vector3i, i: int) -> Dictionary:
	if i < 0 or i >= rack(c).size():
		return {}
	rack(c)[i]["samples"] = int(rack(c)[i].get("samples", 0)) + 1
	_spend(5.0)
	return barrel_state(c, i)

func wipe(c: Vector3i) -> String:
	var here: Array = rack(c) + beer_racks.get(key(c), [])
	if here.is_empty():
		return "No barrels here."
	for b in here:
		b["last_wiped"] = _today()
	_spend(10.0)
	changed.emit()
	return ""

## How good the aged spirit came out: star change from oak, harshness and mold.
static func aged_star(st: Dictionary) -> int:
	var s := int(st.star)
	if float(st.extraction) >= 0.35:
		s += 1
	if float(st.extraction) >= 0.7 and not bool(st.harsh):
		s += 1
	if bool(st.harsh):
		s -= 1
	if bool(st.musty):
		s -= 1
	return clampi(s, 1, 5)

## Empty a barrel into "Barrel-aged …" jars. Returns {style, star, jars}.
func empty_barrel(c: Vector3i, i: int) -> Dictionary:
	if i < 0 or i >= rack(c).size():
		return {}
	var st := barrel_state(c, i)
	var out_style := "aged_" + str(st.style)
	var star := aged_star(st)
	var ms = get_node("/root/MoonshineState")
	ms.add_jars(out_style, star, int(st.jars_left), st.flavor)
	_take_off_rack(c, i)
	_spend(20.0)
	changed.emit()
	return {"style": out_style, "star": star, "jars": int(st.jars_left)}

func _take_off_rack(c: Vector3i, i: int) -> void:
	var r: Array = rack(c)
	var b: Dictionary = r[i]
	_keep_used(barrel_size(b), BarrelWood.after(b.get("wood", {}), Moonshine.style_name(aged_style(str(b.style), b.get("wood", {}))).to_lower(), "spirit",
			b.get("flavor", SpiritFlavor.of(str(b.style), int(b.star)))))
	r.remove_at(i)
	if r.is_empty():
		racks.erase(key(c))
	else:
		racks[key(c)] = r

# ── The Blending Vat (user 12-28) ────────────────────────────────────────────
# One oak vat for the whole cellar. Pour in any amount from any barrel or jar (SpiritBlend says how
# it will come out) and bottle it whenever you like: like a real distillery, there's no wait.
const VAT_QUARTS := 120
const VAT_COST := {"beam": 4, "plank": 8, "iron_hoop": 6}
const JAR_PROOF := 120.0
const AGED_JAR_OAK := 0.5            # aged spirit already in glass: nobody wrote down how much oak

func has_vat() -> bool:
	return not vat.is_empty()

func vat_block_reason() -> String:
	if has_vat():
		return "The vat's already built."
	var ci = get_node_or_null("/root/CraftingInventory")
	for item in VAT_COST:
		if ci == null or int(ci.get_count(item)) < int(VAT_COST[item]):
			return "It takes %d beams, %d planks and %d iron hoops." % [VAT_COST.beam, VAT_COST.plank, VAT_COST.iron_hoop]
	return ""

func build_vat() -> String:
	var why := vat_block_reason()
	if why != "":
		return why
	for item in VAT_COST:
		get_node("/root/CraftingInventory").remove(item, int(VAT_COST[item]))
	vat = {"parts": []}
	_spend(60.0)
	changed.emit()
	return ""

func vat_quarts() -> int:
	var n := 0
	for p in vat.get("parts", []):
		n += int(p.quarts)
	return n

## Everything that could be poured in: a SpiritBlend part each, where "quarts" is all there is, plus
## "id" and where it sits ("cell" + "i" for a barrel).
func vat_sources() -> Array:
	var out: Array = []
	for k in racks:
		var c := unkey(str(k))
		for i in rack(c).size():
			var st := barrel_state(c, i)
			if int(st.jars_left) > 0:
				out.append({"id": "%s:%d" % [k, i], "cell": c, "i": i, "style": "aged_" + str(st.style), "star": aged_star(st),
						"quarts": int(st.jars_left), "proof": float(st.proof), "oak": float(st.extraction), "aged": true,
						"days": int(st.days), "size_gal": int(st.size_gal), "musty": bool(st.musty), "harsh": bool(st.harsh), "flavor": st.flavor})
	var ms = get_node_or_null("/root/MoonshineState")
	for e in (ms.jar_entries() if ms else []):
		if SpiritBlend.allowed(str(e.style)):
			var aged: bool = str(e.style).begins_with("aged_")
			out.append({"id": Moonshine.jar_key(e.style, e.star), "style": e.style, "star": e.star, "quarts": e.n, "proof": JAR_PROOF,
					"oak": AGED_JAR_OAK if aged else 0.0, "aged": aged, "days": -1, "size_gal": 0, "flavor": ms.jar_flavor(str(e.style), int(e.star))})
	return out

## The parts `picks` ({ source id: quarts }) would add, never more than there is.
func vat_parts_for(picks: Dictionary) -> Array:
	var out: Array = []
	for src in vat_sources():
		var n := mini(int(picks.get(src.id, 0)), int(src.quarts))
		if n > 0:
			var p: Dictionary = src.duplicate()
			p.quarts = n
			out.append(p)
	return out

## How the vat would taste with `picks` poured on top of what's in it. Pours nothing.
func vat_preview(picks: Dictionary = {}) -> Dictionary:
	return SpiritBlend.taste((vat.get("parts", []) as Array) + vat_parts_for(picks))

func pour_block_reason(picks: Dictionary) -> String:
	if not has_vat():
		return "Build the vat first."
	var n := 0
	for p in vat_parts_for(picks):
		n += int(p.quarts)
	if n <= 0:
		return "Pick what to pour in."
	if n > VAT_QUARTS - vat_quarts():
		return "The vat only has room for %d more quarts." % (VAT_QUARTS - vat_quarts())
	return ""

func pour_in_vat(picks: Dictionary) -> String:
	var why := pour_block_reason(picks)
	if why != "":
		return why
	var ms = get_node("/root/MoonshineState")
	var parts := vat_parts_for(picks)
	parts.reverse()      # last barrel on a rack first, so taking an empty one off doesn't move the others
	for p in parts:
		if p.has("cell"):
			var b: Dictionary = rack(p.cell)[p.i]
			b["drawn"] = int(b.get("drawn", 0)) + int(p.quarts)
			if int(barrel_state(p.cell, p.i).jars_left) <= 0:
				_take_off_rack(p.cell, p.i)
		else:
			ms.jars[p.id] = int(ms.jars[p.id]) - int(p.quarts)
			if int(ms.jars[p.id]) <= 0:
				ms.jars.erase(p.id)
		for k in ["id", "cell", "i"]:
			p.erase(k)
		vat.parts.append(p)
	ms.changed.emit()
	_spend(20.0)
	changed.emit()
	return ""

## Bottle everything in the vat. Returns { style, star, jars }, {} if it's empty.
func bottle_vat() -> Dictionary:
	var t := vat_preview()
	if t.is_empty():
		return {}
	vat["parts"] = []
	get_node("/root/MoonshineState").add_jars(str(t.style), int(t.star), int(t.quarts), t.flavor)
	_spend(20.0)
	changed.emit()
	return {"style": t.style, "star": int(t.star), "jars": int(t.quarts)}

# ── Chimneys + doors ─────────────────────────────────────────────────────────

static func surface_pos(c: Vector3i) -> Vector2:
	# the cave lies under the real land (user 12-02): map spot above the square,
	# in FOREST coords (the forest map sits north of the farm, CaveState.FOREST_TO_MAP)
	# (constants only: a static func can't call the CaveState autoload)
	return Vector2(CaveState.WORLD_X0 + (float(c.x) + 0.5) * CaveState.CELL_PX, CaveState.WORLD_Y0 - (float(c.z) + 0.5) * CaveState.CELL_PX) - CaveState.FOREST_TO_MAP

func chimney_cost(c: Vector3i) -> int:
	return (c.y + 1) * CHIMNEY_PIPE_PER_ROW

func chimney_block_reason(c: Vector3i) -> String:
	if not _hollow(c):
		return "Stand in the open cave to build a chimney."
	if chimneys.has(key(c)):
		return "There's a chimney here."
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci == null or int(ci.get_count("pipe")) < chimney_cost(c):
		return "Need %d ft of pipe to reach the surface." % chimney_cost(c)
	return ""

## Bore a pipe from here up to the forest floor: air circulates through the cave.
func build_chimney(c: Vector3i) -> String:
	var why := chimney_block_reason(c)
	if why != "":
		return why
	get_node("/root/CraftingInventory").remove("pipe", chimney_cost(c))
	chimneys[key(c)] = true
	_cache_dirty = true
	_spend(CHIMNEY_MINUTES)
	changed.emit()
	return ""

func remove_chimney(c: Vector3i) -> void:
	chimneys.erase(key(c))
	doors.erase("chimney:" + key(c))
	_cache_dirty = true
	changed.emit()

## Is a chimney's cap where someone would notice it (near a trail or a worn track)?
func chimney_spotted(k: String) -> bool:
	var p := surface_pos(unkey(k))
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return false
	if ts.on_route(p, CHIMNEY_SPOT_RADIUS):
		return true
	return ts.has_method("track_signal") and int(ts.track_signal(p, CHIMNEY_SPOT_RADIUS * 0.6)) >= 2

func has_door(id: String) -> bool:
	return doors.has(id)

func build_door(id: String) -> String:
	if not openings().has(id):
		return "No opening there."
	if doors.has(id):
		return "There's a door here."
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci == null or int(ci.get_count("oak_wood")) < DOOR_OAK:
		return "A draft door takes %d oak wood." % DOOR_OAK
	ci.remove("oak_wood", DOOR_OAK)
	doors[id] = {"closed": true}
	_cache_dirty = true
	_spend(30.0)
	changed.emit()
	return ""

func set_door(id: String, closed: bool) -> void:
	if doors.has(id):
		doors[id]["closed"] = closed
		_cache_dirty = true
		changed.emit()

## Which opening (if any) is this cell part of / right next to?
func opening_at(c: Vector3i) -> String:
	var ops := openings()
	for id in ops:
		for oc in ops[id]:
			var d: Vector3i = (oc as Vector3i) - c
			if absi(d.x) + absi(d.y) + absi(d.z) <= 1:
				return str(id)
	return ""

# ── Daily ────────────────────────────────────────────────────────────────────

func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	var msh = get_node_or_null("/root/MoonshineState")
	for k in chimneys:
		if is_open("chimney:" + str(k)) and chimney_spotted(str(k)) and msh and msh.has_method("add_suspicion"):
			msh.add_suspicion(CHIMNEY_SUSPICION, "someone noticed a pipe sticking out of the ground")
	changed.emit()

# ── Save ─────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"racks": racks.duplicate(true), "beer_racks": beer_racks.duplicate(true), "beer_waiting": beer_waiting.duplicate(true), "used_barrels": used_barrels.duplicate(true), "brew_racks": brew_racks.duplicate(true), "chimneys": chimneys.duplicate(), "doors": doors.duplicate(true), "vat": vat.duplicate(true), "layout": CaveState.LAYOUT_VERSION}

func load_save_data(d: Dictionary) -> void:
	racks = (d.get("racks", {}) as Dictionary).duplicate(true)
	beer_racks = (d.get("beer_racks", {}) as Dictionary).duplicate(true)
	beer_waiting = (d.get("beer_waiting", []) as Array).duplicate(true)
	used_barrels = (d.get("used_barrels", []) as Array).duplicate(true)
	brew_racks = (d.get("brew_racks", {}) as Dictionary).duplicate(true)
	chimneys = (d.get("chimneys", {}) as Dictionary).duplicate()
	doors = (d.get("doors", {}) as Dictionary).duplicate(true)
	vat = (d.get("vat", {}) as Dictionary).duplicate(true)
	if int(d.get("layout", 1)) < CaveState.LAYOUT_VERSION:
		_migrate_to_floors()
	_cache_dirty = true
	changed.emit()

func reset() -> void:
	racks = {}
	beer_racks = {}
	beer_waiting = []
	used_barrels = []
	brew_racks = {}
	chimneys = {}
	doors = {}
	vat = {}
	_cache_dirty = true
	changed.emit()

## Saves from before the top-down cave (user 11-30): the old cave's cells don't
## exist any more, so every barrel moves onto the racks in Floor 1's cellar
## room (packed by rack space); chimneys were bored into the old layout and
## are gone (their draft doors with them).
func _migrate_to_floors() -> void:
	var barrels: Array = []
	for k in racks.keys():
		if is_pantry_cell(unkey(str(k))):
			continue
		barrels.append_array(racks[k] as Array)
		racks.erase(k)
	chimneys = {}
	for id in doors.keys():
		if str(id).begins_with("chimney:"):
			doors.erase(id)
	if barrels.is_empty():
		return
	var cells: Array = []
	var room: Rect2i = CaveState.CELLAR_ROOM
	for col in range(room.position.x, room.end.x):
		for depth in range(room.position.y, room.end.y):
			cells.append(Vector3i(col, CaveState.ENTRY_ROW, depth))
	var ci := 0
	var used := 0
	for b in barrels:
		var need: int = int((SIZES.get(barrel_size(b), SIZES[LEGACY_SIZE]) as Dictionary).slots)
		while ci < cells.size() - 1 and used + need > RACK_SLOTS:
			ci += 1
			used = 0
		var k := key(cells[ci])
		var r: Array = racks.get(k, [])
		r.append(b)
		racks[k] = r
		used += need
