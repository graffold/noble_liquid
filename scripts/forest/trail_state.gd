# trail_state.gd — Autoload "TrailState" (class_name Trails).
#
# Forest trails (user 11-19/20). Trails leave the forest toward the boroughs;
# a LOCAL trail's hikers are mostly from its borough, the NATIONAL TRAIL brings
# out-of-towners who spread your name. v1 = the Maple Meadows farm trail + the
# National Trail (the hidden still sits a good distance from it).
#
#   • CONNECT a trail: build a connector path from the brewery's forest exit to
#     the trailhead (wood + gravel/stone, a couple of hours).
#   • BUILD A PATH anywhere (T menu, 12-23): to a water source, a trail, or from a
#     marker to where you stand. It finds its own way round the trees (path_router.gd).
#   • HIKERS per day = base × season × weather × weekend.
#   • OFF-GRID SPOTS (fixed spots along a connected trail): a hidden solar glass-
#     door fridge, stump seats, CANS ONLY. Free beer; hikers leave money in a jar
#     if they want. Empties: some get carried out, the rest go in a trash can if
#     there's room, else on the ground (litter). Trash cans overflow; extra trash
#     cans add room. The player does the rounds: restock (cans they carried in),
#     collect the jar, empty the trash, pick up litter.
#   • SOLAR: 2+ rainy/snowy days in a row → the fridge runs warm (fewer tips,
#     less word of mouth).
#   • RANGER: a VERY small chance he finds a spot. Clean → he doesn't report it,
#     but now knows it's there and checks in now and then. Litter (on the find or
#     any check-in) → reported: 1st = warning + fridge and beer taken, after that
#     a fine too. Never a moonshine strike.
#   • CANS come from the brewery's case pallets: packed on the brewer's computer
#     (Trails tab) and carried out on foot (2 cases max). Off the books — never
#     on the delivery truck.
#   • SPRINGS: build a path to one, lay a pipe back along it → WaterState.connect_source().
#
#   • SECRET TAPROOMS (user 12-24): the four hidden clearings (HiddenTaproomSpots) are
#     stops too, only bigger: found on foot (`found`, saved), cans AND bottles, a fridge
#     that holds twice as much, more guests. The first fridge is the OG's old one,
#     fixed up; make your own in the metal shop. No path needed (it would give the place
#     away) and guests don't beat a track to it. Guests come while you're away: each night's count is kept on the stop.
#   • EMPTIES go home with you: the rounds bag them (`bagged`), the brewery recycles them.
#
#   • LEGAL TAPROOMS: the ranger's permit, taps, tables, lights, somebody to run it (LegalTaproom).
#
# Later (designed, not built): the other borough trails, an ATV, trusted staff doing
# off-grid runs.
class_name Trails
extends Node

signal changed

const CANS_PER_CASE := 24
const CARRY_MAX_CASES := 2                 # on foot
const FRIDGE_CANS := 48                    # a small solar glass-door fridge
const FRIDGE_PRICE := 350.0
const TRASH_CAN_PRICE := 40.0
const TRASH_CAN_HOLDS := 30                # empties per trash can
const MAX_TRASH_CANS := 4
const STUMP_SEATS := 3                     # makeshift seats, 1 oak log each
const CARRY_OUT_SHARE := 0.3               # hikers who pack their empty out
const LITTER_OK := 2                       # a couple of cans → the ranger lets it slide
const RANGER_FIND_CHANCE := 0.004          # per spot per day, × trail × exposure
const RANGER_CHECKIN_CHANCE := 1.0 / 7.0   # once he knows a spot
const RANGER_FINE := 150.0
const ROUNDS_MINUTES := 20.0
const WARM_AFTER_GREY_DAYS := 2
const NEWS_MAX := 12
const TAPROOM_BEERS := 96                  # a secret taproom's fridge: two trips' worth
const TAPROOM_GUESTS := 1.4                # logs to sit on: more people stop than at a bare fridge
const TAPROOM_WORD := 1.5                  # …and they talk about it
const OG_FRIDGE_PRICE := 120.0             # a little TLC for the OG's old solar fridge (there's one)
const TAPROOM_PAY := 5.0                   # what a guest leaves per beer, on average (good beer, kept cold)
const CURIOUS_PER_GUEST := 8               # about 1 in 8 who got interested turns up at the brewery taproom…
const BLAB_CROWD := 15                     # beers a crowd takes when somebody blabs
const CURIOUS_MAX := 4                     # …at most this many a night
const MADE_FRIDGE := {"solar_fridge": 1}   # metal shop
const BOTTLE_SLOTS := 2                    # a case of bottles weighs like two of cans
const BOTTLE_TIP := 1.3
const TRASH_CARRY := 96                    # empties you can bag up on foot
const EMPTY_REFUND := 0.05                 # recycling money per empty
const LOG_DAYS := 7

## path = forest-scene points (the forest room is ~9660 × 5880 — 3× each way, user 11-20; exit on the west
## wall at (160, 5600) — the bottom-left corner; the still in the far bottom-right at Moonshine.STILL_POS).
const TRAILS: Dictionary = {
	"farm": {
		"name": "Fence-line Farm Trail", "borough": "maple_meadows", "crowd": "Maple Meadows locals",
		"style": "dirt", "surface": "dirt double-track", "color": Color(0.46, 0.36, 0.22),
		"hikers": 22, "tip": 0.55, "word": 1.0, "ranger": 1.0,
		"connect": {"oak_wood": 12, "gravel": 10}, "connect_minutes": 120,
		"trailhead": Vector2(520, 3760), "edge_label": "← to Maple Meadows",
		"path": [Vector2(70, 3900), Vector2(520, 3760), Vector2(900, 3960), Vector2(1300, 3800),
				Vector2(1700, 4100), Vector2(1900, 4500), Vector2(2400, 4700), Vector2(2800, 4580),
				Vector2(3100, 5000), Vector2(2980, 5420), Vector2(3300, 5930)],
	},
	"national": {
		"name": "National Trail", "borough": "", "crowd": "out-of-towners & thru-hikers",
		"style": "singletrack", "surface": "rough single-track", "color": Color(0.55, 0.49, 0.36),
		"hikers": 28, "tip": 0.2, "word": 2.0, "ranger": 2.5,
		"connect": {"oak_wood": 20, "large_stone": 6}, "connect_minutes": 180,
		"trailhead": Vector2(600, 760), "edge_label": "National Trail →",
		"path": [Vector2(70, 700), Vector2(600, 760), Vector2(1200, 560), Vector2(1900, 820),
				Vector2(2600, 600), Vector2(3400, 900), Vector2(4200, 650), Vector2(5000, 950),
				Vector2(5800, 700), Vector2(6600, 1000), Vector2(7400, 750), Vector2(8200, 950),
				Vector2(9000, 700), Vector2(9710, 800)],
	},
}

## Trails toward the other boroughs — not open yet, drawn as overgrown paths so
## the room is saved for them (user 11-20). They meet at a crossroads mid-forest.
## The edge each one leaves by matches the valley map (docs/design/valley_map.md).
const CROSSROADS := Vector2(4800, 2900)
const FUTURE_TRAILS: Dictionary = {
	"vista":   {"name": "Ridge trail", "style": "rocky", "borough": "Vista Point", "edge_label": "↑ Vista Point (overgrown)",
			"path": [Vector2(3800, 70), Vector2(3900, 1500), Vector2(4300, 2300), CROSSROADS]},
	"heights": {"name": "Bluff singletrack", "style": "mtb", "borough": "The Heights", "edge_label": "↓ The Heights (overgrown)",
			"path": [Vector2(6700, 5930), Vector2(6500, 5450), Vector2(6100, 4950), Vector2(5850, 4250), Vector2(5690, 3550), Vector2(5350, 3080), CROSSROADS]},
	"clonewood": {"name": "Old rail trail", "style": "rail", "borough": "Clonewood", "edge_label": "↓ Clonewood (overgrown)",
			"path": [Vector2(8650, 5930), Vector2(8550, 5300), Vector2(8300, 4600), Vector2(8250, 3850), Vector2(7900, 3250), Vector2(7100, 2950), Vector2(6200, 2850), CROSSROADS]},
	"oasis":   {"name": "Lakeshore promenade", "style": "paved", "borough": "Crystal Oasis", "edge_label": "↓ Crystal Oasis (overgrown)",
			"path": [Vector2(5600, 5930), Vector2(5500, 5000), Vector2(5100, 4000), CROSSROADS]},
}
const TRAIL_ORDER: Array = ["farm", "national"]

## Fixed spots for an off-grid fridge. exposure: 1 = right by the trail (more
## hikers find it, so does the ranger), lower = tucked away.
const SPOTS: Dictionary = {
	"farm_creek":    {"trail": "farm",     "name": "Creek bend",          "pos": Vector2(1340, 3640), "exposure": 1.0},
	"farm_boulders": {"trail": "farm",     "name": "Behind the boulders", "pos": Vector2(3420, 4700), "exposure": 0.45},
	"nat_overlook":  {"trail": "national", "name": "Pine overlook",       "pos": Vector2(2240, 540), "exposure": 1.0},
	"nat_ferns":     {"trail": "national", "name": "Fern hollow",         "pos": Vector2(5420, 1300), "exposure": 0.5},
}

## Water sources found along trails (piped back to the brewery's Water Station).
## The pipe runs a long way back now the forest is bigger.
const SPRINGS: Dictionary = {
	"round": {"trail": "farm", "name": "Haze Hollow falls", "pos": Vector2(1060, 4200), "pipe": 30, "minutes": 300},
	# off the National Trail where the overgrown Vista ridge path comes down
	"soft": {"trail": "national", "name": "Old sandstone well", "pos": Vector2(3700, 1200), "pipe": 45, "minutes": 360},
	# off the far east end of the National Trail, up on the crag
	"gypsum": {"trail": "national", "name": "Crag gypsum spring", "pos": Vector2(8700, 1350), "pipe": 70, "minutes": 480},
}
## Limestone (Deepstone Dark) comes from the cave — built in its own session.

## Playtest kit headroom on top of the measured farthest-water run (Phase 2C).
const WATER_KIT_HEADROOM := 1.25

static func polyline_length(pts: Array) -> float:
	var n := 0.0
	for i in range(1, pts.size()):
		n += (pts[i] as Vector2).distance_to(pts[i - 1] as Vector2)
	return n

static func dist_to_polyline(p: Vector2, path: Array) -> float:
	var best := INF
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var ab := b - a
		var t := 0.0 if ab.length_squared() < 0.001 else clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best

static func closest_on_polyline(p: Vector2, path: Array) -> Vector2:
	var best := p
	var best_d := INF
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var ab := b - a
		var t := 0.0 if ab.length_squared() < 0.001 else clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var q: Vector2 = a + ab * t
		var d := p.distance_to(q)
		if d < best_d:
			best_d = d
			best = q
	return best

## Drawn pipe run: spring → east stub → south to the brewery exit line → door.
static func pipe_run_points(w: String) -> Array:
	var sp: Vector2 = SPRINGS[w].pos
	var end := FOREST_EXIT + Vector2(0, -40)
	return [sp + Vector2(96, 6), Vector2(sp.x + 96.0, end.y), end]

## Walked pathway: forest door → connector → along the trail → off-trail spur to the spring.
static func pathway_points(w: String) -> Array:
	var sp: Dictionary = SPRINGS[w]
	var trail: String = str(sp.trail)
	var path: Array = TRAILS[trail].path
	var join: Vector2 = closest_on_polyline(sp.pos, path)
	var pts: Array = connector_points(trail)
	# walk the trail from the trailhead toward the join
	var acc: Array = [path[0]]
	var reached := false
	for i in range(path.size() - 1):
		acc.append(path[i + 1])
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var ab := b - a
		var t := 0.0 if ab.length_squared() < 0.001 else clampf((join - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		if join.distance_to(a + ab * t) < 1.5:
			acc[acc.size() - 1] = join
			reached = true
			break
	if not reached:
		acc.append(join)
	pts.append_array(acc)
	pts.append(sp.pos)
	return pts

static func tiles_for_length(length_px: float) -> int:
	return int(ceil(length_px / WEAR_CELL))

static func spring_pipe_tiles(w: String) -> int:
	return tiles_for_length(polyline_length(pipe_run_points(w)))

static func spring_path_tiles(w: String) -> int:
	return tiles_for_length(polyline_length(pathway_points(w)))

static func spring_run_tiles(w: String) -> int:
	return maxi(spring_pipe_tiles(w), spring_path_tiles(w))

## Farthest forest water source by tile/segment run from the brewery door.
static func farthest_water_source() -> Dictionary:
	var best := {}
	var best_tiles := -1
	for w in SPRINGS:
		var tiles := spring_run_tiles(str(w))
		if tiles > best_tiles:
			best_tiles = tiles
			best = {
				"id": str(w),
				"name": str(SPRINGS[w].name),
				"trail": str(SPRINGS[w].trail),
				"pos": SPRINGS[w].pos,
				"pipe_tiles": spring_pipe_tiles(str(w)),
				"path_tiles": spring_path_tiles(str(w)),
				"tiles": tiles,
				"pipe_px": polyline_length(pipe_run_points(str(w))),
				"path_px": polyline_length(pathway_points(str(w))),
			}
	return best

## Starting stone / wood / pipes / pump that cover the farthest water run + headroom.
static func starting_water_kit() -> Dictionary:
	var far: Dictionary = farthest_water_source()
	var tiles: int = int(far.get("tiles", 0))
	var need: int = int(ceil(float(tiles) * WATER_KIT_HEADROOM))
	var trail: String = str(far.get("trail", "national"))
	var connect: Dictionary = TRAILS.get(trail, {}).get("connect", {})
	var oak: int = int(connect.get("oak_wood", 0))
	var stone: int = int(connect.get("large_stone", 0))
	var gravel_connect: int = int(connect.get("gravel", 0))
	return {
		"water_pump_kit": 1,
		"pipe": need,
		"gravel": maxi(need, gravel_connect + 8),
		"oak_wood": maxi(need, oak + 8),
		"large_stone": maxi(stone + 4, 10),
		"tiles": tiles,
		"need": need,
		"source": str(far.get("id", "")),
	}

# ── Pumps (user 11-21): a piped spring needs a PUMP at the source to push water
# to the brewery, and the pump must be RUNNING when the Water Station fills its
# tanks from that water. Two kinds:
#   • battery pump — cheap; drains its battery while switched ON, so switch it
#     off when you're not filling. On/off by hand at the pump, or on a daily
#     schedule with the Pump Timer upgrade (bought on the computer). A flat
#     battery gets swapped for a charged one (or charged free from a solar bank).
#   • solar pump — pricier up front; its panel charges a battery bank every day
#     (less on grey days), it runs by itself whenever you fill, and a bank with
#     spare charge can recharge the battery pumps' batteries.
const PUMPS: Dictionary = {
	"battery": {"name": "Battery pump", "price": 300.0},
	"solar":   {"name": "Solar pump (panel + battery bank)", "price": 900.0},
}
const BATTERY_DRAIN_PER_HOUR := 12.5      # % — a full battery runs a pump ~8 hours
const FILL_DRAIN := 4.0                   # % a solar pump spends per tank fill
const SWAP_PRICE := 20.0                  # a charged battery from town
const SWAP_MINUTES := 15.0
const SOLAR_SHARE := 50.0                 # % of a solar bank that charges one battery
const SOLAR_DAILY := {0: 25.0, 1: 80.0, 2: 80.0, 3: 80.0, 4: 15.0}   # by WeatherManager.Condition
const TIMER_PRICE := 150.0
const DEFAULT_SCHEDULE := {"on": 6, "off": 10}   # hours of the day the timer runs a pump

const SEASON_MULT := {0: 0.3, 1: 1.0, 2: 1.4, 3: 1.1}     # TimeManager.Season WINTER, SPRING, SUMMER, FALL

var connected: Dictionary = {}       # trail id → true
var stops: Dictionary = {}           # spot id → stop dict (see _new_stop)
var carried: Dictionary = {}         # beer → {cans, q}
var word: Dictionary = {}            # trail id → accumulated word of mouth
var ranger_warnings: int = 0
var grey_streak: int = 0             # rainy/snowy days in a row
var piped: Dictionary = {}           # spring water id → true
var pumps: Dictionary = {}           # spring water id → {kind, on, charge, last_min, scheduled, schedule}
var has_timer: bool = false          # Pump Timer upgrade (computer)
var news: Array = []                 # latest first
var found: Dictionary = {}           # hidden taproom id → true once you've walked into it
var og_fridge_used: bool = false     # the OG's half-built solar fridge went to a taproom
var bagged: int = 0                  # empties you're carrying home
var curious: int = 0                 # secret-taproom guests who now want to see the brewery
var curious_tonight: int = 0         # …and how many of them come by today (CustomerSpawner)

# ── Lookups ──────────────────────────────────────────────────────────────────

static func trail_name(t: String) -> String:
	return str((TRAILS.get(t, {}) as Dictionary).get("name", t))

static func spot_name(s: String) -> String:
	return str(spot_def(s).get("name", s))

static func is_taproom(s: String) -> bool:
	return HiddenTaproomSpots.SPOTS.has(s)

## A fridge spot or a hidden taproom clearing: {trail, name, pos, exposure, …}.
static func spot_def(s: String) -> Dictionary:
	return HiddenTaproomSpots.SPOTS[s] if is_taproom(s) else SPOTS.get(s, {})

static func fridge_cap(s: String) -> int:
	return TAPROOM_BEERS if is_taproom(s) else FRIDGE_CANS

## Can you get to this trail from the brewery on paths: its own connector, or any path you built?
func is_connected_trail(t: String) -> bool:
	return bool(connected.get(t, false)) or bool(reached.get(t, false))

func _tm():
	return get_node_or_null("/root/TimeManager")

func _toast(t: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(t, 3.0)

func _note(t: String) -> void:
	news.push_front(t)
	if news.size() > NEWS_MAX:
		news.resize(NEWS_MAX)

func _spend_minutes(m: float) -> void:
	var tm = _tm()
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(m)

# ── Connector paths ──────────────────────────────────────────────────────────

func connect_cost_text(t: String) -> String:
	var parts: Array = []
	var c: Dictionary = TRAILS[t].connect
	for k in c:
		parts.append("%d %s" % [int(c[k]), str(k).replace("_", " ")])
	return ", ".join(parts)

func connect_block_reason(t: String) -> String:
	if not TRAILS.has(t):
		return "No such trail."
	if is_connected_trail(t):
		return "Already connected."
	var inv = get_node_or_null("/root/CraftingInventory")
	var c: Dictionary = TRAILS[t].connect
	for k in c:
		if inv == null or int(inv.get_count(str(k))) < int(c[k]):
			return "Need %s." % connect_cost_text(t)
	return ""

## Build the connector path from the forest exit to this trail's trailhead.
func connect_trail(t: String) -> String:
	var why := connect_block_reason(t)
	if why != "":
		return why
	var inv = get_node_or_null("/root/CraftingInventory")
	var c: Dictionary = TRAILS[t].connect
	for k in c:
		inv.remove(str(k), int(c[k]))
	connected[t] = true
	_add_path(_route_to_network(TRAILS[t].trailhead), "trail", t)
	_spend_minutes(float(TRAILS[t].connect_minutes))
	_note("Built a path to the %s." % trail_name(t))
	changed.emit()
	return ""

# ── Hikers ───────────────────────────────────────────────────────────────────

func weather_mult() -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	if wm == null or wm.get("condition") == null:
		return 1.0
	match int(wm.condition):
		0: return 0.4    # RAINY
		2: return 0.9    # HOT
		4: return 0.25   # SNOW
	return 1.0           # CLEAR / DROUGHT

func hikers_today(t: String) -> int:
	if not TRAILS.has(t):
		return 0
	var tm = _tm()
	var season: int = int(tm.current_season) if tm and tm.get("current_season") != null else 1
	var weekend: bool = tm != null and tm.has_method("is_weekend") and tm.is_weekend()
	var n: float = float(TRAILS[t].hikers) * float(SEASON_MULT.get(season, 1.0)) * weather_mult() * (1.6 if weekend else 1.0)
	var fl = get_node_or_null("/root/ForestLife")   # a windfall across the trail turns people back
	if fl and fl.has_method("trail_blocked") and fl.trail_blocked(t):
		n *= fl.BLOCK_HIKERS
	return int(round(n))

# ── Carrying cans out ────────────────────────────────────────────────────────

func carried_cans() -> int:
	var n := 0
	for b in carried:
		n += int(carried[b].cans)
	return n

## How many more cases of `pkg` ("can" / "bottle") you can take on foot.
func carry_room_cases(pkg: String = "can") -> int:
	var cans := 0
	var bottles := 0
	for b in carried:
		if str(carried[b].get("pkg", "can")) == "bottle":
			bottles += int(carried[b].cans)
		else:
			cans += int(carried[b].cans)
	var used: int = int(ceil(float(cans) / CANS_PER_CASE)) + int(ceil(float(bottles) / CANS_PER_CASE)) * BOTTLE_SLOTS
	return maxi(0, int(float(CARRY_MAX_CASES - used) / (BOTTLE_SLOTS if pkg == "bottle" else 1)))

## What a beer is called in `carried` / a fridge: cans and bottles are kept apart.
static func stock_key(beer: String, pkg: String) -> String:
	return beer + " (bottles)" if pkg == "bottle" else beer

## Add `cases` of `beer` (quality q) to what the player is carrying. The caller
## takes the cases off the brewery pallets (VenueAccounts._take_cases).
## `bd` = the pallet's packaged_beer_data, so a case can go back and shows its label.
func pack(beer: String, cases: int, q: float, pkg: String = "can", bd: Dictionary = {}) -> String:
	if cases <= 0:
		return "Nothing to pack."
	if cases > carry_room_cases(pkg):
		return "You can only carry %d cases of cans, or %d of bottles, on foot." % [CARRY_MAX_CASES, int(float(CARRY_MAX_CASES) / BOTTLE_SLOTS)]
	var key := stock_key(beer, pkg)
	var e: Dictionary = carried.get(key, {"cans": 0, "q": q})
	var have: int = int(e.cans)
	var add: int = cases * CANS_PER_CASE
	e["q"] = (float(e.q) * have + q * add) / float(have + add)
	e["cans"] = have + add
	e["pkg"] = pkg
	if not bd.is_empty():
		e["bd"] = bd.duplicate(true)
	carried[key] = e
	changed.emit()
	return ""

## What you're carrying: [{key, beer, pkg, cans, bd}].
func carried_list() -> Array:
	var out: Array = []
	for k in carried:
		var pkg := str(carried[k].get("pkg", "can"))
		out.append({"key": k, "beer": str(k).trim_suffix(" (bottles)") if pkg == "bottle" else str(k),
				"pkg": pkg, "cans": int(carried[k].cans), "bd": carried[k].get("bd", {})})
	return out

## Take one whole case back out of what you're carrying.
func unpack_case(key: String) -> bool:
	if int(carried.get(key, {}).get("cans", 0)) < CANS_PER_CASE:
		return false
	carried[key].cans = int(carried[key].cans) - CANS_PER_CASE
	if int(carried[key].cans) <= 0:
		carried.erase(key)
	changed.emit()
	return true

func knows_a_taproom() -> bool:
	return found.values().has(true)

## Pack from the brewery's real case pallets.
func pack_from_pallets(beer: String, cases: int, pkg: String = "can") -> String:
	if cases > carry_room_cases(pkg):
		return "You can only carry %d cases of cans, or %d of bottles, on foot." % [CARRY_MAX_CASES, int(float(CARRY_MAX_CASES) / BOTTLE_SLOTS)]
	var va = get_node_or_null("/root/VenueAccounts")
	if va == null:
		return "No stock."
	var e: Dictionary = va.stock_detail().get(beer, {})
	var stock: int = int(e.get("bottle_cases" if pkg == "bottle" else "can_cases", 0))
	if stock <= 0:
		return "No cases of %s %ss on the pallets." % [beer, pkg]
	var bd := {}
	for p in get_tree().get_nodes_in_group("pallets"):
		var d: Dictionary = p.get_meta("packaged_beer_data", {})
		if str(d.get("recipe_name", "")) == beer and str(d.get("package_type", "can")) == pkg:
			bd = d.duplicate(true)
			break
	var got: int = int(va._take_cases(beer, mini(cases, stock), {}, pkg))
	if got <= 0:
		return "No %ss of %s on the pallets." % [pkg, beer]
	return pack(beer, got, float(e.get("quality", 70.0)), pkg, bd)

## Walking into the brewery: the empties you brought back get recycled.
func recycle_empties() -> float:
	if bagged <= 0:
		return 0.0
	var pay := bagged * EMPTY_REFUND
	var econ = get_node_or_null("/root/EconomyManager")
	if econ:
		econ.add_money(pay)
	_toast("Recycled the %d empties you carried back (+$%.2f)." % [bagged, pay])
	bagged = 0
	changed.emit()
	return pay

const BREWERY_SCENE := "res://scenes/main.tscn"
var _last_scene: String = ""

func _process(_dt: float) -> void:
	var cs := get_tree().current_scene
	var p: String = cs.scene_file_path if cs else ""
	if p == _last_scene:
		return
	_last_scene = p
	if p == BREWERY_SCENE:
		recycle_empties()

# ── Off-grid spots ───────────────────────────────────────────────────────────

func _new_stop(spot: String) -> Dictionary:
	return {"spot": spot, "fridge": {}, "cash": 0.0, "trash_cans": 0, "trash": 0, "litter": 0,
			"ranger_known": false, "warm": false, "served_total": 0, "last_served": 0, "last_missed": 0,
			"since": {"days": 0, "drank": 0, "missed": 0}, "log": [], "beers": {}}

func stop(spot: String) -> Dictionary:
	return stops.get(spot, {})

func fridge_cans(spot: String) -> int:
	var n := 0
	for b in (stop(spot).get("fridge", {}) as Dictionary):
		n += int(stop(spot).fridge[b].cans)
	return n

func fridge_quality(spot: String) -> float:
	var n := 0
	var q := 0.0
	for b in (stop(spot).get("fridge", {}) as Dictionary):
		var e: Dictionary = stop(spot).fridge[b]
		n += int(e.cans)
		q += float(e.q) * int(e.cans)
	return q / n if n > 0 else 0.0

func trash_room(spot: String) -> int:
	var s := stop(spot)
	return int(s.get("trash_cans", 0)) * TRASH_CAN_HOLDS - int(s.get("trash", 0))

## `made`: with a solar fridge from your metal shop instead of paying for one.
func setup_block_reason(spot: String, made: bool = false) -> String:
	var sp := spot_def(spot)
	if sp.is_empty():
		return "No such spot."
	if not is_taproom(spot) and not is_connected_trail(str(sp.trail)):   # a path would give a secret taproom away
		return "Build a path to the %s first." % trail_name(str(sp.trail))
	if stops.has(spot):
		return "Already set up."
	var inv = get_node_or_null("/root/CraftingInventory")
	if not is_taproom(spot) and (inv == null or int(inv.get_count("oak_wood")) < STUMP_SEATS):   # a taproom has its logs + stumps
		return "Need %d oak logs for stump seats." % STUMP_SEATS
	if made:
		for k in MADE_FRIDGE:
			if inv == null or int(inv.get_count(k)) < int(MADE_FRIDGE[k]):
				return "You still need: %s." % _missing_text(MADE_FRIDGE)
		return ""
	var econ = get_node_or_null("/root/EconomyManager")
	if econ and not econ.can_afford(fridge_price(spot)):
		return ("Fixing up the OG's fridge costs $%d." if is_ogs(spot) else "A solar glass-door fridge costs $%d.") % int(fridge_price(spot))
	return ""

func _missing_text(parts: Dictionary) -> String:
	var inv = get_node_or_null("/root/CraftingInventory")
	var out: Array = []
	for k in parts:
		var short: int = int(parts[k]) - (int(inv.get_count(k)) if inv else 0)
		if short > 0:
			out.append("%d %s" % [short, CraftingRecipeDatabase.find_recipe("metal", k).display_name])
	return ", ".join(out)

## Would the fridge for this spot be the OG's half-built one?
func is_ogs(spot: String) -> bool:
	return is_taproom(spot) and not og_fridge_used

## The first secret taproom gets the OG's old fridge, for the price of some TLC.
func fridge_price(spot: String) -> float:
	return OG_FRIDGE_PRICE if is_ogs(spot) else FRIDGE_PRICE

func is_found(id: String) -> bool:
	return bool(found.get(id, false))

## You walked into a hidden clearing. True the first time.
func mark_found(id: String) -> bool:
	if not is_taproom(id) or is_found(id):
		return false
	found[id] = true
	_note("Found a hidden clearing: %s." % spot_name(id))
	changed.emit()
	return true

## Hide a solar fridge at this spot (+ stump seats, unless there's something to sit on already).
func setup_offgrid(spot: String, made: bool = false) -> String:
	var why := setup_block_reason(spot, made)
	if why != "":
		return why
	var econ = get_node_or_null("/root/EconomyManager")
	if made:
		for k in MADE_FRIDGE:
			get_node_or_null("/root/CraftingInventory").remove(k, int(MADE_FRIDGE[k]))
	elif econ:
		econ.spend_money(fridge_price(spot))
	if is_taproom(spot):
		found[spot] = true
	else:
		get_node_or_null("/root/CraftingInventory").remove("oak_wood", STUMP_SEATS)
	var ogs := is_ogs(spot) and not made
	if ogs:
		og_fridge_used = true
	stops[spot] = _new_stop(spot)
	stops[spot]["og"] = ogs   # the one covered in bird stickers
	_spend_minutes(60.0)
	_note("Hid a solar fridge at %s." % spot_name(spot))
	changed.emit()
	return ""

func add_trash_can(spot: String) -> String:
	if not stops.has(spot):
		return "Set up the spot first."
	if int(stops[spot].trash_cans) >= MAX_TRASH_CANS:
		return "That's plenty of trash cans."
	var econ = get_node_or_null("/root/EconomyManager")
	if econ and not econ.spend_money(TRASH_CAN_PRICE):
		return "A trash can costs $%d." % int(TRASH_CAN_PRICE)
	stops[spot]["trash_cans"] = int(stops[spot].trash_cans) + 1
	changed.emit()
	return ""

## The rounds: restock from what you carried, collect the jar, bag the litter + the
## trash to take home (what you can carry). Returns {stocked, cash, trash, litter, left} +
## what happened since the last visit {days, drank, missed, fans}.
func do_rounds(spot: String) -> Dictionary:
	var out := {"stocked": 0, "cash": 0.0, "trash": 0, "litter": 0, "left": 0, "days": 0, "drank": 0, "missed": 0, "fans": 0, "banked": 0.0}
	if not stops.has(spot):
		return out
	var s: Dictionary = stops[spot]
	var room: int = fridge_cap(spot) - fridge_cans(spot)
	for b in carried.keys():
		if room <= 0:
			break
		var e: Dictionary = carried[b]
		if str(e.get("pkg", "can")) == "bottle" and not is_taproom(spot):
			continue   # glass stays off the bare trail spots
		var n: int = mini(room, int(e.cans))
		var fe: Dictionary = s.fridge.get(b, {"cans": 0, "q": float(e.q)})
		fe["q"] = (float(fe.q) * int(fe.cans) + float(e.q) * n) / float(int(fe.cans) + n)
		fe["cans"] = int(fe.cans) + n
		fe["pkg"] = str(e.get("pkg", "can"))
		if e.has("bd"):
			fe["color"] = str(e.bd.get("label_color", ""))   # in case the recipe is gone later
		s.fridge[b] = fe
		e["cans"] = int(e.cans) - n
		if int(e.cans) <= 0:
			carried.erase(b)
		room -= n
		out.stocked = int(out.stocked) + n
	out.cash = float(s.cash)
	if float(s.cash) > 0.0:
		var econ = get_node_or_null("/root/EconomyManager")
		if econ:
			econ.add_money(float(s.cash))   # off the books: cash in a jar, not a sale
	s["cash"] = 0.0
	out.litter = mini(int(s.litter), TRASH_CARRY - bagged)
	bagged += int(out.litter)
	out.trash = mini(int(s.trash), TRASH_CARRY - bagged)
	bagged += int(out.trash)
	s["litter"] = int(s.litter) - int(out.litter)
	s["trash"] = int(s.trash) - int(out.trash)
	out.left = int(s.litter) + int(s.trash)
	out.merge(s.get("since", {}), true)
	s["since"] = {"days": 0, "drank": 0, "missed": 0, "fans": 0, "banked": 0.0}
	_spend_minutes(ROUNDS_MINUTES * (0.5 if spot_has_path(spot) else 1.0))
	changed.emit()
	return out

func take_down(spot: String) -> void:
	stops.erase(spot)
	changed.emit()

# ── The day ──────────────────────────────────────────────────────────────────

func _rng(salt: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	var tm = _tm()
	var day: int = int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0
	r.seed = hash("%s:%d:%d" % [salt, day, Engine.get_physics_frames()])
	return r

func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	var wm = get_node_or_null("/root/WeatherManager")
	var grey: bool = wm != null and wm.get("condition") != null and int(wm.condition) in [0, 4]
	grey_streak = grey_streak + 1 if grey else 0
	_charge_solar_day()
	_wear_day()
	for spot in stops.keys():
		simulate_spot_day(str(spot), _rng(str(spot)))
	curious_tonight = mini(CURIOUS_MAX, int(float(curious) / CURIOUS_PER_GUEST))
	curious -= curious_tonight * CURIOUS_PER_GUEST
	changed.emit()

## How many of the people who drink beer this good want to see where it's made (0..1).
static func curious_share(q: float) -> float:
	return clampf((q - 30.0) / 70.0, 0.0, 0.9)

## One day at an off-grid spot. Public so tests can drive it with a seeded rng.
func simulate_spot_day(spot: String, r: RandomNumberGenerator) -> void:
	if not stops.has(spot):
		return
	var s: Dictionary = stops[spot]
	var sp: Dictionary = spot_def(spot)
	var t: String = str(sp.trail)
	var td: Dictionary = TRAILS[t]
	var exposure: float = 1.0 if LegalTaproom.is_legal(self, spot) else spot_exposure(spot)   # it's on the trail map
	s["warm"] = grey_streak >= WARM_AFTER_GREY_DAYS and not LegalTaproom.has(self, spot, "solar")
	var visitors: int = int(round(hikers_today(t) * 0.35 * (0.6 + 0.4 * exposure) * (TAPROOM_GUESTS if is_taproom(spot) else 1.0) * LegalTaproom.crowd(self, spot)))
	var draft: Dictionary = LegalTaproom.pour(self, spot, visitors)
	var poured := int(draft.poured)
	var q: float = fridge_quality(spot)
	var cans: int = mini(visitors - poured, fridge_cans(spot))
	# take cans out of the fridge
	var left: int = cans
	var tips := 0.0            # bottles tip a little better
	var beers: Dictionary = s.get("beers", {})
	for b in s.fridge.keys():
		if left <= 0:
			break
		var n: int = mini(left, int(s.fridge[b].cans))
		tips += n * (BOTTLE_TIP if str(s.fridge[b].get("pkg", "can")) == "bottle" else 1.0)
		beers[b] = int(beers.get(b, 0)) + n
		s.fridge[b]["cans"] = int(s.fridge[b].cans) - n
		if int(s.fridge[b].cans) <= 0:
			s.fridge.erase(b)
		left -= n
	for b in draft.beers:
		beers[b] = int(beers.get(b, 0)) + int(draft.beers[b])
	var drank: int = cans + poured
	var missed: int = visitors - drank
	s["last_served"] = drank
	s["last_missed"] = missed
	s["served_total"] = int(s.served_total) + drank
	s["beers"] = beers
	var warm_mult: float = 0.5 if bool(s.warm) else 1.0
	var q_mult: float = 0.5 + q / 100.0
	# the better (and colder) the beer, the more of them want to see where it's made
	var fans: int = int(round(cans * curious_share(q) * warm_mult + float(draft.fans))) if is_taproom(spot) else 0
	curious += fans
	var since: Dictionary = s.get("since", {})
	s["since"] = {"days": int(since.get("days", 0)) + 1, "drank": int(since.get("drank", 0)) + drank,
			"missed": int(since.get("missed", 0)) + missed, "fans": int(since.get("fans", 0)) + fans, "banked": float(since.get("banked", 0.0))}
	s["fans_total"] = int(s.get("fans_total", 0)) + fans
	var days: Array = s.get("log", [])
	days.append({"day": _day(), "drank": drank, "missed": missed})
	s["log"] = days.slice(-LOG_DAYS)
	if is_taproom(spot) and cans > 0 and fridge_cans(spot) == 0:
		_note("The fridge at %s ran dry." % spot_name(spot))
	if is_taproom(spot):   # 75-quality cans leave TAPROOM_PAY on average
		s["cash"] = float(s.cash) + tips * TAPROOM_PAY * r.randf_range(0.8, 1.2) * warm_mult * q_mult / 1.25 + float(draft.cash)
	else:
		s["cash"] = float(s.cash) + tips * float(td.tip) * r.randf_range(0.6, 1.4) * warm_mult * q_mult
	var w: float = (float(cans) * warm_mult * q_mult + float(poured)) * float(td.word) - float(missed) * 0.5
	if is_taproom(spot):
		w *= TAPROOM_WORD
	word[t] = maxf(0.0, float(word.get(t, 0.0)) + w)
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep and brep.has_method("boost") and w > 0.0:
		brep.boost(minf(0.5, w * 0.01))
	# empties: some carried out, the rest in the trash if there's room, else on the ground
	var carry_out: int = int(round(cans * CARRY_OUT_SHARE))
	var rest: int = cans - carry_out
	var binned: int = mini(rest, maxi(0, trash_room(spot)))
	s["trash"] = int(s.trash) + binned
	s["litter"] = int(s.litter) + (rest - binned)
	LegalTaproom.close_up(self, spot)
	s["clean_days"] = int(s.get("clean_days", 0)) + 1 if int(s.litter) <= LITTER_OK else 0
	_ranger_visit(spot, r)

func _ranger_visit(spot: String, r: RandomNumberGenerator) -> void:
	var s: Dictionary = stops[spot]
	var sp: Dictionary = spot_def(spot)
	var visits := false
	if bool(s.ranger_known) or LegalTaproom.is_legal(self, spot):
		visits = r.randf() < RANGER_CHECKIN_CHANCE
	else:
		visits = r.randf() < RANGER_FIND_CHANCE * float(TRAILS[str(sp.trail)].ranger) * spot_exposure(spot)
	if visits:
		ranger_arrives(spot)

## The ranger walks up to this spot (found it, or checking in on one he knows).
func ranger_arrives(spot: String) -> void:
	if not stops.has(spot):
		return
	var s: Dictionary = stops[spot]
	if LegalTaproom.is_legal(self, spot):
		LegalTaproom.ranger_checks(self, spot)
	elif int(s.litter) > LITTER_OK:
		_ranger_report(spot)
	elif not bool(s.ranger_known):
		s["ranger_known"] = true
		_note("A ranger found your fridge at %s. It was tidy, so he let it be — but he knows it's there now." % spot_name(spot))

## Someone you told about a secret taproom posted it for everyone (SocialFeed). The ranger
## hears and comes to look; if the fridge survives that, a crowd helps itself, pays nothing
## and drops its empties. Clean up before he checks in again. Returns {hauled, taken}.
func word_got_out(spot: String) -> Dictionary:
	if not stops.has(spot) or LegalTaproom.is_legal(self, spot):
		return {"hauled": false, "taken": 0}   # no secret left to tell
	ranger_arrives(spot)
	if not stops.has(spot):
		changed.emit()
		return {"hauled": true, "taken": 0}
	var s: Dictionary = stops[spot]
	var taken := 0
	for b in s.fridge.keys():
		var n: int = mini(BLAB_CROWD - taken, int(s.fridge[b].cans))
		s.fridge[b]["cans"] = int(s.fridge[b].cans) - n
		if int(s.fridge[b].cans) <= 0:
			s.fridge.erase(b)
		taken += n
	s["litter"] = int(s.litter) + taken
	_note("A crowd found %s: %d beers gone, nothing in the jar, empties on the ground." % [spot_name(spot), taken])
	changed.emit()
	return {"hauled": false, "taken": taken}

func _ranger_report(spot: String) -> void:
	ranger_warnings += 1
	var msg := "A ranger reported the litter at %s and hauled the fridge away." % spot_name(spot)
	if ranger_warnings > 1:
		var econ = get_node_or_null("/root/EconomyManager")
		if econ:
			econ.spend_money(RANGER_FINE)
		msg += " Fined $%d." % int(RANGER_FINE)
	else:
		msg += " A warning this time."
	stops.erase(spot)
	_note(msg)
	_toast(msg)

# ── Walk-worn tracks (user 11-23) ────────────────────────────────────────────
# Paths come from WALKING. The forest floor is a grid of WEAR_CELL squares; each
# step wears the cell under you (twice as fast carrying something):
#   bent grass (folds the way you walked, springs back in a day or two) →
#   trampled → a worn DIRT track (15% faster; goes MUDDY + slow after rain).
# Stand on a dirt track and press T to GRAVEL it (or BOARDWALK it with oak
# planks) along the line you actually walked — 35% faster, never muddy, never
# grows back. Or COVER YOUR TRACKS: scatter brush to knock a stretch back to
# bent grass. Grass regrows every night (fast in spring/summer, barely in winter).
# Tracks are CLUES: the more worn the ground near a fridge spot, the easier hikers
# and the ranger find it; a worn track near the still raises moonshine suspicion
# every day. Popular fridge spots slowly get a hiker-worn track from the trail.
# SNOW: while it's snowing every step leaves a footprint until it melts — prints
# near the still overnight = suspicion. Vary your route so no one line wears in.
const FOREST_EXIT := Vector2(230.0, 5600.0)   # where the brewery's forest door is
const PATH_SPEED_MULT := 1.35                 # trails, connectors, gravel, boardwalk
const DIRT_SPEED_MULT := 1.15
const MUD_SPEED_MULT := 0.75
const WEAR_CELL := 40.0
const WEAR_STEP := 4.0                        # per step-tick walked over a cell
const BENT_AT := 6.0                         # one walk-through folds the grass
const TRAMPLED_AT := 40.0
const DIRT_AT := 75.0
const WEAR_MAX := 100.0
const REGROW := {0: 3.0, 1: 14.0, 2: 16.0, 3: 9.0}   # per night by TimeManager.Season (WINTER, SPRING, SUMMER, FALL)
const BENT_SPRINGBACK := 20.0                 # extra regrowth for barely-bent grass
## A path RESTS when nobody walks it (user 11-23): worn ground holds for REST_DAYS
## after the last footstep, then grows back a stage at a time. Gravel / boardwalk
## nobody uses gets weedy after SURFACE_WEEDY_DAYS and is reclaimed (back to a
## dirt track, which then rests like any other) after SURFACE_ABANDON_DAYS.
const REST_DAYS := 3
const SURFACE_WEEDY_DAYS := 14
const SURFACE_ABANDON_DAYS := 28
const COVER_MINUTES := 10.0
const COVER_RADIUS_CELLS := 2
const SURFACE_COST := {"gravel": {"item": "gravel", "per_cell": 1}, "boardwalk": {"item": "oak_wood", "per_cell": 1}}
const SURFACE_MINUTES_PER_CELL := 3.0
const TRACK_CELLS_MAX := 400
const TRACK_SIGNAL := {1: 0.05, 2: 0.15, 3: 0.3, 4: 0.4}   # exposure bonus by stage
const STILL_TRACK_SUSPICION := {1: 0.0, 2: 1.0, 3: 2.0, 4: 3.0}
const SNOW_PRINT_SUSPICION := 4.0
const HIKER_WEAR_PER_CAN := 1.5
const SNOW_PRINTS_MAX := 600

var wear: Dictionary = {}            # "cx,cy" → 0..100
var wear_dir: Dictionary = {}        # "cx,cy" → walk angle (degrees) — grass folds that way
var surface: Dictionary = {}         # "cx,cy" → "gravel" | "boardwalk"
var last_walked: Dictionary = {}     # "cx,cy" → the last day anyone walked it (you or hikers)
var snow_prints: Array = []          # [x, y, angle_deg]
var yard_prints: Array = []          # the same, in the brewery yard (yard_season.gd)
signal wear_changed                 # any of the worn ground may have changed
signal wear_changed_at(p: Vector2)   # just the ground right here (a step)

## Gravel connector from the forest door to a trail's trailhead.
static func connector_points(t: String) -> Array:
	var th: Vector2 = TRAILS[t].trailhead
	return [FOREST_EXIT, Vector2(FOREST_EXIT.x + 60, lerpf(FOREST_EXIT.y, th.y, 0.5)), th]

static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / WEAR_CELL), floori(p.y / WEAR_CELL))

static func cell_key(c: Vector2i) -> String:
	return "%d,%d" % [c.x, c.y]

static func cell_center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * WEAR_CELL, (c.y + 0.5) * WEAR_CELL)

static func key_cell(k: String) -> Vector2i:
	var parts := k.split(",")
	return Vector2i(int(parts[0]), int(parts[1]))

## 0 grass · 1 bent · 2 trampled · 3 dirt track · 4 gravel / boardwalk
func stage_at_cell(c: Vector2i) -> int:
	var k := cell_key(c)
	if surface.has(k):
		return 4
	var w := float(wear.get(k, 0.0))
	return 3 if w >= DIRT_AT else (2 if w >= TRAMPLED_AT else (1 if w >= BENT_AT else 0))

func stage_at(p: Vector2) -> int:
	return stage_at_cell(cell_of(p))

static func _closest_on(p: Vector2, poly: Array) -> Vector2:
	var best := Vector2.INF
	var bd := INF
	for i in poly.size() - 1:
		var c := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[i + 1])
		if c.distance_to(p) < bd:
			bd = c.distance_to(p)
			best = c
	return best

## On a trail (any) or a built connector?
func on_route(p: Vector2, slack: float = 30.0) -> bool:
	for t in TRAIL_ORDER:
		if _closest_on(p, TRAILS[t].path).distance_to(p) < slack:
			return true
		if bool(connected.get(t, false)) and trail_path(t).is_empty() and _closest_on(p, connector_points(t)).distance_to(p) < slack:
			return true
	return built_path_near(p, slack) != Vector2.INF

func is_muddy() -> bool:
	var wm = get_node_or_null("/root/WeatherManager")
	return wm != null and wm.get("condition") != null and int(wm.condition) == 0   # RAINY

func is_snowing() -> bool:
	var wm = get_node_or_null("/root/WeatherManager")
	return wm != null and wm.get("condition") != null and int(wm.condition) == 4   # SNOW

## Walking speed multiplier where the player is standing.
func speed_mult_at(p: Vector2) -> float:
	var ws: float = ForestGround.water_speed(p)   # wading / on a crossing (ForestGround)
	if ws > 0.0:
		return ws
	var st := stage_at(p)
	if st == 4 or on_route(p):
		return PATH_SPEED_MULT
	if st == 3:
		return MUD_SPEED_MULT if is_muddy() else DIRT_SPEED_MULT
	return ForestGround.ground_speed(p, is_muddy())   # tall grass, rock, mud … slow you down

## A step: wear the ground under the player (the forest controller calls this as
## you walk). Trails and surfaced cells don't wear.
func walk(p: Vector2, dir: Vector2, carrying: bool = false) -> void:
	if on_route(p):
		return
	var c := cell_of(p)
	var k := cell_key(c)
	last_walked[k] = _day()   # walking keeps a path from resting / weeding over
	if surface.has(k):
		return
	var gm: float = ForestGround.wear_mult(p)   # rock + water leave no track; tall grass + mud show it
	if gm <= 0.0:
		return
	var before := stage_at_cell(c)
	wear[k] = minf(WEAR_MAX, float(wear.get(k, 0.0)) + WEAR_STEP * (2.0 if carrying else 1.0) * gm)
	if dir.length() > 0.01:
		wear_dir[k] = int(round(rad_to_deg(dir.angle())))
	if stage_at_cell(c) != before:
		wear_changed_at.emit(p)

func add_snow_print(p: Vector2, dir: Vector2) -> void:
	snow_prints.append([p.x, p.y, int(round(rad_to_deg(dir.angle())))])
	if snow_prints.size() > SNOW_PRINTS_MAX:
		var old: Array = snow_prints.pop_front()
		wear_changed_at.emit(Vector2(float(old[0]), float(old[1])))
	wear_changed_at.emit(p)

func add_yard_print(p: Vector2, dir: Vector2) -> void:
	yard_prints.append([p.x, p.y, int(round(rad_to_deg(dir.angle())))])
	if yard_prints.size() > SNOW_PRINTS_MAX:
		yard_prints.pop_front()

## The connected run of dirt track (stage 3, not surfaced) under `p`, 8-way.
func track_cells(p: Vector2) -> Array:
	var start := cell_of(p)
	if stage_at_cell(start) != 3:
		return []
	var seen := {cell_key(start): true}
	var out: Array = [start]
	var i := 0
	while i < out.size() and out.size() < TRACK_CELLS_MAX:
		var c: Vector2i = out[i]
		i += 1
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var n: Vector2i = c + Vector2i(dx, dy)
				var nk := cell_key(n)
				if not seen.has(nk) and stage_at_cell(n) == 3:
					seen[nk] = true
					out.append(n)
	return out

func surface_block_reason(p: Vector2, kind: String) -> String:
	if not SURFACE_COST.has(kind):
		return "Can't build that."
	var cells := track_cells(p)
	if cells.is_empty():
		return "Wear a dirt track in first: walk the route until it's bare dirt."
	var need: int = cells.size() * int(SURFACE_COST[kind].per_cell)
	var inv = get_node_or_null("/root/CraftingInventory")
	var item: String = str(SURFACE_COST[kind].item)
	if inv == null or int(inv.get_count(item)) < need:
		return "Need %d %s for this %d-step track." % [need, item.replace("_", " "), cells.size()]
	return ""

## Gravel (or boardwalk) the whole worn track you're standing on.
func surface_track(p: Vector2, kind: String) -> String:
	var why := surface_block_reason(p, kind)
	if why != "":
		return why
	var cells := track_cells(p)
	get_node_or_null("/root/CraftingInventory").remove(str(SURFACE_COST[kind].item), cells.size() * int(SURFACE_COST[kind].per_cell))
	for c in cells:
		surface[cell_key(c)] = kind
		last_walked[cell_key(c)] = _day()
	_spend_minutes(cells.size() * SURFACE_MINUTES_PER_CELL)
	_note("Laid %s along a %d-step track." % [kind, cells.size()])
	wear_changed.emit()
	changed.emit()
	return ""

## Scatter brush over the tracks round you: back to bent grass, prints gone.
func cover_tracks(p: Vector2) -> String:
	var c0 := cell_of(p)
	var n := 0
	for dx in range(-COVER_RADIUS_CELLS, COVER_RADIUS_CELLS + 1):
		for dy in range(-COVER_RADIUS_CELLS, COVER_RADIUS_CELLS + 1):
			var k := cell_key(c0 + Vector2i(dx, dy))
			if not surface.has(k) and float(wear.get(k, 0.0)) > BENT_AT + 4.0:
				wear[k] = BENT_AT + 4.0
				n += 1
	var before := snow_prints.size()
	var keep: Array = []
	for sp in snow_prints:
		if Vector2(float(sp[0]), float(sp[1])).distance_to(p) > WEAR_CELL * (COVER_RADIUS_CELLS + 1):
			keep.append(sp)
	snow_prints = keep
	if n == 0 and before == snow_prints.size():
		return "Nothing to cover here."
	_spend_minutes(COVER_MINUTES)
	wear_changed.emit()
	return ""

func remove_surface(p: Vector2) -> String:
	var k := cell_key(cell_of(p))
	if not surface.has(k):
		return "No gravel or boardwalk here."
	surface.erase(k)
	wear[k] = DIRT_AT
	wear_changed.emit()
	return ""

## How much the ground near `pos` gives away: the most worn stage within `radius`.
func track_signal(pos: Vector2, radius: float = 110.0) -> int:
	var best := 0
	var c0 := cell_of(pos)
	var rc := int(ceil(radius / WEAR_CELL))
	for dx in range(-rc, rc + 1):
		for dy in range(-rc, rc + 1):
			var c: Vector2i = c0 + Vector2i(dx, dy)
			if cell_center(c).distance_to(pos) <= radius:
				best = maxi(best, stage_at_cell(c))
	return best

## Rounds go quicker when a gravel / boardwalk track reaches the spot.
func spot_has_path(spot: String) -> bool:
	return track_signal(spot_def(spot).pos) == 4

## How easy a fridge spot is to find (where it is + how worn the ground round it is).
func spot_exposure(spot: String) -> float:
	var at: Vector2 = spot_def(spot).pos
	var e := float(spot_def(spot).exposure) + ForestGround.cover_adj(at)   # brambles / tall grass hide it, a meadow doesn't
	return clampf(e + float(TRACK_SIGNAL.get(track_signal(at), 0.0)), 0.0, 1.0)

## Wear a line of cells (hikers beating a track from the trail to a busy spot).
func _wear_line(a: Vector2, b: Vector2, amount: float) -> void:
	var steps := int(ceil(a.distance_to(b) / (WEAR_CELL * 0.5)))
	var seen := {}
	for i in steps + 1:
		var p := a.lerp(b, float(i) / maxf(steps, 1))
		var k := cell_key(cell_of(p))
		if seen.has(k) or surface.has(k) or on_route(p, 20.0):
			continue
		seen[k] = true
		var gm: float = ForestGround.wear_mult(p)
		if gm <= 0.0:
			continue
		wear[k] = minf(WEAR_MAX, float(wear.get(k, 0.0)) + amount * gm)
		last_walked[k] = _day()
		wear_dir[k] = int(round(rad_to_deg((b - a).angle())))

## Overnight: worn ground / footprints near the still raise suspicion, the snow
## melts, grass regrows, and hikers wear tracks to the busy fridges.
func _wear_day() -> void:
	var tm = _tm()
	var season: int = int(tm.current_season) if tm and tm.get("current_season") != null else 1
	var grow: float = float(REGROW.get(season, 10.0))
	var msh = get_node_or_null("/root/MoonshineState")
	var st := track_signal(Moonshine.STILL_POS + Vector2(0, 60), 160.0)
	var sus: float = float(STILL_TRACK_SUSPICION.get(st, 0.0))
	if msh and msh.has_method("add_suspicion") and sus > 0.0:
		msh.add_suspicion(sus, "a worn track leads to the still")
	var near_prints := 0
	for sp in snow_prints:
		if Vector2(float(sp[0]), float(sp[1])).distance_to(Moonshine.STILL_POS) < 350.0:
			near_prints += 1
	if near_prints >= 3 and msh and msh.has_method("add_suspicion"):
		msh.add_suspicion(SNOW_PRINT_SUSPICION, "footprints in the snow lead to the still")
	if not is_snowing():
		snow_prints.clear()
		yard_prints.clear()
	var today := _day()
	# abandoned gravel / boardwalk is reclaimed — back to a dirt track
	for k in surface.keys():
		if today - int(last_walked.get(k, today)) >= SURFACE_ABANDON_DAYS:
			surface.erase(k)
			wear[k] = DIRT_AT
			last_walked[k] = today - REST_DAYS   # starts resting straight away
	for k in wear.keys():
		var w := float(wear[k])
		var idle: int = today - int(last_walked.get(k, today - REST_DAYS))
		if w >= TRAMPLED_AT and idle < REST_DAYS:
			continue   # still in use — a worn path holds
		w -= (grow + (BENT_SPRINGBACK if w < TRAMPLED_AT else 0.0)) * ForestGround.regrow_mult(cell_center(key_cell(str(k))))
		if w <= 0.5:
			wear.erase(k)
			wear_dir.erase(k)
			last_walked.erase(k)
		else:
			wear[k] = w
	for spot in stops:
		var served := int(stops[spot].get("last_served", 0))
		if served > 0 and (not is_taproom(str(spot)) or LegalTaproom.is_legal(self, str(spot))):   # secret taproom guests slip in quietly: no track to follow
			var sp_pos: Vector2 = spot_def(spot).pos
			var from := _closest_on(sp_pos, TRAILS[str(spot_def(spot).trail)].path)
			_wear_line(from, sp_pos, served * HIKER_WEAR_PER_CAN)
	wear_changed.emit()

## Old saves had button-built "paths" — turn them into gravel along their line.
func _stamp_legacy_paths(old: Dictionary) -> void:
	for k in old:
		var pts: Array = old[k]
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var steps := int(ceil(a.distance_to(b) / (WEAR_CELL * 0.5)))
			for j in steps + 1:
				var lk := cell_key(cell_of(a.lerp(b, float(j) / maxf(steps, 1))))
				surface[lk] = "gravel"
				last_walked[lk] = _day()

# ── Paths you build anywhere (user 12-23) ────────────────────────────────────
# From the T menu, wherever you stand: straight to a water source or a trail, or from
# a marker you've put down to where you are now. path_router.gd finds the way round
# trees and rocks; a footbridge goes in at each creek. A path to a water source starts
# from the nearest path of yours that already reaches the brewery, or the forest door.
# The pipe from a spring runs along those paths, all the way back.
const PATH_STEP := 40.0                   # px of path one gravel covers
const PATH_MINUTES_PER_STEP := 1.0
const BRIDGE_WOOD := 8                    # oak per footbridge on the way
const BRIDGE_MINUTES := 30.0
const PATH_JOIN := 46.0                   # paths this close run into each other
const SPRING_FOOT := Vector2(0, 62)       # where a path meets the water
const SPRING_NEAR := 110.0
const PATH_MIN := 60.0
## The paint on each water's pipe and signs (tools/blender/forest_water/build.py PAINT).
const PIPE_PAINT := {"round": Color("#8a4fd0"), "soft": Color("#2f9be8"), "gypsum": Color("#f0b81e")}
const ROUTER := "res://scripts/forest/path_router.gd"

var built_paths: Array = []          # [{kind: "water" | "trail" | "free", to, pts: [x, y, x, y …]}]
var pipe_routes: Dictionary = {}     # water → [x, y, …] from the spring to the brewery
var cave_piped: Dictionary = {}      # water → true: this pipe runs up through the cave
var reached: Dictionary = {}         # trail → true: a path of yours runs into it (worked out, not saved)
var path_marker: Vector2 = Vector2.INF
var _paths_from_before := false      # a save from before paths bent round trees
var _path_cells: Dictionary = {}     # wear cell → [points of built paths in it]
var _net: AStar2D = null             # every path + trail, joined up; point 0 = the forest door
var _net_spring: Dictionary = {}     # water → its point in _net (-1 = no path there)

static func pack_points(pts: PackedVector2Array) -> Array:
	var out: Array = []
	for p in pts:
		out.append(int(round(p.x)))
		out.append(int(round(p.y)))
	return out

static func unpack_points(a: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, a.size() - 1, 2):
		out.append(Vector2(float(a[i]), float(a[i + 1])))
	return out

## The built path that connects trail `t` (empty = none).
func trail_path(t: String) -> PackedVector2Array:
	for b in built_paths:
		if str(b.kind) == "trail" and str(b.to) == t:
			return unpack_points(b.pts)
	return PackedVector2Array()

## The closest point of a built path within `r` of `p`, or INF.
func built_path_near(p: Vector2, r: float) -> Vector2:
	var best := Vector2.INF
	var bd := r
	var c0 := cell_of(p)
	var n := int(ceil(r / WEAR_CELL))
	for dx in range(-n, n + 1):
		for dy in range(-n, n + 1):
			for q in _path_cells.get(c0 + Vector2i(dx, dy), []):
				if p.distance_to(q) < bd:
					bd = p.distance_to(q)
					best = q
	return best

func _paths_changed() -> void:
	load(ROUTER).forget()
	ForestGround._crossings_ready = false
	_path_cells.clear()
	for b in built_paths:
		for p in load(ROUTER).resample(unpack_points(b.pts), 15.0):
			var c := cell_of(p)
			if not _path_cells.has(c):
				_path_cells[c] = []
			_path_cells[c].append(p)
	_build_network()

func _build_network() -> void:
	_net = AStar2D.new()
	_net.add_point(0, FOREST_EXIT)
	var lines: Array = []
	for b in built_paths:
		lines.append({"pts": unpack_points(b.pts), "w": 1.0})
	for t in TRAIL_ORDER:
		lines.append({"pts": PackedVector2Array(TRAILS[t].path), "w": 2.0, "trail": t})
		if bool(connected.get(t, false)) and trail_path(t).is_empty():
			lines.append({"pts": PackedVector2Array(connector_points(t)), "w": 1.0})
	var id := 1
	var cells: Dictionary = {cell_of(FOREST_EXIT): [[0, -1]]}   # wear cell → [[point, line]]
	var trail_ids: Dictionary = {}
	for li in lines.size():
		var pts: PackedVector2Array = load(ROUTER).resample(lines[li].pts, 30.0)
		for i in pts.size():
			_net.add_point(id, pts[i], lines[li].w)
			if i > 0:
				_net.connect_points(id - 1, id)
			var c := cell_of(pts[i])
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					for o in cells.get(c + Vector2i(dx, dy), []):
						if int(o[1]) != li and _net.get_point_position(int(o[0])).distance_to(pts[i]) < PATH_JOIN:
							_net.connect_points(int(o[0]), id)
			if not cells.has(c):
				cells[c] = []
			cells[c].append([id, li])
			if lines[li].has("trail"):
				trail_ids[lines[li].trail] = id
			id += 1
	reached = {}
	for t in trail_ids:
		if not _net.get_id_path(0, int(trail_ids[t])).is_empty():
			reached[t] = true
	_net_spring = {}
	for w in SPRINGS:
		var at: Vector2 = (SPRINGS[w].pos as Vector2) + SPRING_FOOT
		var near := _net.get_closest_point(at)
		_net_spring[w] = near if _net.get_point_position(near).distance_to(at) < SPRING_NEAR else -1

## Paths join the brewery to this spring?
func spring_linked(w: String) -> bool:
	return not network_route(w).is_empty()

## Along your paths from the spring back to the forest door (empty = no path there yet).
func network_route(w: String) -> PackedVector2Array:
	var id: int = int(_net_spring.get(w, -1)) if _net else -1
	if id < 0:
		return PackedVector2Array()
	return _net.get_point_path(id, 0)

## The new path needed to join `at` up with the brewery: from a path of yours that
## already gets there (or the forest door) to `at`. Empty = no way through.
func _route_to_network(at: Vector2) -> PackedVector2Array:
	var pts: PackedVector2Array = load(ROUTER).route(at, FOREST_EXIT)
	var out := PackedVector2Array()
	for p in pts:
		out.append(p)
		var q := built_path_near(p, 24.0)
		if q != Vector2.INF and _reaches_door(q):
			out.append(q)
			break
	out.reverse()
	if out.size() > 2 and out[0].distance_to(FOREST_EXIT) < PATH_JOIN:
		out[0] = FOREST_EXIT
	return out

func _reaches_door(p: Vector2) -> bool:
	return _net != null and not _net.get_id_path(_net.get_closest_point(p), 0).is_empty()

## What a path would take: {pts, kind, to, gravel, wood, minutes, bridges, why}.
func _plan(pts: PackedVector2Array, kind: String, to: String) -> Dictionary:
	var length := polyline_length(Array(pts))
	var bridges: int = ForestGround.new_bridges(pts)
	var steps := tiles_for_length(length)
	var plan := {"pts": pts, "kind": kind, "to": to, "gravel": steps, "wood": bridges * BRIDGE_WOOD, "bridges": bridges,
			"minutes": steps * PATH_MINUTES_PER_STEP + bridges * BRIDGE_MINUTES, "why": ""}
	var inv = get_node_or_null("/root/CraftingInventory")
	if pts.is_empty():
		plan.why = "No way through from here. Try somewhere more open."
	elif inv == null or int(inv.get_count("gravel")) < steps or int(inv.get_count("oak_wood")) < int(plan.wood):
		plan.why = "Need %s." % path_cost_text(plan)
	return plan

static func path_cost_text(plan: Dictionary) -> String:
	var t := "%d gravel" % int(plan.gravel)
	if int(plan.wood) > 0:
		t += ", %d oak wood for %s" % [int(plan.wood), "a footbridge" if int(plan.bridges) == 1 else "%d footbridges" % int(plan.bridges)]
	return t

static func minutes_text(m: float) -> String:
	return "%d min" % int(m) if m < 90.0 else "%.1f h" % (m / 60.0)

func plan_path_to_spring(w: String) -> Dictionary:
	if spring_linked(w):
		return {"why": "Your path already reaches it."}
	return _plan(_route_to_network((SPRINGS[w].pos as Vector2) + SPRING_FOOT), "water", w)

## From the marker to `to`. The ends run into a path, trail, spring or the door close by.
func plan_path_from_marker(to: Vector2) -> Dictionary:
	if path_marker == Vector2.INF:
		return {"why": "Put a marker down first."}
	if path_marker.distance_to(to) < PATH_MIN:
		return {"why": "Walk to where the path should end."}
	var a := _snap_end(path_marker)
	var b := _snap_end(to)
	var pts: PackedVector2Array = load(ROUTER).route(a, b)
	if not pts.is_empty():
		if pts[0].distance_to(a) < PATH_JOIN and a != path_marker:
			pts.insert(0, a)
		if pts[pts.size() - 1].distance_to(b) < PATH_JOIN and b != to:
			pts.append(b)
	return _plan(pts, "free", "")

func _snap_end(p: Vector2) -> Vector2:
	if p.distance_to(FOREST_EXIT) < 120.0:
		return FOREST_EXIT
	for w in SPRINGS:
		if p.distance_to(SPRINGS[w].pos) < 170.0:
			return (SPRINGS[w].pos as Vector2) + SPRING_FOOT
	var q := built_path_near(p, 70.0)
	if q != Vector2.INF:
		return q
	for t in TRAIL_ORDER:
		var c := _closest_on(p, TRAILS[t].path)
		if c.distance_to(p) < 70.0:
			return c
	return p

func set_path_marker(p: Vector2) -> void:
	path_marker = p
	changed.emit()

func _add_path(pts: PackedVector2Array, kind: String, to: String) -> void:
	if pts.size() >= 2:
		built_paths.append({"kind": kind, "to": to, "pts": pack_points(pts)})
	_paths_changed()

## Pay for a plan (plan_path_to_spring / plan_path_from_marker) and build it.
func build_path(plan: Dictionary) -> String:
	if str(plan.why) != "":
		return str(plan.why)
	var inv = get_node_or_null("/root/CraftingInventory")
	inv.remove("gravel", int(plan.gravel))
	if int(plan.wood) > 0:
		inv.remove("oak_wood", int(plan.wood))
	var before := reached.duplicate()
	_add_path(plan.pts, str(plan.kind), str(plan.to))
	if str(plan.kind) == "free":
		path_marker = Vector2.INF
	_spend_minutes(float(plan.minutes))
	_note("Built a path to the %s." % str(SPRINGS[plan.to].name) if str(plan.kind) == "water" else "Built a path through the forest.")
	for t in reached:
		if not before.has(t):
			_note("Your paths reach the %s now." % trail_name(str(t)))
	changed.emit()
	return ""

func _path_at(p: Vector2) -> int:
	for i in built_paths.size():
		if _closest_on(p, Array(unpack_points(built_paths[i].pts))).distance_to(p) < 34.0:
			return i
	return -1

func remove_path_block_reason(p: Vector2) -> String:
	var i := _path_at(p)
	if i < 0:
		return "No path of yours here."
	if str(built_paths[i].kind) == "trail":
		return "The way to the %s stays." % trail_name(str(built_paths[i].to))
	var others: Array = []
	for j in built_paths.size():
		if j != i:
			others.append(Array(unpack_points(built_paths[j].pts)))
	var alone: Array = []   # the stretch of it no other path shares
	for q in unpack_points(built_paths[i].pts):
		if not others.any(func(o): return _closest_on(q, o).distance_to(q) < 30.0):
			alone.append(q)
	for w in pipe_routes:
		var line := Array(unpack_points(pipe_routes[w]))
		var along := 0   # a pipe that only crosses it touches a point or two
		for q in alone:
			if line.size() > 1 and _closest_on(q, line).distance_to(q) < 12.0:
				along += 1
		if along >= 3:
			return "%s's pipe runs along this path." % Waters.water_name(str(w))
	return ""

## Take up the whole path you're standing on. The gravel comes back.
func remove_path(p: Vector2) -> String:
	var why := remove_path_block_reason(p)
	if why != "":
		return why
	var i := _path_at(p)
	var back := tiles_for_length(polyline_length(Array(unpack_points(built_paths[i].pts))))
	built_paths.remove_at(i)
	get_node_or_null("/root/CraftingInventory").add("gravel", back)
	_paths_changed()
	_spend_minutes(back * PATH_MINUTES_PER_STEP)
	changed.emit()
	return ""

## Saves from before 12-23 had straight connectors and pipes that cut through trees: lay
## them again round the trees, free. The forest scene calls this once its trees stand.
func reroute_old_paths() -> void:
	if not _paths_from_before:
		return
	_paths_from_before = false
	for t in TRAIL_ORDER:
		if bool(connected.get(t, false)) and trail_path(t).is_empty():
			_add_path(_route_to_network(TRAILS[t].trailhead), "trail", t)
	for w in SPRINGS:
		if not bool(piped.get(w, false)):
			continue
		if not bool(connected.get(str(SPRINGS[w].trail), false)):
			cave_piped[w] = true   # a forest pipe needed the trail's path: this one came up through the cave
			continue
		if not spring_linked(w):
			_add_path(_route_to_network((SPRINGS[w].pos as Vector2) + SPRING_FOOT), "water", w)
		pipe_routes[w] = pack_points(network_route(w))
	changed.emit()

## Which water's pipe runs here ("" = none)?
func pipe_near(p: Vector2, r: float = 46.0) -> String:
	if built_path_near(p, r + 40.0) == Vector2.INF:
		return ""
	for w in pipe_routes:
		var line := Array(unpack_points(pipe_routes[w]))
		if line.size() > 1 and _closest_on(p, line).distance_to(p) < r:
			return str(w)
	return ""

# ── Springs → the brewery's Water Station ────────────────────────────────────

func pipe_block_reason(w: String) -> String:
	if not SPRINGS.has(w):
		return "No spring."
	if bool(piped.get(w, false)):
		return "Already piped to the brewery."
	var sp: Dictionary = SPRINGS[w]
	if not spring_linked(w):
		return "Build a path to the %s first." % str(sp.name)
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or int(inv.get_count("pipe")) < int(sp.pipe):
		return "Need %d ft of pipe (metal shop)." % int(sp.pipe)
	return ""

func lay_pipe(w: String) -> String:
	var why := pipe_block_reason(w)
	if why != "":
		return why
	var sp: Dictionary = SPRINGS[w]
	get_node_or_null("/root/CraftingInventory").remove("pipe", int(sp.pipe))
	piped[w] = true
	pipe_routes[w] = pack_points(network_route(w))
	var ws = get_node_or_null("/root/WaterState")
	if ws and ws.has_method("connect_source"):
		ws.connect_source(w)
	_spend_minutes(float(sp.minutes))
	_note("Piped %s back to the brewery." % str(sp.name))
	changed.emit()
	return ""

## (user 12-02) A forest water that comes up in the cave (CaveState.FOREST_SPRINGS)
## can be piped to the brewery UP THROUGH THE CAVE — no forest path needed, but
## a longer run of pipe up the shafts. Same water, same `piped` flag, same pump.
const CAVE_PIPE := {"round": {"pipe": 40, "minutes": 360}, "soft": {"pipe": 80, "minutes": 480}}

func cave_pipe_block_reason(w: String) -> String:
	if not CAVE_PIPE.has(w):
		return "No way to pipe that from the cave."
	if bool(piped.get(w, false)):
		return "Already piped to the brewery."
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or not cs.cave_spring_found(w):
		return "Find it in the cave first."
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or int(inv.get_count("pipe")) < int(CAVE_PIPE[w].pipe):
		return "Need %d ft of pipe (metal shop)." % int(CAVE_PIPE[w].pipe)
	return ""

func lay_cave_pipe(w: String) -> String:
	var why := cave_pipe_block_reason(w)
	if why != "":
		return why
	get_node_or_null("/root/CraftingInventory").remove("pipe", int(CAVE_PIPE[w].pipe))
	piped[w] = true
	cave_piped[w] = true
	var ws = get_node_or_null("/root/WaterState")
	if ws and ws.has_method("connect_source"):
		ws.connect_source(w)
	_spend_minutes(float(CAVE_PIPE[w].minutes))
	_note("Piped %s to the brewery up through the cave." % str(SPRINGS[w].name))
	changed.emit()
	return ""

# ── Pumps ────────────────────────────────────────────────────────────────────

func _now_min() -> float:
	var tm = _tm()
	if tm == null:
		return 0.0
	var day: int = int(tm.total_day_count()) if tm.has_method("total_day_count") else 0
	return float(day) * 1440.0 + float(tm.get("minute_of_day") if tm.get("minute_of_day") != null else 0.0)

func pump(w: String) -> Dictionary:
	return pumps.get(w, {})

## (12-11) Starter battery-pump kits (CraftingInventory) — a new game gets
## enough pipe + pumps to bring the farthest water home without spending.
const PUMP_KIT_ITEM := "water_pump_kit"
func pump_kits() -> int:
	var inv = get_node_or_null("/root/CraftingInventory")
	return int(inv.get_count(PUMP_KIT_ITEM)) if inv else 0

func pump_block_reason(w: String, kind: String) -> String:
	if not bool(piped.get(w, false)):
		return "Lay the pipe first."
	if pumps.has(w):
		return "There's already a pump here."
	if not PUMPS.has(kind):
		return "No such pump."
	if kind == "battery" and pump_kits() > 0:
		return ""   # a starter pump kit from the barn
	var econ = get_node_or_null("/root/EconomyManager")
	if econ and not econ.can_afford(float(PUMPS[kind].price)):
		return "A %s costs $%d." % [str(PUMPS[kind].name).to_lower(), int(PUMPS[kind].price)]
	return ""

func install_pump(w: String, kind: String) -> String:
	var why := pump_block_reason(w, kind)
	if why != "":
		return why
	var inv_k = get_node_or_null("/root/CraftingInventory")
	var used_kit := false
	if kind == "battery" and inv_k and inv_k.remove(PUMP_KIT_ITEM, 1):
		used_kit = true   # free — one of the starter pump kits
	else:
		var econ0 = get_node_or_null("/root/EconomyManager")
		if econ0:
			econ0.spend_money(float(PUMPS[kind].price))
	# Starter pump kits go in already running so a new game can fill water immediately.
	var started_on: bool = kind == "battery" and used_kit
	pumps[w] = {"kind": kind, "on": started_on, "charge": 100.0, "last_min": _now_min(),
			"scheduled": false, "schedule": DEFAULT_SCHEDULE.duplicate()}
	_spend_minutes(45.0)
	_note("Put a %s on the %s." % [str(PUMPS[kind].name).to_lower(), str(SPRINGS[w].name)])
	changed.emit()
	return ""

func _scheduled_on_at(p: Dictionary, minute_abs: float) -> bool:
	var h := int(fposmod(minute_abs, 1440.0) / 60.0)
	var on_h := int((p.get("schedule", DEFAULT_SCHEDULE) as Dictionary).get("on", 6))
	var off_h := int((p.get("schedule", DEFAULT_SCHEDULE) as Dictionary).get("off", 10))
	return h >= on_h and h < off_h if on_h <= off_h else (h >= on_h or h < off_h)

## Run a battery pump's clock forward to now: it drains while it's on (by hand or by timer).
func _tick_pump(w: String) -> void:
	if not pumps.has(w):
		return
	var p: Dictionary = pumps[w]
	var now := _now_min()
	var last := float(p.get("last_min", now))
	p["last_min"] = now
	if str(p.kind) != "battery" or now <= last:
		return
	var t := last
	var steps := 0
	while t < now and steps < 24 * 60:   # hour chunks, capped (a long absence just drains it flat)
		var chunk := minf(60.0, now - t)
		var running: bool = _scheduled_on_at(p, t) if bool(p.scheduled) else bool(p.on)
		if running:
			p["charge"] = maxf(0.0, float(p.charge) - BATTERY_DRAIN_PER_HOUR * chunk / 60.0)
		t += chunk
		steps += 1
	if float(p.charge) <= 0.0:
		p["on"] = false

func pump_charge(w: String) -> float:
	_tick_pump(w)
	return float(pump(w).get("charge", 0.0))

## Is this pump running right now?
func pump_running(w: String) -> bool:
	if not pumps.has(w):
		return false
	_tick_pump(w)
	var p: Dictionary = pumps[w]
	if float(p.charge) <= 0.0:
		return false
	if str(p.kind) == "solar":
		return true   # runs on demand off its bank — always ready
	return _scheduled_on_at(p, _now_min()) if bool(p.scheduled) else bool(p.on)

## Water reaches the brewery from this source (town tap always does).
func is_flowing(w: String) -> bool:
	if w == "city":
		return true
	if not bool(piped.get(w, false)):
		return true   # not one of ours (e.g. the cave): its own system decides
	return pump_running(w)

func flow_block_reason(w: String) -> String:
	if is_flowing(w):
		return ""
	if not pumps.has(w):
		return "%s has no pump yet — put one at the spring." % str(SPRINGS[w].name)
	if float(pump(w).charge) <= 0.0:
		return "The %s pump's battery is flat." % str(SPRINGS[w].name)
	return "The %s pump is switched off — turn it on at the spring%s." % [str(SPRINGS[w].name), " or set its timer on the computer" if has_timer else ""]

## Called when the Water Station fills a tank from this water.
func on_tank_fill(w: String) -> void:
	if pumps.has(w) and str(pumps[w].kind) == "solar":
		pumps[w]["charge"] = maxf(0.0, float(pumps[w].charge) - FILL_DRAIN)
		changed.emit()

func set_pump_on(w: String, on: bool) -> String:
	if not pumps.has(w):
		return "No pump here."
	_tick_pump(w)
	var p: Dictionary = pumps[w]
	if str(p.kind) == "solar":
		return "The solar pump runs by itself when you fill."
	if on and float(p.charge) <= 0.0:
		return "The battery's flat — swap it first."
	p["on"] = on
	p["scheduled"] = false   # switching by hand takes it off the timer
	changed.emit()
	return ""

## A solar bank with spare charge (≥ SOLAR_SHARE) that can charge a battery.
func _solar_donor() -> String:
	for k in pumps:
		if str(pumps[k].kind) == "solar" and float(pumps[k].charge) >= SOLAR_SHARE:
			return str(k)
	return ""

func swap_battery(w: String) -> String:
	if not pumps.has(w) or str(pumps[w].kind) != "battery":
		return "Only battery pumps take a battery."
	_tick_pump(w)
	var donor := _solar_donor()
	var how := ""
	if donor != "":
		pumps[donor]["charge"] = float(pumps[donor].charge) - SOLAR_SHARE
		how = "charged from your solar bank at %s" % str(SPRINGS[donor].name)
	else:
		var econ = get_node_or_null("/root/EconomyManager")
		if econ and not econ.spend_money(SWAP_PRICE):
			return "A charged battery costs $%d." % int(SWAP_PRICE)
		how = "a charged battery from town ($%d)" % int(SWAP_PRICE)
	pumps[w]["charge"] = 100.0
	_spend_minutes(SWAP_MINUTES)
	changed.emit()
	return "Swapped in %s." % how

func buy_timer() -> String:
	if has_timer:
		return "You already have the Pump Timer."
	var econ = get_node_or_null("/root/EconomyManager")
	if econ and not econ.spend_money(TIMER_PRICE):
		return "The Pump Timer costs $%d." % int(TIMER_PRICE)
	has_timer = true
	changed.emit()
	return ""

func set_schedule(w: String, on_hour: int, off_hour: int, enabled: bool = true) -> String:
	if not has_timer:
		return "Buy the Pump Timer upgrade first."
	if not pumps.has(w) or str(pumps[w].kind) != "battery":
		return "Only battery pumps need a timer."
	_tick_pump(w)
	pumps[w]["schedule"] = {"on": clampi(on_hour, 0, 23), "off": clampi(off_hour, 0, 24)}
	pumps[w]["scheduled"] = enabled
	changed.emit()
	return ""

func pump_status_text(w: String) -> String:
	if not pumps.has(w):
		return "no pump"
	var p: Dictionary = pumps[w]
	var ch := int(round(pump_charge(w)))
	if str(p.kind) == "solar":
		return "solar · bank %d%% · %s" % [ch, "ready" if ch > 0 else "flat — needs sun"]
	var mode := "timer %02d:00–%02d:00" % [int(p.schedule.on), int(p.schedule.off)] if bool(p.scheduled) else ("ON" if bool(p.on) else "off")
	return "battery · %d%% · %s%s" % [ch, mode, " (running)" if pump_running(w) else ""]

func _charge_solar_day() -> void:
	var wm = get_node_or_null("/root/WeatherManager")
	var cond: int = int(wm.condition) if wm and wm.get("condition") != null else 1
	for k in pumps:
		_tick_pump(str(k))
		if str(pumps[k].kind) == "solar":
			pumps[k]["charge"] = minf(100.0, float(pumps[k].charge) + float(SOLAR_DAILY.get(cond, 60.0)))

# ── Save ─────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"connected": connected.duplicate(), "stops": stops.duplicate(true), "carried": carried.duplicate(true),
			"word": word.duplicate(), "ranger_warnings": ranger_warnings, "grey_streak": grey_streak,
			"piped": piped.duplicate(), "news": news.duplicate(),
			"found": found.duplicate(), "og_fridge_used": og_fridge_used, "bagged": bagged,
			"curious": curious, "curious_tonight": curious_tonight,
			"pumps": pumps.duplicate(true), "has_timer": has_timer, "wear": wear.duplicate(), "wear_dir": wear_dir.duplicate(), "surface": surface.duplicate(),
			"last_walked": last_walked.duplicate(),
			"built_paths": built_paths.duplicate(true), "pipe_routes": pipe_routes.duplicate(true), "cave_piped": cave_piped.duplicate(),
			"path_marker": [] if path_marker == Vector2.INF else [path_marker.x, path_marker.y],
			"snow_prints": snow_prints.duplicate(true), "yard_prints": yard_prints.duplicate(true)}

func load_save_data(d: Dictionary) -> void:
	connected = (d.get("connected", {}) as Dictionary).duplicate()
	stops = (d.get("stops", {}) as Dictionary).duplicate(true)
	carried = (d.get("carried", {}) as Dictionary).duplicate(true)
	word = (d.get("word", {}) as Dictionary).duplicate()
	found = (d.get("found", {}) as Dictionary).duplicate()
	og_fridge_used = bool(d.get("og_fridge_used", false))
	bagged = int(d.get("bagged", 0))
	if og_fridge_used:   # saved before the OG's fridge had its bird stickers: it's the first taproom's
		var rooms: Array = stops.keys().filter(func(k): return is_taproom(str(k)))
		if not rooms.is_empty() and rooms.all(func(k): return not stops[k].has("og")):
			stops[rooms[0]]["og"] = true
	curious = int(d.get("curious", 0))
	curious_tonight = int(d.get("curious_tonight", 0))
	ranger_warnings = int(d.get("ranger_warnings", 0))
	grey_streak = int(d.get("grey_streak", 0))
	piped = (d.get("piped", {}) as Dictionary).duplicate()
	pumps = (d.get("pumps", {}) as Dictionary).duplicate(true)
	has_timer = bool(d.get("has_timer", false))
	wear = (d.get("wear", {}) as Dictionary).duplicate()
	wear_dir = (d.get("wear_dir", {}) as Dictionary).duplicate()
	surface = (d.get("surface", {}) as Dictionary).duplicate()
	last_walked = (d.get("last_walked", {}) as Dictionary).duplicate()
	snow_prints = (d.get("snow_prints", []) as Array).duplicate(true)
	yard_prints = (d.get("yard_prints", []) as Array).duplicate(true)
	built_paths = (d.get("built_paths", []) as Array).duplicate(true)
	pipe_routes = (d.get("pipe_routes", {}) as Dictionary).duplicate(true)
	cave_piped = (d.get("cave_piped", {}) as Dictionary).duplicate()
	var pm: Array = d.get("path_marker", [])
	path_marker = Vector2(float(pm[0]), float(pm[1])) if pm.size() == 2 else Vector2.INF
	_paths_from_before = not d.has("built_paths")
	_paths_changed()
	if d.get("paths") is Dictionary:
		_stamp_legacy_paths(d["paths"])   # old button-built paths → gravel
	news = (d.get("news", []) as Array).duplicate()
	changed.emit()

func reset() -> void:
	connected = {}
	stops = {}
	carried = {}
	word = {}
	found = {}
	og_fridge_used = false
	bagged = 0
	curious = 0
	curious_tonight = 0
	ranger_warnings = 0
	grey_streak = 0
	piped = {}
	built_paths = []
	pipe_routes = {}
	cave_piped = {}
	path_marker = Vector2.INF
	_paths_from_before = false
	_paths_changed()
	news = []
	pumps = {}
	has_timer = false
	wear = {}
	wear_dir = {}
	surface = {}
	last_walked = {}
	snow_prints = []
	yard_prints = []
	changed.emit()
	wear_changed.emit()

func _day() -> int:
	var tm = _tm()
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0

## Days since anyone walked this cell (for the "resting" / weedy look).
func idle_days(k: String) -> int:
	return _day() - int(last_walked.get(k, _day()))

## Gravel / boardwalk nobody's used for a while — weeds poking through.
func surface_weedy(k: String) -> bool:
	return surface.has(k) and idle_days(k) >= SURFACE_WEEDY_DAYS
