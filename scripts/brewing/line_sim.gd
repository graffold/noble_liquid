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
const NAMES := {"unload": "Unload table", "filler": "Filler", "labeler": "Labeler", "packer": "Packing table"}
## The filler's own parts: how many it has is up to the player. Each row of heads works on all
## its bottles at once, then hands them on. s = how long that takes; start = what comes with it.
const HEADS := {
	"purge": {"start": 6, "max": 12, "price": 350, "s": 0.9, "about": "Blow CO2 in, so no air is left to spoil the beer."},
	"fill": {"start": 6, "max": 12, "price": 1200, "s": 1.1, "about": "A row fills together, and waits until every head has one."},
	"cap": {"start": 1, "max": 4, "price": 1800, "s": 0.18, "about": "Close them one each at a time, while the full row waits."},
}
const HEAD_NAMES := {"purge": "Purge heads", "fill": "Fill heads", "cap": "Crowners"}
## What each other machine can be: price, how many at a time, seconds each time.
## Labelers: roll = labels before it stops for more, change = how long that takes,
## cans = how much slower it is with cans.
const LEVELS := {
	"unload": [
		{"name": "By hand", "price": 0, "n": 3, "s": 0.9, "about": "A row of three at a time."},
		{"name": "Sweep arm", "price": 1500, "n": 6, "s": 1.2, "about": "Pushes six at a time off the pallet."},
		{"name": "Layer pusher", "price": 5000, "n": 12, "s": 1.8, "about": "Twelve at a time. Needs a wide first belt to land on."}],
	"labeler": [
		{"name": "Hand-fed roller", "price": 0, "n": 1, "s": 0.36, "roll": 80, "change": 6.0, "about": "Someone feeds each one through. Rolls of 80 labels."},
		{"name": "Wrap-around", "price": 2500, "n": 1, "s": 0.25, "roll": 120, "change": 6.0, "about": "Sticky labels off a roll of 120. A good all-rounder."},
		{"name": "Cold glue", "price": 4200, "n": 1, "s": 0.19, "roll": 400, "change": 20.0, "cans": 1.8, "about": "Paper labels, 400 before a long stop to refill. Slow on cans, where the glue slips."},
		{"name": "Shrink sleeve", "price": 6500, "n": 1, "s": 0.15, "roll": 200, "change": 9.0, "about": "Slides a sleeve on and shrinks it with heat. The fastest, on anything."}],
	"packer": [
		{"name": "Packed by hand", "price": 0, "n": 6, "s": 2.1, "about": "Six packs made up on a table."},
		{"name": "Handle press", "price": 2000, "n": 6, "s": 1.5, "about": "Presses the carrier on all six at once."},
		{"name": "Press and case folder", "price": 5500, "n": 6, "s": 0.95, "about": "Folds the cases too."}],
}
const EYE_PRICE := 350        # a sensor that slows a belt just before its queue
const EYE_SEES := 45.0        # ... from this far off

var own: Dictionary
var live: Dictionary
var is_bottle := true
var rng := RandomNumberGenerator.new()

# The world the line stands in. Each is called for ONE container (= one case's worth).
var take_empty: Callable = func() -> bool: return true      # false = no empties left
var take_beer: Callable = func() -> bool: return true       # false = the tank's dry
var give_case: Callable = func() -> bool: return true       # false = no room on the pallet

var _left := 0.0
var _paths: Array = []       # belt → {pts, at, len}

func _init(state: Dictionary, bottle: bool) -> void:
	own = state
	is_bottle = bottle
	if not own.has("live"):
		own["live"] = blank_live()
	live = own["live"]
	relay()

static func new_belt(pts: Array, across := 1) -> Dictionary:
	return {"pts": pts, "across": across, "speed": 70.0, "rail": 20.0, "table": -1, "drop": "ramp", "eye": false}   # table = the corner it's on

static func blank_live() -> Dictionary:
	return {"belts": [[], [], []], "tables": [[], [], []], "drop": [], "drop_t": 0.0, "jam": [0.0, 0.0, 0.0], "jams": 0, "falls": 0, "cases": 0,
		"heads": {}, "dry": false, "no_empties": false,
		"unload_t": 0.0, "label": 0.0, "labelled": false, "roll": LEVELS["labeler"][0]["roll"], "roll_t": 0.0,
		"six": 0, "pack_t": 0.0, "packs": 0, "ready": 0,
		"share": {"unload": [0.0, 0.0, 0.0], "filler": [0.0, 0.0, 0.0], "labeler": [0.0, 0.0, 0.0], "packer": [0.0, 0.0, 0.0]},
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
	return INF if at == INF else maxf(at - TABLE_R, 1.0)

func table_out(i: int) -> float:
	var at := table_at(i)
	return INF if at == INF else minf(at + TABLE_R, length(i) - 1.0)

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
	return extra + int((room - TABLE_R * 2.0 * across(i)) / GAP) + TABLE_HOLDS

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
	for k in on.size():
		var c: Array = on[k]
		var s: float = c[0]
		if float(c[2]) > 0.0:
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
	_hold(i, live["tables"][i], table_in(i), table_out(i), TABLE_HOLDS, TABLE_S, dt)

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
		held.append([0.0, held.size() / 10])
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
	return kind(m)["s"] * (1.0 if is_bottle else CAN_PACE * float(kind(m).get("cans", 1.0)))

## How many of these heads the filler has.
func heads(h: String) -> int:
	return clampi(int(own.get("heads", {}).get(h, HEADS[h]["start"])), 1, HEADS[h]["max"])

func set_heads(h: String, n: int) -> void:
	if not own.has("heads"):
		own["heads"] = {}
	own["heads"][h] = clampi(n, 1, HEADS[h]["max"])

func head_takes(h: String) -> float:
	return HEADS[h]["s"] * (1.0 if is_bottle else CAN_PACE) * (RINSED if h == "purge" and drop().get("rinse", false) else 1.0)

## What's at a row of heads: waiting to start, being worked on, done.
func row(h: String) -> Dictionary:
	if not live["heads"].has(h):
		live["heads"][h] = {"in": 0, "work": 0, "out": 0, "t": 0.0}
	return live["heads"][h]

func held(h: String) -> int:
	var r := row(h)
	return int(r["in"]) + int(r["work"]) + int(r["out"])

## Full ones at the filler.
func _full() -> int:
	return int(row("fill")["work"]) + int(row("fill")["out"]) + held("cap")

## The most one row of heads can do, in containers a second.
func head_speed(h: String) -> float:
	var n := heads(h)
	match h:
		"purge":             # a row has to come in off the belt first
			return n / (head_takes("purge") + n * GAP / float(belt(0)["speed"]))
		"fill":              # and wait while the crowners work through it
			return n / (head_takes("fill") + (ceili(float(n) / heads("cap")) - 1) * head_takes("cap"))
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
			return head_speed(slowest_heads())
		"labeler":
			var roll: int = kind(m)["roll"]
			return minf(roll / (roll * takes(m) + float(kind(m)["change"])), minf(float(belt(1)["speed"]), float(belt(2)["speed"]) * across(2)) / GAP)
	return minf(bite(m) / takes(m), float(belt(2)["speed"]) / GAP)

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

## Everything that was started has been packed and there's nothing to go on with.
func is_finished() -> bool:
	return _filler_done() and _full() == 0 and is_empty(1) and is_empty(2) \
		and not _labeler_holds() and int(live["six"]) == 0 and int(live["packs"]) == 0 and int(live["ready"]) == 0 and float(live["pack_t"]) <= 0.0

## Full ones anywhere on the line (they're some beer's, so another beer has to wait).
func has_beer() -> bool:
	return _full() > 0 or not is_empty(1) or not is_empty(2) \
		or _labeler_holds() or int(live["six"]) > 0 or int(live["packs"]) > 0 or int(live["ready"]) > 0

func _labeler_holds() -> bool:
	return float(live["label"]) > 0.0 or bool(live["labelled"])

func step(seconds: float) -> void:
	_left += seconds
	while _left >= STEP:
		_left -= STEP
		_step(STEP)

func _step(dt: float) -> void:
	var was: int = live["cases"]
	_note("packer", _packer(dt), dt)
	_run_belt(2, dt)
	_note("labeler", _labeler(dt), dt)
	_run_belt(1, dt)
	_note("filler", _filler(dt), dt)
	_run_belt(0, dt)
	_note("unload", _unload(dt), dt)
	live["ran"] = float(live["ran"]) + dt
	live["rate"] = lerpf(float(live["rate"]), float(int(live["cases"]) - was) / dt, minf(dt / MEMORY, 1.0))

enum { BUSY, WAITING, STUCK }

func _note(m: String, what: int, dt: float) -> void:
	var sh: Array = live["share"][m]
	for k in 3:
		sh[k] = lerpf(float(sh[k]), 1.0 if k == what else 0.0, minf(dt / MEMORY, 1.0))
	live["share"][m] = sh
	live["now_" + m] = what

func share(m: String, what: int) -> float:
	var sh: Array = live["share"][m]
	var all := float(sh[0]) + float(sh[1]) + float(sh[2])
	return float(sh[what]) / all if all > 0.0 else 0.0

func _unload(dt: float) -> int:
	if bool(live["dry"]):
		return WAITING
	live["unload_t"] = float(live["unload_t"]) - dt
	if float(live["unload_t"]) > 0.0:
		return BUSY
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
		due -= 1
	live["row"] = due
	if due > 0:
		return STUCK
	live["unload_t"] = takes("unload")
	return BUSY

## Purge heads → fill heads → crowners. A purged row can wait in front of the fill heads; a full
## row has to stay under them until the crowners have taken it.
func _filler(dt: float) -> int:
	var moved := false
	var busy := false
	for h: String in HEADS:
		busy = _work(h, dt) or busy
	var purge := row("purge")
	var fill := row("fill")
	var cap := row("cap")
	while cap["out"] > 0 and _has_room(1):
		_put(1)
		cap["out"] -= 1
		moved = true
		if across(1) == 1:
			break
	if _is_open(cap):
		moved = _hand_on(fill, cap, heads("cap")) or moved
	moved = _hand_on(purge, fill, heads("fill") * 2) or moved
	if _is_open(purge) and purge["in"] < heads("purge") and not bool(live["dry"]) and _take(0):
		purge["in"] += 1
		moved = true
	# start a row when every head has one, or when no more are coming
	var last: bool = live["no_empties"] and is_empty(0)
	if _is_open(purge) and purge["in"] > 0 and (purge["in"] >= heads("purge") or last):
		_start("purge", purge["in"])
	last = last and held("purge") == 0
	if _is_open(fill) and fill["in"] > 0 and not bool(live["dry"]) and (fill["in"] >= heads("fill") or last):
		var filled := 0
		var want := mini(int(fill["in"]), heads("fill"))
		while filled < want and take_beer.call():
			filled += 1
		live["dry"] = filled < want
		if filled > 0:
			_start("fill", filled)
	last = (last and held("fill") == 0) or (bool(live["dry"]) and fill["work"] + fill["out"] == 0)
	if _is_open(cap) and cap["in"] > 0 and (cap["in"] >= heads("cap") or last):
		_start("cap", cap["in"])
	# loading and pushing out are part of the job, as long as they keep coming
	live["still"] = 0.0 if moved or busy else float(live.get("still", 0.0)) + dt
	if float(live["still"]) < GAP / minf(float(belt(0)["speed"]), float(belt(1)["speed"])) * 1.3:
		return BUSY
	return STUCK if cap["out"] > 0 else WAITING

func _is_open(r: Dictionary) -> bool:
	return r["work"] == 0 and r["out"] == 0

func _start(h: String, n: int) -> void:
	var r := row(h)
	r["in"] -= n
	r["work"] = n
	r["t"] = head_takes(h)

func _work(h: String, dt: float) -> bool:
	var r := row(h)
	if r["work"] == 0:
		return false
	r["t"] = float(r["t"]) - dt
	if r["t"] <= 0.0:
		r["out"] = r["work"]
		r["work"] = 0
	return true

func _hand_on(from: Dictionary, to: Dictionary, room: int) -> bool:
	var n := mini(int(from["out"]), room - int(to["in"]))
	if n <= 0:
		return false
	from["out"] -= n
	to["in"] += n
	return true

func _labeler(dt: float) -> int:
	if float(live["roll_t"]) > 0.0:
		live["roll_t"] = float(live["roll_t"]) - dt
		return BUSY
	if bool(live["labelled"]):
		if not _has_room(2):
			return STUCK
		_put(2)
		live["labelled"] = false
	if float(live["label"]) <= 0.0:
		if not _take(1):
			return WAITING
		live["label"] = takes("labeler")
	live["label"] = float(live["label"]) - dt
	if float(live["label"]) <= 0.0:
		live["label"] = 0.0
		live["labelled"] = true
		live["roll"] = int(live["roll"]) - 1
		if int(live["roll"]) <= 0:
			live["roll"] = kind("labeler")["roll"]
			live["roll_t"] = kind("labeler")["change"]
	return BUSY

func _packer(dt: float) -> int:
	while int(live["ready"]) > 0 and give_case.call():
		live["ready"] = int(live["ready"]) - 1
		live["cases"] = int(live["cases"]) + 1
	# what's left at the end of a run goes in a part pack
	var last: bool = _filler_done() and _full() == 0 and is_empty(1) \
		and is_empty(2) and not _labeler_holds()
	if int(live["ready"]) > 0:
		return STUCK
	if int(live["six"]) < 6 and _take(2):
		live["six"] = int(live["six"]) + 1
	if float(live["pack_t"]) > 0.0:
		live["pack_t"] = float(live["pack_t"]) - dt
		if float(live["pack_t"]) <= 0.0:
			live["packs"] = int(live["packs"]) + int(live.get("packing", 6))
			live["packing"] = 0
	if float(live["pack_t"]) <= 0.0:
		if int(live["packs"]) >= 12 or (last and int(live["packs"]) > 0 and int(live["six"]) == 0):
			live["ready"] = int(live["packs"])
			live["packs"] = 0
			return BUSY
		if int(live["six"]) == 6 or (last and int(live["six"]) > 0):
			live["packing"] = live["six"]
			live["six"] = 0
			live["pack_t"] = takes("packer")
			return BUSY
		return WAITING
	return BUSY

## Switch a machine for a better one, or back. What's inside it stays.
func set_level(m: String, n: int) -> void:
	if not own.has("levels"):
		own["levels"] = {}
	own["levels"][m] = clampi(n, 0, LEVELS[m].size() - 1)

# ── In words ──────────────────────────────────────────────────────

func thing(many := true) -> String:
	return ("bottle" if is_bottle else "can") + ("s" if many else "")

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
	var slow := slowest()
	if drop_is_slowest():
		return "Bottleneck: the %s can't let them down any faster. Pick a quicker way down." % str(drop()["name"]).to_lower()
	var why := {"unload": "The unload table can't keep up, so the filler waits for empties.",
		"filler": "The filler sets the pace now, and everything else keeps up.",
		"labeler": "The labeler is the slowest. The filler ends up standing still with full %s." % thing(),
		"packer": "Packing is the slowest. Everything before it backs up."}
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
