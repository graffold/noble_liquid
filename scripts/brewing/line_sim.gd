# line_sim.gd — a bottling / canning line the player laid out themselves (OwnLine): what
# every machine and belt on it is doing.
#
# Pure logic on a plain Dictionary (saved with the line, FixtureMover.packaging_lines[…]["own"]),
# so the floor and the tests run the very same line.
#
#   pallet → unload table → BELT 0 → filler (purge heads → fill heads → crowners: a row at a time)
#          → BELT 1 → labeler (one at a time) → BELT 2 → packing table (sixes, then cases)
#
# The puzzle is keeping the filler busy. Machines work at different speeds and in different
# sized bites, so the belts between them have to hold what's waiting. The slowest machine
# sets the pace; speed it up and another one becomes the slowest. A belt holds more when it's
# longer or wide, or has a round table on it. BELT 0 also has to come down from the pallet's
# top layer to the filler, one of the ways in DROPS.
#
# The other half of the puzzle is people. Hand jobs only get done while someone's standing there
# (own["crew"], own["jobs"]), and whoever has two jobs has to walk between them, so the line can
# run no faster than its people. Closer machines, a U-turn or better machines need fewer of them.
#
# One bottle or can on the belt stands for a whole case of them: the game's clock runs 96
# times faster than ours, so real ones would be a blur. One second here = 96 game seconds.
class_name LineSim

const GAP := 13.0            # px of belt one container takes
const LANE := 11.0           # px between two side by side
const WIDE := 3              # the most that fit side by side with the railings wide open
const TAIL := 26.0           # single file from the railings' end to the machine
const STEP := 1.0 / 30.0
const DROP := 41.0           # the pallet's top layer is this much higher than the filler (floor px)
const SECONDS := 96.0        # game seconds in one of ours

const SAFE_RAIL := 12.0      # railings closing in steeper than this (degrees) can jam
const RAIL_MIN := 5.0
const RAIL_MAX := 45.0
const SPEED_MIN := 20.0      # belt speed, px a second
const SPEED_MAX := 160.0
const SAFE_SPEED := [110.0, 80.0]    # can, bottle: running into a queue faster than this knocks them over
const JAM_S := 3.0
const FALL_S := 3.0
const TABLE_R := 42.0        # a round table's edge, from its middle
const TABLE_HOLDS := 40      # what can go round on it, waiting
const TABLE_S := 0.8         # the quickest way round it
const TABLE_PRICE := 600
const BIG_R := 66.0          # the big one: room to get a good few cases ahead
const BIG_HOLDS := 100
const BIG_PRICE := 1400
const MEMORY := 15.0         # seconds the busy / waiting shares look back over

const DROP_AT := 44.0         # where on the first belt the way down starts
const RINSED := 0.4           # the purge heads' time when they come already rinsed (else they rinse too)
## Ways down from the pallet's top layer. price; pace = the most it lets through a second;
## holds = how many can be on it; s = how long it takes; long = px of belt it's on;
## fall = the share that tip over [cans, bottles]; hurry = how much of that is the belt's speed;
## slope = the steepest it can be [cans, bottles] when it's the belt itself that slopes.
const DROPS := {
	"ramp": {"name": "Ramp", "price": 0, "slope": [14.0, 10.0],
		"about": "The belt slopes all the way. Free, but it needs a long belt or they tip over."},
	"slide": {"name": "Gravity slide", "price": 150, "pace": 7.0, "holds": 6, "s": 0.5, "long": 44.0, "fall": [0.012, 0.08],
		"about": "A steel chute with no motor. Cheap and short, but they land hard. Kinder to cans than to glass."},
	"steps": {"name": "Step drops", "price": 400, "pace": 6.0, "holds": 8, "s": 1.0, "long": 62.0, "fall": [0.05, 0.08], "hurry": true,
		"about": "Short belts, each a little lower. Steady on a slow belt. On a fast one they topple off the steps."},
	"twist": {"name": "Twist rinser", "price": 700, "pace": 5.0, "holds": 6, "s": 0.8, "fall": [0.006, 0.30], "rinse": true,
		"about": "They drop through a cage that turns them over and rinses them, so purging is quicker. Made for cans. Glass is too heavy."},
	"drum": {"name": "Turning drum", "price": 900, "pace": 2.7, "holds": 8, "s": 2.0,
		"about": "Each one rides down a rail in its own pocket. Never tips, but it's slow and will hold back a fast line."},
	"grip": {"name": "Grip lowerator", "price": 1200, "pace": 3.4, "holds": 5, "s": 0.9,
		"about": "Two soft belts hold the sides and carry them straight down. Gentle on anything, single file."},
	"vacuum": {"name": "Vacuum ramp", "price": 1600, "slope": [45.0, 14.0],
		"about": "A ramp with a fan that sucks them onto the belt. Cans hold on when it's very steep. Glass is mostly too heavy."},
	"switchback": {"name": "Switchback", "price": 2000, "pace": 4.5, "holds": 24, "s": 3.0,
		"about": "The belt zigzags down like a mountain road. Gentle, and holds 24 spares for the filler."},
	"grip_rinse": {"name": "Grip lowerator with rinser", "price": 2600, "pace": 3.4, "holds": 5, "s": 0.9, "rinse": true,
		"about": "The grip lowerator, with sprays on the way down. Purging is quicker, and it's fine with glass."},
	"spiral": {"name": "Spiral", "price": 4000, "pace": 10.0, "holds": 36, "s": 2.5,
		"about": "The belt winds down round a post. Gentle, very fast, and holds 36 spares."},
}

const CAN_PACE := 1.4         # a can case is twice the containers, so each one shown takes longer
const MACHINES := ["unload", "filler", "labeler", "packer"]
## How it uses people. hand = every one of its goes needs someone there. every = how many it does
## before someone has to come and see to it, for care seconds (it can be done early, from half way).
const FILLER_EVERY := 48
const FILLER_CARE := 1.8      # crowns or lids topped up, a few bottles checked
const WALK := 100.0           # px a second
const HAND_PAY := 20.0        # dollars an hour for a hired hand, while the line runs
const MOST_PEOPLE := 4
const STACK_S := 1.2          # putting twelve cases on the pallet
const STACKER_PRICE := 4500   # ... or an arm that does it
const HELPER_PAY := 10.0      # someone to lend a hand
const HELPER_S := 6.25        # ... for ten minutes
const DRIVER_PAY := 25.0      # ... or forklift driver
const LEAD_PAY := 30.0        # dollars an hour for a hired shift lead
## How far from their own job someone can go to do something else: work that never stops keeps
## them close, a look now and then lets them roam.
const RING_MIN := 300.0
const RING_MAX := 700.0
const RING_BUSY := 0.75       # the share of someone's time a job takes when its ring is smallest
const CLEARED := HeadAlign.CLEAR_S
const STEP_PX := 25.0         # a step, for telling the player
## Fill heads drift, and low ones have to be topped up. A sample to the lab says how to set them right.
const SAMPLE_EVERY := 120
const DRIFT_MOST := 0.1      # how much longer filling takes when nobody ever checks
## What people do. The last three are trips: fresh empties in, full cases to the cold room (with
## nobody on those the player brings the pallets), and samples to the lab.
const TRIPS := ["cases", "empties", "samples"]
const JOBS := ["unload", "filler", "labeler", "packer", "empties", "cases", "samples"]
const JOB_NAMES := {"unload": "unloading", "filler": "filling", "labeler": "labeling", "packer": "packing", "empties": "fetching of empties", "cases": "cold room runs", "samples": "lab samples"}
const NAMES := {"unload": "Unload table", "filler": "Filler", "labeler": "Labeler", "packer": "Packing table"}
## The filler's own parts: how many it has is up to the player. Each row of heads works on all
## its bottles at once, then hands them on. s = how long that takes; start = what comes with it.
const HEADS := {
	"purge": {"start": 6, "max": 12, "price": 350, "s": 0.9, "about": "Blow CO2 in, so no air is left to spoil the beer."},
	"fill": {"start": 6, "max": 12, "price": 1200, "s": 1.1, "about": "A row fills together, and waits until every head has one."},
	"cap": {"start": 1, "max": 12, "price": 1800, "s": 0.18, "about": "Close them one each at a time, while the full row waits."},
}
const HEAD_NAMES := {"purge": "Purge heads", "fill": "Fill heads", "cap": "Crowners"}
## What each other machine can be: price, how many at a time, seconds each time.
## Labelers: roll = labels before it stops for more, change = how long that takes, miss = the share
## that come out without one (put right by whoever's watching, LineStock),
## cans / glass = how much slower it is with those. More than one at a time (n) go round on a
## wheel, s seconds each. A labeler without a roll never stops for one.
const LEVELS := {
	"unload": [
		{"name": "By hand", "price": 0, "n": 3, "s": 0.9, "hand": true, "about": "A row of three at a time. Keeps someone busy."},
		{"name": "Sweep arm", "price": 1500, "n": 6, "s": 1.2, "every": 48, "care": 3.0, "about": "Pushes six at a time off the pallet. Someone only takes the empty layer boards away."},
		{"name": "Layer pusher", "price": 5000, "n": 12, "s": 1.8, "every": 120, "care": 3.0, "about": "Twelve at a time. Needs a wide first belt to land on, and hardly any help."},
		{"name": "Case lifter", "price": 700, "n": 6, "s": 1.1, "hand": true, "about": "Lifts a whole case at once, so whoever unloads gets through more. Still someone's hands on it."}],
	"labeler": [
		{"name": "Hand-fed roller", "price": 0, "n": 1, "s": 0.36, "roll": 1000, "change": 3.0, "hand": true, "about": "Someone has to stand there and feed each one through. Rolls of 1,000 labels."},
		{"name": "Wrap-around", "price": 2500, "n": 1, "s": 0.25, "roll": 1500, "change": 6.0, "miss": 0.01, "about": "Sticky labels off a roll of 1,500. A good all-rounder."},
		{"name": "Cold glue", "price": 4200, "n": 1, "s": 0.19, "roll": 5000, "change": 20.0, "miss": 0.03, "cans": 1.8, "about": "Paper labels, 5,000 before a long stop to refill. Slow on cans, where the glue slips."},
		{"name": "Shrink sleeve", "price": 6500, "n": 1, "s": 0.15, "roll": 2500, "change": 9.0, "miss": 0.01, "about": "Slides a sleeve on and shrinks it with heat. Fast, on anything."},
		{"name": "Hot glue wrap", "price": 3400, "n": 1, "s": 0.2, "roll": 3500, "change": 10.0, "miss": 0.02, "glass": 1.4, "about": "A film label with a line of hot glue. Long rolls and quick on straight cans. Slower on bottles."},
		{"name": "Rotary labeler", "price": 9500, "n": 6, "s": 0.78, "roll": 4500, "change": 14.0, "miss": 0.015, "about": "Six go round on a wheel at once, so it can take a whole row from the filler. The fastest."},
		{"name": "Printer", "price": 12000, "n": 1, "s": 0.19, "about": "Prints straight on, with no labels at all. It never stops for a roll, so nobody has to look after it."}],
	"packer": [
		{"name": "Packed by hand", "price": 0, "n": 6, "s": 1.5, "hand": true, "about": "Six packs made up on a table. Keeps someone busy."},
		{"name": "Handle press", "price": 2000, "n": 6, "s": 0.9, "hand": true, "about": "Presses the carrier on all six at once. Someone has to pull it."},
		{"name": "Press and case folder", "price": 5500, "n": 6, "s": 0.6, "every": 72, "care": 3.0, "about": "Folds the cases too. Someone only tops up the cardboard."},
		{"name": "Build your own", "price": 0, "n": 6, "s": 0.0, "every": 90, "care": 3.0, "about": "An empty table, and small parts to build a packing machine from. Done well, nobody has to pack."}],
}
const CELL := 3               # LEVELS["packer"]: the player's own table (PackCell)
const EYE_PRICE := 350        # a sensor that slows a belt just before its queue
const EYE_SEES := 45.0        # ... from this far off

var own: Dictionary
var live: Dictionary
var is_bottle := true
var rng := RandomNumberGenerator.new()
var cell: PackCell            # the packing table the player builds
var hands: Array = []         # how quick each person is (1.0 = a hired hand); CanningRun knows

# The world the line stands in. Each is called for ONE container (= one case's worth).
var take_empty: Callable = func() -> bool: return true      # false = no empties left
var empties_left: Callable = func() -> float: return 1.0    # how full the pallet still is, 0 to 1
var take_beer: Callable = func() -> bool: return true       # false = the tank's dry
## Trips with a pallet (JOBS): is one needed, and set off (false = they can't).
var wants_trip := Callable()
var start_trip := Callable()
## A box of "caps" or "labels" off the supply rack (SupplyRack): is there one, and take it.
var has_supply: Callable = func(_what: String) -> bool: return true
var take_supply: Callable = func(_what: String) -> bool: return true
var give_case: Callable = func() -> bool: return true       # false = no room on the pallet

var _left := 0.0
var _doing := {}             # job → who can do it, this step
var _rings := {}             # job → how far from it someone can go, looked at once a second
var _ring_t := 0.0
var _who_t := 0.0
var _who_n := 0
var _paths: Array = []       # belt → {pts, at, len}

func _init(state: Dictionary, bottle: bool) -> void:
	own = state
	is_bottle = bottle
	if not own.has("live"):
		own["live"] = blank_live()
	live = own["live"]
	live.merge(blank_live())
	if not own.has("crew"):       # nobody's been picked: someone for every job
		own["crew"] = ["", "", "", ""]
		own["jobs"] = {"unload": [0], "filler": [1], "labeler": [2], "packer": [3]}
	if not own.has("cell"):
		own["cell"] = {}
	cell = PackCell.new(own["cell"])
	cell.packed = _packed
	relay()

func _packed() -> void:
	live["packs"] = int(live["packs"]) + 6
	_count("packer", 6)

## Seconds between two in single file on belt `i`.
func belt_gap(i: int) -> float:
	return GAP / float(belt(i)["speed"])

## What's on the player's own table goes back to be packed by hand.
func clear_cell() -> void:
	live["packs"] = int(live["packs"]) + cell.sweep_up()

func own_cell() -> bool:
	return level("packer") == CELL

static func new_belt(pts: Array, across := 1) -> Dictionary:
	return {"pts": pts, "across": across, "speed": 70.0, "rail": 20.0, "table": -1, "drop": "ramp", "eye": false}   # table = the corner it's on

static func table_r(b: Dictionary) -> float:
	return BIG_R if b.get("big", false) else TABLE_R

static func table_holds(b: Dictionary) -> int:
	return BIG_HOLDS if b.get("big", false) else TABLE_HOLDS

static func blank_live() -> Dictionary:
	return {"belts": [[], [], []], "tables": [[], [], []], "drop": [], "drop_t": 0.0, "jam": [0.0, 0.0, 0.0], "jams": 0, "falls": 0, "cases": 0,
		"heads": {}, "dry": false, "no_empties": false,
		"unload_t": 0.0, "lab": [], "since": {}, "people": [], "roll": LEVELS["labeler"][0]["roll"], "roll_t": 0.0,
		"helper": 0.0, "prep": false, "stack_t": 0.0, "six": 0, "pack_t": 0.0, "packs": 0, "ready": 0,
		"share": {},
		"rate": 0.0, "ran": 0.0}

## The belts changed: measure them again.
func relay() -> void:
	_paths.clear()
	for b: Dictionary in own["belts"]:
		var pts := PackedVector2Array()
		for p: Array in b["pts"]:
			pts.append(Vector2(float(p[0]), float(p[1])))
		var at := PackedFloat32Array([0.0])
		for i in range(1, pts.size()):
			at.append(at[i - 1] + pts[i].distance_to(pts[i - 1]))
		_paths.append({"pts": pts, "at": at, "len": at[at.size() - 1]})

# ── Belts ─────────────────────────────────────────────────────────

func belt(i: int) -> Dictionary:
	return own["belts"][i]

func length(i: int) -> float:
	return _paths[i]["len"]

func points(i: int) -> PackedVector2Array:
	return _paths[i]["pts"]

func on_belt(i: int) -> Array:
	return live["belts"][i]

## How many go side by side before the railings close in.
func across(i: int) -> int:
	return clampi(int(belt(i)["across"]), 1, WIDE)

## How long the railings take to close a wide belt down to single file.
func rails_len(i: int) -> float:
	return (across(i) - 1) * LANE * 0.5 / tan(deg_to_rad(float(belt(i)["rail"])))

## Where the round table takes them off belt `i` and puts them back (INF = there isn't one).
func table_in(i: int) -> float:
	var at := table_at(i)
	return INF if at == INF else maxf(at - table_r(belt(i)), 1.0)

func table_out(i: int) -> float:
	var at := table_at(i)
	return INF if at == INF else minf(at + table_r(belt(i)), length(i) - 1.0)

func table_at(i: int) -> float:
	var n := int(belt(i).get("table", -1))
	return float(_paths[i]["at"][n]) if n > 0 and n < _paths[i]["at"].size() - 1 else INF

## The way down from the pallet (DROPS).
func drop_key() -> String:
	var k := str(belt(0).get("drop", "ramp"))
	return k if DROPS.has(k) else "ramp"

func drop() -> Dictionary:
	return DROPS[drop_key()]

## It's a thing on the belt, rather than the belt sloping.
func has_drop() -> bool:
	return drop().has("holds")

func drop_out() -> float:
	return minf(DROP_AT + float(drop().get("long", 14.0)), minf(table_in(0) - 2.0, length(0) - 6.0))

func drop_in() -> float:
	return maxf(minf(DROP_AT, drop_out() - 8.0), 1.0)

func on_drop() -> Array:
	if not live.has("drop"):
		live["drop"] = []
	return live["drop"]

## The share that tip over on it.
func drop_falls() -> float:
	if not drop().has("fall"):
		return 0.0
	var share_: float = drop()["fall"][1 if is_bottle else 0]
	return share_ * clampf((float(belt(0)["speed"]) - 75.0) / 40.0, 0.0, 2.0) if drop().get("hurry", false) else share_

## Swap the way down. What was on the old one goes back to the start of the belt.
func set_drop(key: String) -> void:
	for c in on_drop():
		on_belt(0).append([0.0, 0.0, 0.0])
	on_drop().clear()
	belt(0)["drop"] = key

## How many are waiting on a round table or the way down.
func on_table(i: int) -> int:
	return live["tables"][i].size() + (on_drop().size() if i == 0 else 0)

func is_empty(i: int) -> bool:
	return on_belt(i).is_empty() and on_table(i) == 0

func rails_from(i: int) -> float:
	return maxf(length(i) - TAIL - rails_len(i), 0.0)

## Half the room the containers' middles have at `s` along the belt.
func half_room(i: int, s: float) -> float:
	if across(i) == 1:
		return 0.0
	var a := rails_from(i)
	var b := maxf(length(i) - TAIL, a + 1.0)
	return (across(i) - 1) * LANE * 0.5 * clampf((b - s) / (b - a), 0.0, 1.0)

func lanes(i: int, s: float) -> int:
	return 1 + int(half_room(i, s) * 2.0 / LANE + 0.01)

func capacity(i: int) -> int:
	var room := rails_from(i) * across(i) + length(i) - rails_from(i) if across(i) > 1 else length(i)
	var extra := 0
	if i == 0 and has_drop():
		room -= (drop_out() - drop_in()) * across(0)
		extra = int(drop()["holds"])
	if table_at(i) == INF:
		return int(room / GAP) + extra
	return extra + int((room - table_r(belt(i)) * 2.0 * across(i)) / GAP) + table_holds(belt(i))

## The way down from the pallet, in degrees.
func slope() -> float:
	if has_drop():
		return 0.0
	return rad_to_deg(atan(DROP / maxf(length(0), 1.0)))

func safe_slope() -> float:
	return drop().get("slope", DROPS["ramp"]["slope"])[1 if is_bottle else 0]

func safe_speed() -> float:
	return SAFE_SPEED[1 if is_bottle else 0]

func _has_room(i: int) -> bool:
	var on := on_belt(i)
	var n := across(i)
	return on.size() < n or float(on[on.size() - n][0]) >= GAP

## A container: [how far along, lane -1..1, seconds left lying down].
func _put(i: int) -> void:
	var on := on_belt(i)
	live["lane"] = int(live.get("lane", 0)) + 1
	on.append([0.0, _lane(i, int(live["lane"])), 0.0])

## The `n`th one's place across the belt, -1 to 1.
func _lane(i: int, n: int) -> float:
	return 0.0 if across(i) == 1 else float(n % across(i)) / (across(i) - 1) * 2.0 - 1.0

func _run_belt(i: int, dt: float) -> void:
	var on := on_belt(i)
	var v: float = belt(i)["speed"]
	var gates: Array = []         # [on, off]: where something takes them off the belt and puts them back
	if i == 0 and has_drop():
		gates.append([drop_in(), drop_out()])
		_run_drop(dt)
	if table_at(i) != INF:
		gates.append([table_in(i), table_out(i)])
		_run_table(i, dt)
	var end := length(i)
	var steep := float(belt(i)["rail"]) - SAFE_RAIL
	var tip := maxf(slope() - safe_slope(), 0.0) / 20.0 * 0.05 if i == 0 else 0.0
	var bump := maxf(v - safe_speed(), 0.0) / 100.0 * 0.08
	var eye: bool = belt(i).get("eye", false)
	var from := rails_from(i)
	var to := length(i) - TAIL
	live["jam"][i] = maxf(float(live["jam"][i]) - dt, 0.0)
	var jammed: bool = live["jam"][i] > 0.0
	var near := _at(MACHINES[i]) > 0.0 or _at(MACHINES[i + 1]) > 0.0
	for k in on.size():
		var c: Array = on[k]
		var s: float = c[0]
		if float(c[2]) > 0.0:          # it lies there till someone's near enough to stand it up
			if near:
				c[2] = maxf(float(c[2]) - dt, 0.0)
			continue
		if jammed and s >= from and s <= to:
			continue
		var limit := end
		var ahead := k - lanes(i, s)
		if ahead >= 0:
			limit = float(on[ahead][0]) - GAP
		for g: Array in gates:
			if s <= g[0]:
				limit = g[0] if ahead < 0 or float(on[ahead][0]) >= g[1] else minf(limit, g[0])
				break
		var pace := minf(v, safe_speed()) if eye and limit - s < EYE_SEES else v       # it sees a queue, or the end
		var want := s + pace * dt
		var got := maxf(s, minf(want, limit))
		c[0] = got
		# running into the queue
		if bump > 0.0 and pace > safe_speed() and got < want and got > s and got < end - 1.0 and rng.randf() < bump:
			_fall(c)
		# the slope down from the pallet
		if tip > 0.0 and s < end * 0.5 and got >= end * 0.5 and rng.randf() < tip:
			_fall(c)
		# squeezing in between the railings with others at its shoulders
		if across(i) > 1 and steep > 0.0 and s < from and got >= from and k > 0 and got - float(on[k - 1][0]) > -GAP * 1.5 \
				and rng.randf() < steep / 33.0 * 0.05:
			live["jam"][i] = JAM_S
			live["jams"] = int(live["jams"]) + 1
	# one that has overtaken another on a wide belt goes ahead of it
	for k in range(1, on.size()):
		if float(on[k][0]) > float(on[k - 1][0]):
			var c: Array = on[k]
			on[k] = on[k - 1]
			on[k - 1] = c

## On at one side of the round table while there's room, off at the other when the belt has room.
## On the table: [seconds it's been there, which ring it goes round on].
func _run_table(i: int, dt: float) -> void:
	_hold(i, live["tables"][i], table_in(i), table_out(i), table_holds(belt(i)), TABLE_S, dt)

func _run_drop(dt: float) -> void:
	live["drop_t"] = maxf(float(live.get("drop_t", 0.0)) - dt, 0.0)
	var c := _hold(0, on_drop(), drop_in(), drop_out(), int(drop()["holds"]), drop()["s"], dt, float(live["drop_t"]) <= 0.0)
	if not c.is_empty():
		live["drop_t"] = 1.0 / float(drop()["pace"])
		if rng.randf() < drop_falls():
			_fall(c)

## Takes them off belt `i` at `t_in`, keeps each at least `secs`, puts them back at `t_out`.
## Returns the one it put back, if it did.
func _hold(i: int, held: Array, t_in: float, t_out: float, holds: int, secs: float, dt: float, may := true) -> Array:
	var on := on_belt(i)
	var back: Array = []
	for c: Array in held:
		c[0] = float(c[0]) + dt
	var past := 0                # how many are already beyond it
	while past < on.size() and float(on[past][0]) >= t_out:
		past += 1
	var n := lanes(i, t_out)
	if may and not held.is_empty() and float(held[0][0]) >= secs and (past < n or float(on[past - n][0]) - t_out >= GAP):
		held.pop_front()
		live["lane"] = int(live.get("lane", 0)) + 1
		back = [t_out, _lane(i, int(live["lane"])), 0.0]
		on.insert(past, back)
		past += 1
	while past < on.size() and float(on[past][0]) >= t_in - 0.5 and held.size() < holds and float(on[past][2]) <= 0.0:
		on.remove_at(past)
		held.append([0.0, held.size() / (14 if i < 3 and belt(i).get("big", false) else 10)])
	return back

func _fall(c: Array) -> void:
	c[2] = FALL_S
	live["falls"] = int(live["falls"]) + 1

## Takes the first container off the end of belt `i`, if one has got there.
func _take(i: int) -> bool:
	var on := on_belt(i)
	if on.is_empty() or float(on[0][0]) < length(i) - 0.5 or float(on[0][2]) > 0.0:
		return false
	on.pop_front()
	return true

# ── Machines ───────────────────────────────────────────────────────

func level(m: String) -> int:
	return clampi(int(own.get("levels", {}).get(m, 0)), 0, LEVELS[m].size() - 1)

func kind(m: String) -> Dictionary:
	return LEVELS[m][level(m)]

func bite(m: String) -> int:
	return kind(m)["n"]

func takes(m: String) -> float:
	return kind(m)["s"] * (1.0 if is_bottle else CAN_PACE * float(kind(m).get("cans", 1.0))) * (float(kind(m).get("glass", 1.0)) if is_bottle else 1.0)

## How many of these heads the filler has.
func heads(h: String) -> int:
	return clampi(int(own.get("heads", {}).get(h, HEADS[h]["start"])), 1, HEADS[h]["max"])

func set_heads(h: String, n: int) -> void:
	if not own.has("heads"):
		own["heads"] = {}
	own["heads"][h] = clampi(n, 1, HEADS[h]["max"])

func head_takes(h: String) -> float:
	return maxf(strain(h), 1.0) * HEADS[h]["s"] * (1.0 if is_bottle else CAN_PACE) * (1.0 + low_fills() if h == "fill" else 1.0) * (RINSED if h == "purge" and drop().get("rinse", false) else 1.0)

## How much longer filling takes, for the low ones that need topping up.
func low_fills() -> float:
	return DRIFT_MOST * clampf(float(live.get("drift", 0)) / SAMPLE_EVERY - 1.0, 0.0, 1.0)

## How the heads are lined up (HeadAlign); empty = it never goes wrong.
func align() -> Dictionary:
	return own.get("align", {}) if not RingFiller.is_on(own) else {}

## What moves the heads (HeadDrive); empty = something that always works.
func drive() -> Dictionary:
	return align().get("drive", {})

## How hard the motor that moves these heads has to work: over 1 is more than it can.
func strain(h: String) -> float:
	return 0.0 if drive().is_empty() else HeadDrive.strain(drive(), HeadDrive.motor(drive(), h), {"purge": heads("purge"), "fill": heads("fill"), "cap": heads("cap")})

## The motor of these heads is up and works, so they can go down.
func _motor_free(h: String) -> bool:
	if drive().is_empty():
		return true
	var m := HeadDrive.motor(drive(), h)
	if float(live.get("broke", {}).get(str(m), 0.0)) > 0.0:
		return false
	return HeadDrive.rows(drive(), m).all(func(o: String) -> bool: return int(row(o)["work"]) == 0 or bool(row(o).get("fresh", false)))

## It goes down once more; now and then that's once too many. Overworked, it wears out sooner.
func _stroke(h: String) -> void:
	if drive().is_empty():
		return
	var m := HeadDrive.motor(drive(), h)
	if HeadDrive.rows(drive(), m).any(func(o: String) -> bool: return o != h and int(row(o)["work"]) > 0):
		return                                                 # along with the others: the same stroke
	if not live.has("wear"):
		live["wear"] = {}
		live["broke"] = {}
	var worn := float(live["wear"].get(str(m), 0.0)) + pow(maxf(strain(h), 1.0), 2.0) / float(HeadDrive.kind(drive(), m)["life"])
	if worn >= 1.0:
		worn = 0.0
		live["broke"][str(m)] = HeadDrive.FIX_S
		live["broken"] = int(live.get("broken", 0)) + 1
	live["wear"][str(m)] = worn

## A motor someone has to mend, or -1.
func broken() -> int:
	for m: String in live.get("broke", {}):
		if float(live["broke"][m]) > 0.0 and not drive().is_empty() and not HeadDrive.rows(drive(), int(m)).is_empty():
			return int(m)
	return -1

func _mend(dt: float) -> void:
	var m := broken()
	if m >= 0 and _at("filler") > 0.0:
		_mark("filler")
		live["broke"][str(m)] = float(live["broke"][str(m)]) - dt * _at("filler")

## How long full ones wait for the foam before they're closed.
func _foam_wait() -> float:
	return float(align().get("foam", 0.0)) if not align().get("jet", false) else 0.0

## The share of its room for air that's shut in with the beer: missed by the purge, or closed off the foam.
func air_share() -> float:
	return 1.0 - (1.0 - float(live.get("air", 0.0))) * (1.0 - float(live.get("cap_air", 0.0))) * (1.0 - float(live.get("wait_air", 0.0)))

func _settle() -> float:
	return float(align().get("settle", 0.0))

## A row is standing under these heads: may they start? They get time to stop wobbling, and with
## sensors nothing starts until every head sees one.
func _lined_up(h: String, n: int, dt: float) -> bool:
	var a := align()
	if a.is_empty():
		return true
	var r := row(h)
	if h == "purge" and float(r.get("still", 0.0)) <= 0.0 and rng.randf() < HeadAlign.slips(a, float(belt(0)["speed"])):
		live["slip"] = CLEARED
	if float(r.get("still", 0.0)) <= 0.0:
		r["sway"] = range(n).map(func(_k: int) -> float: return rng.randf_range(-1.0, 1.0))
	r["still"] = float(r.get("still", 0.0)) + dt
	var swing := HeadAlign.wobble(a, is_bottle, float(belt(0)["speed"]), float(r["still"])) if h != "cap" else 0.0
	var slipped := float(live.get("slip", 0.0)) > 0.0
	r["off"] = []
	r["miss"] = []
	var seen := true
	for k in n:
		var set_ := HeadAlign.along(a, is_bottle, h, k, slipped)
		var off: float = set_ + float(r["sway"][mini(k, r["sway"].size() - 1)]) * swing
		r["off"].append(off)
		r["miss"].append(HeadAlign.missed(a, is_bottle, h, off))
		if HeadAlign.watched(a, k, n):
			seen = seen and Vector2(off, float(a["side"])).length() <= HeadAlign.SEES and not (r["miss"][k] and not HeadAlign.missed(a, is_bottle, h, set_))
	if h != "cap" and (float(r["still"]) < _settle() or not seen):
		r["blind"] = float(r["still"]) > _settle() + 1.5          # they've stopped: it isn't the wobble
		return false
	r["blind"] = false
	if not _motor_free(h):
		return false
	r["still"] = 0.0
	return true

## A row's done. Those that were missed don't go on: beer on the floor, or a cap that won't seal.
## Missed by the purge, they do, with air in them.
func _missed(h: String, r: Dictionary) -> void:
	var bad: int = r.get("miss", []).slice(0, int(r["out"])).count(true)
	if h == "cap":                                       # not pressed on tight: it leaks
		var loose := HeadDrive.loose(strain("cap"))
		for k in int(r["out"]) - bad:
			var leaks := loose > 0.0 and rng.randf() < loose
			bad += 1 if leaks else 0
			live["loose"] = lerpf(float(live.get("loose", 0.0)), 1.0 if leaks else 0.0, 0.03)
	for k in int(r["out"]):
		live["waste"] = lerpf(float(live.get("waste", 0.0)), 1.0 if h != "purge" and k < bad else 0.0, 0.03 if h != "purge" else 0.0)
		if h == "purge":
			live["air"] = lerpf(float(live.get("air", 0.0)), 1.0 if k < bad else 0.0, 0.03)
	if h == "cap":
		live["foam_t"] = float(row("fill").get("since", 0.0))
		for k in int(r["out"]) - bad:
			live["cap_air"] = lerpf(float(live.get("cap_air", 0.0)), HeadAlign.air_in(align(), live["foam_t"]), 0.03)
	if h == "purge":
		live["airy"] = int(live.get("airy", 0)) + bad
	else:
		live["rejects"] = int(live.get("rejects", 0)) + bad
		r["out"] = int(r["out"]) - bad

## Someone puts a miscounted row right.
func _clear_slip(dt: float) -> void:
	if float(live.get("slip", 0.0)) > 0.0 and _at("filler") > 0.0:
		_mark("filler")
		live["slip"] = float(live["slip"]) - dt * _at("filler")

## The purged ones waiting for beer: seconds since each was purged, first in line first.
func purged() -> Array:
	var w: Array = row("purge").get_or_add("ages", [])
	while w.size() < int(row("purge")["out"]) + int(row("fill")["in"]):
		w.append(0.0)
	return w

## `n` of them get their beer now.
func _waited(n: int) -> void:
	var w := purged()
	for k in n:
		var t := float(w.pop_front())
		live["wait_t"] = t
		live["wait_air"] = lerpf(float(live.get("wait_air", 0.0)), HeadAlign.leaked(t), 0.03)

## What's at a row of heads: waiting to start, being worked on, done.
func row(h: String) -> Dictionary:
	if not live["heads"].has(h):
		live["heads"][h] = {"in": 0, "work": 0, "out": 0, "t": 0.0}
	return live["heads"][h]

func held(h: String) -> int:
	if RingFiller.is_on(own):
		return RingFiller.held(self, h)
	var r := row(h)
	return int(r["in"]) + int(r["work"]) + int(r["out"])

## Full ones at the filler.
func _full() -> int:
	return held("cap") + (held("fill") if RingFiller.is_on(own) else int(row("fill")["work"]) + int(row("fill")["out"]))

## The most one row of heads can do, in containers a second.
func head_speed(h: String) -> float:
	var out := _alone_speed(h)
	if not drive().is_empty():                           # rows on one motor wait for each other
		var turn := 0.0
		for o: String in HeadDrive.rows(drive(), HeadDrive.motor(drive(), h)):
			turn += head_takes(o) * (ceili(float(heads("fill")) / heads("cap")) if o == "cap" else 1)
		out = minf(out, heads("fill" if h == "cap" else h) / turn)
	return out

func _alone_speed(h: String) -> float:
	var n := heads(h)
	match h:
		"purge":             # a row has to come in off the belt first
			return n / (head_takes("purge") + _settle() + n * GAP / float(belt(0)["speed"]))
		"fill":              # and wait while the crowners work through it
			return n / (head_takes("fill") + _settle() + _foam_wait() + (ceili(float(n) / heads("cap")) - 1) * head_takes("cap"))
	return minf(n / head_takes("cap"), float(belt(1)["speed"]) * across(1) / GAP)

func slowest_heads() -> String:
	var out := "purge"
	for h: String in HEADS:
		if head_speed(h) < head_speed(out):
			out = h
	return out

func head_name(h: String) -> String:
	return "Seamers" if h == "cap" and not is_bottle else str(HEAD_NAMES[h])

## The most this machine can do on its own, in containers a second.
func top_speed(m: String) -> float:
	match m:
		"unload":
			return bite(m) / takes(m)
		"filler":
			return RingFiller.rate(own["ring"]) if RingFiller.is_on(own) else head_speed(slowest_heads())
		"labeler":
			var roll := maxf(floorf(float(kind(m).get("roll", 1000)) / LineStock.each(self)), 1.0)
			return minf(roll / (roll * takes(m) / bite(m) + (LineStock.SWAP_S if LineStock.roller(self) else float(kind(m).get("change", 0.0)))), minf(float(belt(1)["speed"]), float(belt(2)["speed"]) * across(2)) / GAP)
	var stack := STACK_S / 12.0
	if own_cell():
		var cell_: float = maxf(cell.best(belt_gap(2)), 0.01)
		return cell_ if own.get("stacker", false) else minf(cell_, 1.0 / stack)
	var pack := takes(m) / bite(m)
	return minf(1.0 / (pack if own.get("stacker", false) else (pack + stack if by_hand(m) else maxf(pack, stack))), float(belt(2)["speed"]) / GAP)

## The way down lets through less than any machine could do.
func drop_is_slowest() -> bool:
	return drop_pace() < top_speed(slowest())

func drop_pace() -> float:
	return float(drop().get("pace", INF))

func slowest() -> String:
	var out := "unload"
	for m: String in MACHINES:
		if top_speed(m) < top_speed(out):
			out = m
	return out

## Containers a second here → real bottles (or cans) a game minute.
func per_minute(rate: float) -> float:
	return rate * (12 if is_bottle else 24) * 60.0 / SECONDS

func _is_clear(to_belt: int) -> bool:
	for i in to_belt + 1:
		if not is_empty(i):
			return false
	return true

## Nothing more is coming to the filler.
func _filler_done() -> bool:
	return bool(live["dry"]) or (bool(live["no_empties"]) and _is_clear(0) and held("purge") == 0 and int(row("fill")["in"]) == 0)

## Everything that was started has been packed and there's nothing to go on with. (Someone out
## fetching empties is something to go on with.)
func is_finished() -> bool:
	if not bool(live["dry"]) and live["people"].any(func(p: Dictionary) -> bool: return p["away"] == "empties"):
		return false
	return _filler_done() and _full() == 0 and is_empty(1) and is_empty(2) \
		and not _labeler_holds() and cell.live["items"].is_empty() and int(live["six"]) == 0 and int(live["packs"]) == 0 and int(live["ready"]) == 0 and float(live["pack_t"]) <= 0.0

## Full ones anywhere on the line (they're some beer's, so another beer has to wait).
func has_beer() -> bool:
	return _full() > 0 or not is_empty(1) or not is_empty(2) or not cell.live["items"].is_empty() \
		or _labeler_holds() or int(live["six"]) > 0 or int(live["packs"]) > 0 or int(live["ready"]) > 0

func _labeler_holds() -> bool:
	return not live["lab"].is_empty() or int(LineStock.state(self)["aside"]) > 0

func step(seconds: float) -> void:
	_left += seconds
	while _left >= STEP:
		_left -= STEP
		_step(STEP)

## Seconds on from the last step, so what's drawn moves smoothly.
func between() -> float:
	return _left

func _step(dt: float) -> void:
	var was: int = live["cases"]
	_ring_t -= dt
	if _ring_t <= 0.0:
		_ring_t = 1.0
		for m: String in MACHINES:
			_rings[m] = ring(m)
	_who_t -= dt
	if _who_t <= 0.0 or _who_n != people():               # who can do what, five times a second
		_who_t = 0.2
		_who_n = people()
		for m: String in JOBS:
			_doing[m] = who_can(m)
	_crew(dt)
	_note("packer", _packer(dt), dt)
	_run_belt(2, dt)
	_note("labeler", _labeler(dt), dt)
	_run_belt(1, dt)
	_note("filler", _filler(dt), dt)
	_run_belt(0, dt)
	_note("unload", _unload(dt), dt)
	live["ran"] = float(live["ran"]) + dt
	live["rate"] = lerpf(float(live["rate"]), float(int(live["cases"]) - was) / dt, minf(dt / MEMORY, 1.0))

enum { BUSY, WAITING, STUCK, NO_HANDS }

func _note(m: String, what: int, dt: float) -> void:
	if not live["share"].has(m):
		live["share"][m] = [0.0, 0.0, 0.0, 0.0]
	var sh: Array = live["share"][m]
	for k in sh.size():
		sh[k] = lerpf(float(sh[k]), 1.0 if k == what else 0.0, minf(dt / MEMORY, 1.0))
	live["now_" + m] = what

func share(m: String, what: int) -> float:
	var sh: Array = live["share"].get(m, [0.0, 0.0, 0.0, 0.0])
	var all := 0.0
	for x: float in sh:
		all += x
	return float(sh[what]) / all if all > 0.0 else 0.0

func _unload(dt: float) -> int:
	if bool(live["dry"]):
		return WAITING
	if needs_care("unload"):
		return NO_HANDS
	var by := _speed_of("unload")
	if by <= 0.0 and float(live["unload_t"]) > 0.0:
		return NO_HANDS
	live["unload_t"] = float(live["unload_t"]) - dt * by
	if float(live["unload_t"]) > 0.0:
		_did("unload")
		return BUSY
	if by <= 0.0:
		return NO_HANDS
	live["unload_t"] = 0.0
	var due: int = live.get("row", 0)
	if due <= 0:
		due = bite("unload")
	while due > 0 and _has_room(0):
		if not take_empty.call():
			live["no_empties"] = true
			live["row"] = due
			return WAITING
		live["no_empties"] = false
		_put(0)
		_count("unload")
		due -= 1
	live["row"] = due
	if due > 0:
		return STUCK
	live["unload_t"] = takes("unload")
	return BUSY

## Purge heads → fill heads → crowners. A purged row can wait in front of the fill heads; a full
## row has to stay under them until the crowners have taken it.
func _filler(dt: float) -> int:
	if RingFiller.is_on(own):
		return RingFiller.step(self, dt)
	var moved := false
	var busy := false
	_clear_slip(dt)
	_mend(dt)
	row("fill")["since"] = float(row("fill").get("since", 0.0)) + dt
	var waiting := purged()
	for k in waiting.size():
		waiting[k] = float(waiting[k]) + dt
	for h: String in HEADS:
		busy = _work(h, dt) or busy
	var purge := row("purge")
	var fill := row("fill")
	var cap := row("cap")
	while cap["out"] > 0 and _has_room(1):
		_put(1)
		cap["out"] -= 1
		live["drift"] = int(live.get("drift", 0)) + 1
		moved = true
		if across(1) == 1:
			break
	if _is_open(cap):
		moved = _hand_on(fill, cap, heads("cap")) or moved
	moved = _hand_on(purge, fill, heads("fill") * 2) or moved
	if live["prep"]:             # getting ahead first: the filler waits for a full belt
		live["prep"] = _fullness(0) < 0.95 and not bool(live["no_empties"]) and not bool(live["dry"])
		return WAITING
	if _is_open(purge) and purge["in"] < heads("purge") and not bool(live["dry"]) and _take(0):
		purge["in"] += 1
		live["came"] = int(live.get("came", 0)) + 1
		moved = true
	# start a row when every head has one, or when no more are coming
	var last: bool = live["no_empties"] and is_empty(0)
	if _is_open(purge) and purge["in"] > 0 and (purge["in"] >= heads("purge") or last) and _lined_up("purge", mini(int(purge["in"]), heads("purge")), dt):
		_start("purge", purge["in"])
	last = last and held("purge") == 0
	var stopped := needs_care("filler")
	if _is_open(fill) and fill["in"] > 0 and not bool(live["dry"]) and not stopped and (fill["in"] >= heads("fill") or last) and _lined_up("fill", mini(int(fill["in"]), heads("fill")), dt):
		var filled := 0
		var want := mini(int(fill["in"]), heads("fill"))
		while filled < want and take_beer.call():
			filled += 1
		live["dry"] = filled < want
		if filled > 0:
			if not align().is_empty():
				_waited(filled)
			_start("fill", filled)
			_count("filler", filled)
	last = (last and held("fill") == 0) or (bool(live["dry"]) and fill["work"] + fill["out"] == 0)
	if _is_open(cap) and cap["in"] > 0 and float(fill.get("since", 0.0)) < _foam_wait():
		moved = true                               # not yet: they wait for the foam
	elif _is_open(cap) and cap["in"] > 0 and (cap["in"] >= heads("cap") or last) and LineStock.has_caps(self, cap["in"]) and _lined_up("cap", int(cap["in"]), dt):
		LineStock.use_caps(self, cap["in"])
		_start("cap", cap["in"])
	for h: String in ["purge", "fill"]:          # standing still to be lined up is, too
		moved = moved or (float(row(h).get("still", 0.0)) > 0.0 and float(row(h)["still"]) <= _settle())
	# loading and pushing out are part of the job, as long as they keep coming
	live["still"] = 0.0 if moved or busy else float(live.get("still", 0.0)) + dt
	if float(live["still"]) < GAP / minf(float(belt(0)["speed"]), float(belt(1)["speed"])) * 1.3:
		return BUSY
	if (stopped and fill["in"] > 0) or float(live.get("slip", 0.0)) > 0.0 or broken() >= 0 or (cap["in"] > 0 and not LineStock.has_caps(self, cap["in"])):
		return NO_HANDS
	return STUCK if cap["out"] > 0 else WAITING

func _is_open(r: Dictionary) -> bool:
	return r["work"] == 0 and r["out"] == 0

func _start(h: String, n: int) -> void:
	var r := row(h)
	_stroke(h)
	r["in"] -= n
	r["work"] = n
	r["fresh"] = true                                    # just now: others on its motor can still join
	r["t"] = head_takes(h)

func _work(h: String, dt: float) -> bool:
	var r := row(h)
	if r["work"] == 0:
		return false
	r["fresh"] = false
	r["t"] = float(r["t"]) - dt
	if r["t"] <= 0.0:
		r["out"] = r["work"]
		r["work"] = 0
		r["since"] = 0.0
		if not align().is_empty():
			_missed(h, r)
	return true

func _hand_on(from: Dictionary, to: Dictionary, room: int) -> bool:
	var n := mini(int(from["out"]), room - int(to["in"]))
	if n <= 0:
		return false
	from["out"] -= n
	to["in"] += n
	return true

## They go in one after another and each stays until its label's on (n at once, on a wheel).
func _labeler(dt: float) -> int:
	var on: Array = live["lab"]
	var k := kind("labeler")
	var stock := LineStock.state(self)
	if float(live["roll_t"]) > 0.0:
		var who := _at("labeler")
		if who <= 0.0:
			return NO_HANDS
		_did("labeler")
		live["roll_t"] = float(live["roll_t"]) - dt * who
		return BUSY
	var by := _speed_of("labeler")
	if not on.is_empty() and float(on[0]) >= takes("labeler"):
		if not _has_room(2):
			return STUCK
		if rng.randf() >= float(k.get("miss", 0.0)) or _at("labeler") > 0.0:       # whoever's there puts it right
			_put(2)
		elif int(stock["aside"]) >= LineStock.MOST_ASIDE:
			return NO_HANDS
		else:
			stock["aside"] = int(stock["aside"]) + 1
		on.pop_front()
	if LineStock.roll_ended(self):
		if on.is_empty():
			if _at("labeler") <= 0.0 or not LineStock.can_change(self):
				return WAITING if on_belt(1).is_empty() else NO_HANDS
			live["roll_t"] = LineStock.change(self)
			return BUSY
	elif on.size() < bite("labeler") and (on.is_empty() or float(on[-1]) >= takes("labeler") / bite("labeler")) and (by > 0.0 or on.is_empty()):
		if by <= 0.0:
			return NO_HANDS if not on_belt(1).is_empty() else WAITING
		if _take(1):
			on.append(0.0)
			live["roll"] = int(live["roll"]) - LineStock.each(self)
	if on.is_empty():
		return WAITING
	if by <= 0.0:
		return NO_HANDS
	_did("labeler")
	for n in on.size():
		on[n] = float(on[n]) + dt * by
	return BUSY

func _packer(dt: float) -> int:
	while int(live["ready"]) > 0 and float(live["stack_t"]) <= 0.0 and give_case.call():
		live["ready"] = int(live["ready"]) - 1
		live["cases"] = int(live["cases"]) + 1
	if int(live["ready"]) > 0 and float(live["stack_t"]) <= 0.0:
		return STUCK
	# what's left at the end of a run goes in a part pack
	var last: bool = _filler_done() and _full() == 0 and is_empty(1) \
		and is_empty(2) and not _labeler_holds()
	if own_cell():
		return _packer_cell(dt, last)
	if int(live["six"]) < 6 and _take(2):
		live["six"] = int(live["six"]) + 1
	if needs_care("packer"):
		return NO_HANDS
	var state := WAITING
	# packed ones go on the pallet, a dozen at a time
	if int(live["ready"]) > 0:
		var by: float = 1.0 if own.get("stacker", false) else _at("packer")
		if by <= 0.0:
			return NO_HANDS
		if not own.get("stacker", false):
			_mark("packer")
		live["stack_t"] = float(live["stack_t"]) - dt * by
		state = BUSY
		if by_hand("packer") and not own.get("stacker", false):
			return BUSY                                 # one pair of hands
	elif int(live["packs"]) >= 12 or (last and int(live["packs"]) > 0 and int(live["six"]) == 0 and float(live["pack_t"]) <= 0.0):
		live["ready"] = int(live["packs"])
		live["packs"] = 0
		live["stack_t"] = STACK_S
		return BUSY
	var by := _speed_of("packer")
	if float(live["pack_t"]) > 0.0:
		if by <= 0.0:
			return NO_HANDS
		_did("packer")
		live["pack_t"] = float(live["pack_t"]) - dt * by
		if float(live["pack_t"]) <= 0.0:
			live["packs"] = int(live["packs"]) + int(live.get("packing", 6))
			_count("packer", int(live.get("packing", 6)))
			live["packing"] = 0
		return BUSY
	if int(live["packs"]) < 12 and (int(live["six"]) == 6 or (last and int(live["six"]) > 0)):
		if by <= 0.0:
			return NO_HANDS
		live["packing"] = live["six"]
		live["six"] = 0
		live["pack_t"] = takes("packer")
		return BUSY
	return state

## The player's own table: it packs, and someone puts the cases on the pallet.
func _packer_cell(dt: float, last: bool) -> int:
	if needs_care("packer"):
		return NO_HANDS
	var hand := _at("packer") > 0.0
	var was: int = cell.live["items"].size() + int(live["packs"])
	if int(live["packs"]) < 24:
		cell.step(dt, _take.bind(2), belt_gap(2), hand)
	if last and int(live["ready"]) == 0:                  # the last few get packed by hand
		clear_cell()
	var state := BUSY if float(cell.live["idle"]) < 1.2 or cell.live["items"].size() + int(live["packs"]) != was else (WAITING if on_belt(2).is_empty() else STUCK)
	if cell.is_jammed():
		if not hand:
			return NO_HANDS
		_mark("packer")
	if int(live["ready"]) > 0:
		var by: float = 1.0 if own.get("stacker", false) else _at("packer")
		if by <= 0.0:
			return NO_HANDS if int(live["packs"]) >= 12 else state
		if not own.get("stacker", false):
			_mark("packer")
		live["stack_t"] = float(live["stack_t"]) - dt * by
	elif int(live["packs"]) >= 12 or (last and int(live["packs"]) > 0):
		live["ready"] = mini(int(live["packs"]), 12)
		live["packs"] = int(live["packs"]) - int(live["ready"])
		live["stack_t"] = STACK_S
	return state

## Switch a machine for a better one, or back. What's inside it stays.
func set_level(m: String, n: int) -> void:
	if not own.has("levels"):
		own["levels"] = {}
	if m == "packer":
		clear_cell()
	var share := LineStock.left(self, m)
	own["levels"][m] = clampi(n, 0, LEVELS[m].size() - 1)
	if m == "labeler":
		live["roll"] = roundi(share * int(kind(m).get("roll", 1)))      # other labels, as much of them
		live["roll_t"] = 0.0
	if m != "filler":
		live["since"][m] = 0

# ── People ────────────────────────────────────────────────────────

func by_hand(m: String) -> bool:
	return m != "filler" and kind(m).get("hand", false)

## How many it does before someone has to see to it (0 = never).
func every(m: String) -> int:
	return FILLER_EVERY if m == "filler" else int(kind(m).get("every", 0))

func care(m: String) -> float:
	return FILLER_CARE if m == "filler" else float(kind(m).get("care", 0.0))

func _count(m: String, n := 1) -> void:
	live["since"][m] = int(live["since"].get(m, 0)) + n

func needs_care(m: String) -> bool:
	return every(m) > 0 and int(live["since"].get(m, 0)) >= every(m)

## Everyone who has this job.
func who_does(m: String) -> Array:
	var out: Array = []
	var given: Variant = own["jobs"].get(m, [])
	for n: Variant in given if given is Array else [given]:
		if int(n) >= 0 and int(n) < own["crew"].size():
			out.append(int(n))
	if float(live["helper"]) > 0.0 and m in MACHINES:
		out.append(own["crew"].size())
	return out

## Who can really do it: those who have the job and aren't tied up too far away, and anyone
## near enough who helps out when their own work is quiet.
func who_can(m: String) -> Array:
	var out := who_does(m).filter(func(n: int) -> bool: return not too_far(n, m))
	if m in MACHINES:
		for n: int in own["crew"].size():
			if helps(n) and not n in out and main_job(n) != "" and not too_far(n, m):
				out.append(n)
	return out

## The share of someone's time `m` takes with the line at its best.
func activity(m: String) -> float:
	return hand_time(m) * minf(top_speed(slowest()), drop_pace())

func ring(m: String) -> float:
	return lerpf(RING_MAX, RING_MIN, clampf(activity(m) / RING_BUSY, 0.0, 1.0))

## The job that ties person `n` down the most ("" = none does: a shift lead, or trips only).
func main_job(n: int) -> String:
	var out := ""
	if n == lead() or n >= own["crew"].size():
		return out
	for m: String in jobs_of(n):
		if m in MACHINES and (out == "" or _ring_of(m) < _ring_of(out)):
			out = m
	return out

func _ring_of(m: String) -> float:
	if not _rings.has(m):
		_rings[m] = ring(m)
	return _rings[m]

## Their main job keeps person `n` from going as far as `m`. Trips are always worth it.
func too_far(n: int, m: String) -> bool:
	var home := main_job(n) if m in MACHINES else ""
	return home != "" and home != m and stand(home).distance_to(stand(m)) > _ring_of(home)

static func steps(px: float) -> int:
	return roundi(px / STEP_PX)

## Helps out inside their ring when their own work is quiet.
func helps(n: int) -> bool:
	return own.get("helps", []).any(func(k: Variant) -> bool: return int(k) == n)

func toggle_help(n: int) -> void:
	var was := helps(n)
	own["helps"] = own.get("helps", []).filter(func(k: Variant) -> bool: return int(k) != n)
	if not was:
		own["helps"].append(n)

## The shift lead has no post: they go to whatever needs help most (-1 = there isn't one).
func lead() -> int:
	return int(own.get("lead", -1))

## Make person `n` the shift lead, on every job until the player says otherwise; or go back to
## what they did before.
func toggle_lead(n: int) -> void:
	if driver() == n:
		toggle_driver(n)
	var was := lead()
	if was >= 0:
		for m: String in JOBS:
			if (was in who_does(m)) != (m in own.get("lead_had", [])):
				give_job(m, was)
	own["lead"] = -1
	if was != n:
		own["lead_had"] = jobs_of(n)
		own["lead"] = n
		for m: String in JOBS:
			if not n in who_does(m):
				give_job(m, n)

## The forklift driver (-1 = there isn't one) only moves pallets: fresh empties in, full cases out,
## and much quicker than someone on foot.
func driver() -> int:
	return int(own.get("driver", -1))

func toggle_driver(n: int) -> void:
	if lead() == n:
		toggle_lead(n)
	var was := driver()
	if was >= 0:
		_only(was, own.get("driver_had", []))
	own["driver"] = -1
	if was != n:
		own["driver_had"] = jobs_of(n)
		own["driver"] = n
		_only(n, ["empties", "cases"])
		if helps(n):
			toggle_help(n)

func _only(n: int, jobs: Array) -> void:
	for m: String in JOBS:
		if (n in who_does(m)) != (m in jobs):
			give_job(m, n)

## Everyone here, the helper last.
func people() -> int:
	return own["crew"].size() + (1 if float(live["helper"]) > 0.0 else 0)

func jobs_of(n: int) -> Array:
	return JOBS.filter(func(m: String) -> bool: return n in who_does(m))

## Give person `n` this job, or take it off them. A job can be shared.
func give_job(m: String, n: int) -> void:
	var who := who_does(m).filter(func(k: int) -> bool: return k < own["crew"].size())
	if n in who:
		who.erase(n)
	else:
		who.append(n)
	own["jobs"][m] = who

func add_person() -> void:
	if own["crew"].size() < MOST_PEOPLE:
		own["crew"].append("")

## The last to join goes home, and what they did is left undone.
func drop_person() -> void:
	if own["crew"].size() > 1:
		if lead() == own["crew"].size() - 1:
			toggle_lead(lead())
		if driver() == own["crew"].size() - 1:
			toggle_driver(driver())
		if helps(own["crew"].size() - 1):
			toggle_help(own["crew"].size() - 1)
		own["crew"].pop_back()
		live["people"].resize(mini(live["people"].size(), own["crew"].size()))
		for m: String in JOBS:
			own["jobs"][m] = who_does(m).filter(func(k: int) -> bool: return k < own["crew"].size())

## Someone from the brewery lends a hand for ten minutes, wherever it's most needed.
func call_helper() -> void:
	live["people"].resize(mini(live["people"].size(), own["crew"].size()))
	live["helper"] = HELPER_S

## Someone on the line: at = the job they're at, to = the one they're walking to, walk = seconds
## still to go, of all. did / went = the share of their time they've been working / walking lately.
## away = the trip they're on with a pallet.
func person(n: int) -> Dictionary:
	while live["people"].size() <= n:
		var k: int = live["people"].size()
		var mine := jobs_of(k).filter(func(m: String) -> bool: return m in MACHINES)
		live["people"].append({"at": mine[0] if not mine.is_empty() else ("unload" if k in who_does("empties") else "packer"), "to": "", "walk": 0.0, "all": 0.0, "idle": 0.0, "did": 0.0, "went": 0.0, "care": 0.0, "now": false, "away": ""})
	return live["people"][n]

## How quick whoever's standing at `m` is, together; 0 = there's nobody.
func _at(m: String) -> float:
	var out := 0.0
	for n: int in _doing[m]:
		var p := person(n)
		if p["at"] == m and p["walk"] <= 0.0 and p["away"] == "":
			out += float(hands[n]) if n < hands.size() else 1.0
	return out

## How fast `m` goes: by itself, or as quick as the people at it.
func _speed_of(m: String) -> float:
	return (minf(_at(m), 1.4 if m == "labeler" else 9.0) if by_hand(m) else 1.0) * LineStock.hurry(self, m)

func _did(m: String) -> void:
	if by_hand(m) or m == "labeler" and float(live["roll_t"]) > 0.0:
		_mark(m)

func _mark(m: String) -> void:
	for n: int in _doing[m]:
		if person(n)["at"] == m:
			person(n)["now"] = true

## Where people stand to work at `m`, from the filler.
func stand(m: String) -> Vector2:
	var at := Vector2.ZERO
	var turn := int(own.get("face", 0))
	if m != "filler":
		if not own.has(m):
			return Vector2.ZERO
		at = Vector2(float(own[m][0]), float(own[m][1]))
		turn = turn_of(own[m])
	if turn % 2 == 0:
		return at + Vector2(0, 56)
	return at + Vector2(-58 if back_east(own, m) else 58, 14)

## A machine's third number: which way the line runs through it (0 right, 1 down, 2 left, 3 up).
static func turn_of(piece: Array) -> int:
	if piece[2] is bool:
		return 2 if piece[2] else 0
	return posmod(int(piece[2]), 4)

## Machines standing up and down the screen have their tall side away from the one that's most
## often the same person's job, so people work on the inside of a U-turn. The player can swap it
## (own["swap"]).
static func back_east(layout: Dictionary, m: String) -> bool:
	var other: String = {"filler": "labeler", "labeler": "filler", "packer": "unload", "unload": "packer"}[m]
	var x := float(layout[m][0]) if layout.has(m) else 0.0
	var away := float(layout[other][0]) if layout.has(other) else 0.0
	return (x >= away) != bool(layout.get("swap", {}).get(m, false))

## How badly `m` could do with someone, 0 to 1.
func _calls(m: String) -> float:
	if m in ["empties", "cases"]:
		return 1.0 if wants_trip.is_valid() and wants_trip.call(m) else 0.0
	if m == "samples":
		return 1.0 if start_trip.is_valid() and int(live.get("drift", 0)) >= SAMPLE_EVERY and not live["people"].any(func(p: Dictionary) -> bool: return p["away"] == m) else 0.0
	if m == "filler" and (float(live.get("slip", 0.0)) > 0.0 or broken() >= 0 or (RingFiller.is_on(own) and float(RingFiller.state(self)["broke"]) > 0.0)):
		return 1.0
	if _fallen(MACHINES.find(m)) or (m == "packer" and own_cell() and cell.is_jammed()):
		return 1.0
	if m == "labeler" and float(live["roll_t"]) > 0.0:
		return 1.0
	var low := LineStock.calls(self, m)
	if low >= 1.0:
		return low
	if m == "packer" and int(live["ready"]) > 0 and not own.get("stacker", false):
		return 0.9 if float(live["stack_t"]) > 0.0 else 0.0
	if every(m) > 0:
		return 1.0 if needs_care(m) else maxf(low, 0.4 if int(live["since"].get(m, 0)) * 2 >= every(m) else 0.0)
	if not by_hand(m):
		return low
	match m:
		"unload":
			if bool(live["dry"]) or bool(live["no_empties"]) or (_fullness(0) > 0.8 and not _has_room(0)):
				return 0.0
			return 1.0 - 0.9 * _fullness(0)
		"labeler":
			var on: Array = live["lab"]
			if not on.is_empty() and float(on[0]) >= takes(m) and not _has_room(2):
				return 0.0                                          # nowhere to put it: packing is what's needed
			return 0.0 if is_empty(1) and not _labeler_holds() else 0.1 + 0.9 * _fullness(1)
	if float(live["pack_t"]) > 0.0 or int(live["six"]) == 6:
		return maxf(0.5, _fullness(2))
	return 0.0 if is_empty(2) and int(live["six"]) == 0 else 0.1 + 0.9 * _fullness(2)

## How much person `n` thinks `m` needs them. Their own jobs come first; a shift lead looks for
## where the line is waiting for hands, and leaves what's already looked after.
func _need(n: int, m: String) -> float:
	var out := _calls(m)
	var free := n == lead()
	if out <= 0.0 or not (free or n in who_does(m)) and _someone_else(n, m):
		return 0.0
	if free:
		return out * (0.4 if _someone_else(n, m) else 1.0) + 0.3 * share(m, NO_HANDS)
	return out if n in who_does(m) else out * 0.7

func _someone_else(n: int, m: String) -> bool:
	return _doing[m].any(func(k: int) -> bool: return k != n and (person(k)["at"] == m or person(k)["to"] == m) and person(k)["away"] == "")

func _fullness(i: int) -> float:
	return clampf(float(on_belt(i).size() + on_table(i)) / maxf(capacity(i), 1.0), 0.0, 1.0)

## One's lying on this belt.
func _fallen(i: int) -> bool:
	return i >= 0 and i < 3 and on_belt(i).any(func(c: Array) -> bool: return float(c[2]) > 0.0)

## Everyone looks after the jobs they've been given. They stay while there's something to do,
## unless another of their jobs is much worse off, and don't walk far for next to nothing.
func _crew(dt: float) -> void:
	if float(live["helper"]) > 0.0:
		live["helper"] = float(live["helper"]) - dt
		if float(live["helper"]) <= 0.0:
			live["people"].resize(mini(live["people"].size(), own["crew"].size()))
	for n in people():
		var p := person(n)
		var worked: bool = p["now"]
		p["now"] = false
		var walking := float(p["walk"]) > 0.0 or str(p["away"]) != ""
		var f := minf(dt / MEMORY, 1.0)
		p["did"] = lerpf(float(p["did"]), 1.0 if worked else 0.0, f)
		p["went"] = lerpf(float(p["went"]), 1.0 if walking else 0.0, f)
		if str(p["away"]) != "":
			if float(p.get("gone", 0.0)) > 0.0:             # nobody draws this walk: it just takes a while
				p["gone"] = float(p["gone"]) - dt
				if float(p["gone"]) <= 0.0:
					back(n, p["away"])
			continue
		if walking:
			p["walk"] = float(p["walk"]) - dt
			if float(p["walk"]) <= 0.0:
				p["at"] = p["to"]
				p["to"] = ""
			continue
		var mine := JOBS.filter(func(m: String) -> bool: return n in _doing[m])
		if mine.is_empty():
			continue
		var at: String = p["at"]
		if at in mine and every(at) > 0 and int(live["since"].get(at, 0)) * 2 >= every(at):
			p["care"] = float(p["care"]) + dt * (float(hands[n]) if n < hands.size() else 1.0)   # right to the end
			p["now"] = true
			if float(p["care"]) >= care(at):
				p["care"] = 0.0
				live["since"][at] = 0
			continue
		p["care"] = 0.0
		if at in mine and LineStock.tend(self, n, at, dt):
			continue
		if worked and at == "packer" and (float(live["pack_t"]) > 0.0 or float(live["stack_t"]) > 0.0):
			continue                                          # not half way through
		var fetch := LineStock.to_fetch(self, n)
		if fetch != "":
			p["away"] = fetch
			p["gone"] = 0.0 if start_trip.is_valid() and start_trip.call(fetch, n) else LineStock.FETCH_S
			continue
		for trip: String in TRIPS:
			if trip != "samples" and driver() >= 0 and n != driver():
				continue                                         # it's brought to them
			if trip in mine and _calls(trip) > 0.0 and start_trip.call(trip, n):
				p["away"] = trip
				break
		if str(p["away"]) != "":
			continue
		mine = mine.filter(func(m: String) -> bool: return m in MACHINES)
		if mine.is_empty():
			continue
		var here := _need(n, at) if at in mine else -1.0
		p["idle"] = 0.0 if here > 0.0 else float(p["idle"]) + dt
		var best := ""
		var most := here + 0.35
		if here <= 0.0:                                       # nothing here: is it worth the walk yet?
			most = 0.0 if here < 0.0 or float(p["idle"]) > 2.0 else (0.3 if float(p["idle"]) > 0.6 else 0.99)
		for m: String in mine:
			if m == at:
				continue
			var need := _need(n, m)
			if need > most and (here <= 0.0 or need >= 0.75 or not at in jobs_of(n)):
				best = m
				most = need
		if not at in mine and best == "":
			best = main_job(n) if main_job(n) != "" else str(mine[0])
		if best != "":
			p["to"] = best
			p["all"] = maxf(stand(at if at != "" else best).distance_to(stand(best)) / WALK, 0.05)
			p["walk"] = p["all"]
			p["idle"] = 0.0

## Person `n` is back from a trip, at that end of the line.
func back(n: int, trip: String) -> void:
	var p := person(n)
	p["away"] = ""
	p["gone"] = 0.0
	p["at"] = LineStock.TRIPS.get(trip, {"empties": "unload", "cases": "packer", "samples": "filler"}.get(trip, ""))
	if trip in LineStock.TRIPS:
		LineStock.brought(self, trip)
	if trip == "samples":                 # they come back knowing how to set the fill heads
		live["drift"] = 0

## Seconds of someone's time each container takes at `m`.
func hand_time(m: String) -> float:
	var out := takes(m) / bite(m) if by_hand(m) else 0.0
	if every(m) > 0:
		out += care(m) / every(m)
	if m == "packer" and not own.get("stacker", false):
		out += STACK_S / 12.0
	if m == "labeler" and kind(m).has("roll"):
		out += float(kind(m)["change"]) * LineStock.each(self) / float(kind(m)["roll"])
	return out

## How many people's work there is with every machine keeping up, walking aside.
func work() -> float:
	var out := 0.0
	for m: String in MACHINES:
		out += hand_time(m)
	return out * minf(top_speed(slowest()), drop_pace())

## The job that's waited longest for a hand ("" = none worth mentioning).
func short_of_hands() -> String:
	var out := ""
	for m: String in MACHINES:
		if share(m, NO_HANDS) > (share(out, NO_HANDS) if out != "" else 0.1):
			out = m
	return out

func _and(words: Array) -> String:
	return str(words[0]) if words.size() == 1 else ", ".join(words.slice(0, -1)) + " and " + str(words[-1])

func _hands_hint(m: String) -> String:
	var who := who_does(m)
	if who.is_empty():
		return "Nobody does the %s, so the line stops there. Give someone that job." % JOB_NAMES[m]
	var n: int = who[0]
	if who_can(m).is_empty():
		var home := main_job(n)
		return "Person %d can't get to the %s: it's %d steps away, and the %s only lets them go %d. Bring those closer together, share the jobs out differently, or fit something there that needs less watching." % [n + 1, JOB_NAMES[m], steps(stand(home).distance_to(stand(m))), JOB_NAMES[home], steps(_ring_of(home))]
	var mine := jobs_of(n).map(func(j: String) -> String: return JOB_NAMES[j])
	var p := person(n)
	if str(p["away"]) != "":
		return "The %s waits while person %d is off with a pallet. Someone else could help out, or do the pallet runs." % [JOB_NAMES[m], n + 1]
	if mine.size() == 1 or who.size() > 1:
		return "The %s could use more hands, or a machine that does more by itself." % JOB_NAMES[m]
	if float(p["went"]) > 0.25:
		return "The %s waits while person %d walks: they do the %s and spend %d%% of their time walking. Bring those closer together (a U-turn does it), give bottles more room to wait so each trip is worth it, or share the jobs out differently." % [JOB_NAMES[m], n + 1, _and(mine), roundi(float(p["went"]) * 100.0)]
	return "The line runs at the pace of person %d, who does the %s. Share the jobs out differently, add someone, or fit something that needs less help. More room before the filler lets them get ahead before you start." % [n + 1, _and(mine)]

# ── In words ──────────────────────────────────────────────────────

func thing(many := true) -> String:
	return ("bottle" if is_bottle else "can") + ("s" if many else "")

## What the heads are missing, and why ("" = next to nothing).
func align_hint(inside := false) -> String:
	if RingFiller.is_on(own):
		return RingFiller.hint(self)
	var a := align()
	if a.is_empty():
		return ""
	if float(live.get("slip", 0.0)) > 0.0 and share("filler", NO_HANDS) > 0.05:
		return "One %s too many got through the gate, so the whole row stands between the heads. Whoever looks after the filler has to put it right. A gate that counts hardly ever does this." % thing(false)
	if bool(row("purge").get("blind", false)) or bool(row("fill").get("blind", false)):
		return "The filler won't start: a sensor doesn't see a %s where it should be. Look at the head spacing and the railings." % thing(false)
	var far := 0
	var which: Array[String] = []
	for h: String in ["purge", "fill", "cap"]:
		var here := 0
		for k in heads(h):
			if HeadAlign.missed(a, is_bottle, h, HeadAlign.along(a, is_bottle, h, k, false)):
				here += 1
		far += here
		if here > 0:
			which.append("%d %s" % [here, {"purge": "purging", "fill": "filling", "cap": "closing"}[h]])
	if far > 0:
		return "%d of the filler's heads miss%s (%s). %s" % [far, "" if far > 1 else "es", ", ".join(which), "The railings hold them off the middle." if absf(float(a["side"])) > HeadAlign.forgives("cap", is_bottle, a) else "The heads aren't spaced like the %s, and the mistake adds up along the row." % thing()]
	if broken() >= 0:
		return "The motor for the %s gave out. Whoever looks after the filler has to mend it. Fewer motors means fewer of these." % " and ".join(HeadDrive.rows(drive(), broken()).map(func(h: String) -> String: return head_name(h).to_lower()))
	if strain("cap") > 1.0:
		return "The %s need more power than their %s has, so caps leak and it wears out fast. Fit a stronger motor." % [head_name("cap").to_lower(), str(HeadDrive.kind(drive(), HeadDrive.motor(drive(), "cap"))["name"]).to_lower()]
	if maxf(strain("purge"), strain("fill")) > 1.0:
		return "One motor has too many heads to move, so it's slow and wears out fast."
	if inside and float(live.get("wait_air", 0.0)) > 0.08:
		var them := "Purged %s wait too long for beer, so air gets back in. " % thing()
		if heads("purge") > heads("fill"):
			return them + "You purge more at once than you can fill: take purge heads off, or add fill heads."
		if head_speed("cap") < head_speed("fill"):
			return them + "The fill heads can't take the next row until this one is closed: more %s would help." % head_name("cap").to_lower()
		return them + "Something keeps holding the filler up: a full belt after it, a motor that gives out, or nobody there."
	if inside and align().get("jet", false) and float(live.get("cap_air", 0.0)) > 0.08:
		return "Full %s stand open too long before they're closed, and the beer takes up air. A foam jet can't help with that: they need a cap sooner. More %s, or find what holds them up." % [thing(), head_name("cap").to_lower()]
	if inside and float(live.get("cap_air", 0.0)) > 0.08:
		var first := _foam_wait() + head_takes("cap")
		if first < HeadAlign.FOAM_UP * 0.92:
			return "The cap comes down before the foam reaches the top, so air stays in. Wait a little longer."
		if first > HeadAlign.FOAM_UP + HeadAlign.FOAM_STAYS + 0.08:
			return "The foam has dropped again before the cap comes down, and pulls air in. Don't wait so long."
		if not drive().is_empty() and HeadDrive.rows(drive(), HeadDrive.motor(drive(), "cap")).size() > 1:
			return "The %s share a motor and have to wait their turn, so the foam has dropped by the time they come down. Give them their own, or fit a foam jet." % head_name("cap").to_lower()
		return "The first ones are closed on foam, but the last ones wait so long that theirs drops and air gets in. As many %s as fill heads close them all at once, or a foam jet makes it foam again." % head_name("cap").to_lower()
	if float(live.get("waste", 0.0)) + float(live.get("air", 0.0)) > 0.05:
		if share("filler", NO_HANDS) < 0.02 and _settle() < 0.35:
			if int(a["eyes"]) == HeadAlign.LAST:
				return "The sensor sees the last %s standing still, but some of the others still wobble. Give them longer to settle, fit a gate that holds them steadier, or put a sensor on every one." % thing(false)
			return "Some %s are still wobbling when the heads come down. Give them longer to settle, or fit sensors that wait until they're still." % thing()
		var lost := roundi(float(live.get("waste", 0.0)) * 100.0)
		return "%s, because rows sometimes stand wrong under the heads. %s" % ["The filler loses about %d%% of the %s" % [lost, thing()] if lost > 0 else "Some %s keep air in them" % thing(),
			"A gate that counts lets in the right number, and a longer stand still stops the wobble." if inside else "Look inside it to see why."]
	return ""

## What to look at next. Every line runs; this says what it's losing time on.
func hint() -> String:
	if bool(live["dry"]):
		return "No more beer is coming, so the line is running itself empty."
	if share("packer", STUCK) > 0.5:
		return "Cases have nowhere to go. Bring an empty pallet to the end of the line."
	if bool(live["no_empties"]):
		return "Out of empties. Bring a pallet of empty %s to the unload table." % thing()
	var lots := 1.0 + float(live["ran"]) / 40.0
	if slope() > safe_slope() and float(live["falls"]) > lots:
		return "The way down from the pallet is steep (%d°), so %s tip over. A longer first belt makes it gentler, or pick another way down." % [roundi(slope()), thing()]
	if drop_falls() > 0.0 and float(live["falls"]) > lots:
		if drop().get("hurry", false):
			return "The first belt is too fast for the step drops, so %s topple off them. Slow it down, or pick another way down." % thing()
		return "%s knock each other over coming off the %s. A gentler way down would stop that." % [thing().capitalize(), str(drop()["name"]).to_lower()]
	for i in 3:
		if float(belt(i)["speed"]) > safe_speed() and not belt(i).get("eye", false) and float(live["falls"]) > lots:
			return "A belt is so fast that %s fall over when they run into the queue. Slow it down, or fit a queue sensor." % thing()
	if float(live["jams"]) > lots:
		return "The railings close in too sharply and %s wedge between them. Make the angle smaller, if the belt is long enough." % thing()
	for i in 3:
		if across(i) > 1 and rails_len(i) + TAIL > length(i):
			return "The railings need %d px and that belt isn't long enough. Open the angle, or lay a longer belt." % roundi(rails_len(i) + TAIL)
	if float(live["ran"]) < 12.0:
		return "Let it run for a moment to see where it slows down."
	for m: String in MACHINES:
		if who_can(m).is_empty() and share(m, NO_HANDS) > 0.05:
			return _hands_hint(m)
	for i in 3:
		if _fallen(i) and _at(MACHINES[i]) <= 0.0 and _at(MACHINES[i + 1]) <= 0.0:
			return "One has fallen over on the %s belt, and nobody's near to pick it up." % ["first", "second", "third"][i]
	if LineStock.hint(self) != "":
		return LineStock.hint(self)
	if align_hint() != "":
		return align_hint()
	if own_cell() and cell.hint() != "" and (slowest() == "packer" or cell.is_jammed()):
		return cell.hint()
	if short_of_hands() != "":
		return _hands_hint(short_of_hands())
	if low_fills() > 0.05 and slowest() == "filler":
		return "The fill heads have drifted, so some come up low and filling takes %d%% longer. Someone could take samples to the lab to set them right." % roundi(low_fills() * 100.0)
	var slow := slowest()
	if drop_is_slowest():
		return "Bottleneck: the %s can't let them down any faster. Pick a quicker way down." % str(drop()["name"]).to_lower()
	var why := {"unload": "The unload table can't keep up, so the filler waits for empties.",
		"filler": "The filler sets the pace now, and everything else keeps up.",
		"labeler": "The labeler is the slowest. The filler ends up standing still with full %s." % thing(),
		"packer": "Packing is the slowest. Everything before it backs up."}
	if slow == "filler" and RingFiller.is_on(own):
		return "The ring sets the pace. Turn it faster if every step still gets its time, or put more valves on."
	if slow == "filler":
		if heads("purge") * GAP / float(belt(0)["speed"]) > head_takes("fill") * 1.6 and slowest_heads() == "purge":
			return "The filler spends longer loading than filling. Speed up the first belt."
		if share("filler", STUCK) > 0.08:
			return "The filler sometimes has nowhere to put its %d full %s. Give the belt after it more room: longer, wider, or with a round table." % [heads("fill"), thing()]
		if share("filler", WAITING) > 0.12:
			return "The filler sometimes runs out of empties. Speed up the first belt, or the unload table."
		var short := {"purge": "Purging is what holds the filler back. More purge heads, or a rinser on the way down, would help.",
			"fill": "Filling is what holds the filler back. More fill heads would help%s." % (", and so would another %s" % head_name("cap").to_lower().trim_suffix("s") if heads("cap") * 2 < heads("fill") else ""),
			"cap": "The %s hold the filler back. Add one, or speed up the second belt." % head_name("cap").to_lower()}
		return str(why[slow]) + " " + str(short[slowest_heads()])
	return "Bottleneck: " + str(why[slow])
