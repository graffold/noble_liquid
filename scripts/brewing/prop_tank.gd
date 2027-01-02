# prop_tank.gd — the yeast propagation tank: a little yeast and some wort go in, a lot of yeast
# comes out.
#
# A CellarGear piece ("yeast_prop_tank") that pipe and hoses can join, like a fermentor. Its state
# is the fifth thing in its FixtureMover.gear entry, and everything that happens in it is worked
# out on that (step() and friends), so it grows whichever room the player is in (TankAutomation).
#
#   wort in    food. By a knockout program (PanelKnockout), from the lab's reserve, or from malt extract
#   yeast in   from a fermentor's cone by a program (PanelYeast), from storage, or the lab's flask
#   growing    each gallon feeds so many new cells. Air and warmth make it quick; without air most
#              of the food is wasted, and far too little yeast to start with makes it slow
#   settling   with the air off and the food gone the yeast sinks, and then it comes out thick.
#              Let out while it's still mixed it's mostly liquid, and a keg fills with little yeast
#   waiting    yeast with nothing to eat dies off, slowly if it's cold
#
# The numbers for a full tank are the lab's (YeastPropModel), so it's rated for 15 BBL of ale.
class_name PropTank
extends CellarGear

const PIECE := "yeast_prop_tank"
const TANKS_GROUP := "yeast_prop_tanks"
const CAPACITY := 31.0
const ML_PER_GAL := 3785.41
const SLURRY_B := 5000.0       # billion cells in a gallon of settled yeast
const DOUBLING_H := 3.0        # hours for the cells to double, warm and with air
const BEST_F := 78.0
const DEADLY_F := 95.0
const NO_AIR_SPEED := 0.5
const NO_AIR_YIELD := 0.4      # share of the food that turns into yeast without air
const SETTLES_IN := 20.0       # minutes for most of it to sink
const WARMS := 12.0            # °F an hour
const STEP_MIN := 5.0
const SET_MIN := 34
const SET_MAX := 96
const WASH_MIN := 30.0
const WASH_GAL := 10.0
const EXTRACT_PER_GAL := 3.0   # dollars of malt extract in a gallon of wort
const MS := [1.5, 2.6]         # conductivity of wort with nothing left in it, and fresh
const VALVE_AT := Vector3(0, -0.37, 0.22)

var tank_id: int:
	get: return int(entry[4]["prop"])
var meters: Array:
	get: return entry[4]["meters"]

static func new_state(n: int) -> Dictionary:
	return {"prop": n, "gal": 0.0, "food": 0.0, "live": 0.0, "dead": 0.0, "strain": "", "family": 0, "gen": 1,
			"burden": 0.0, "bad": false, "risky": false, "dirty": false, "temp": 68.0, "set": 75.0, "air": false, "still": 0.0, "at": -1.0, "meters": []}

static func is_prop(s: Dictionary) -> bool:
	return s.has("prop")

static func all() -> Array[Node]:
	return (Engine.get_main_loop() as SceneTree).get_nodes_in_group(TANKS_GROUP).filter(func(t: Node) -> bool: return not t.is_queued_for_deletion())

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

# ─── The rules ───────────────────────────────────────────────────────────────

## New cells (billions) a gallon of wort can feed.
static func food_per_gal() -> float:
	return YeastPropModel.yield_for_volume_ml(ML_PER_GAL)

static func cells(s: Dictionary) -> float:
	return float(s["live"]) + float(s["dead"])

static func alive(s: Dictionary) -> float:
	return float(s["live"]) / cells(s) if cells(s) > 0.0 else 0.0

## 0 … 1: how far along it is. 1 = there's nothing left to eat.
static func grown(s: Dictionary) -> float:
	var end := float(s["live"]) + float(s["food"]) * (1.0 if s["air"] else NO_AIR_YIELD)
	return float(s["live"]) / end if end > 0.0 else 0.0

static func growing(s: Dictionary) -> bool:
	return float(s["live"]) > 0.0 and float(s["food"]) > 0.0 and _warmth(s["temp"]) > 0.0

static func _warmth(f: float) -> float:
	return maxf(1.0 - pow((f - BEST_F) / 36.0, 2.0), 0.0) if f < DEADLY_F else 0.0

## How much yeast it started on, against what the lab would call enough (1 = fine, or more).
static func start_health(s: Dictionary) -> float:
	return minf(YeastPropModel.step_seed_health(s["live"], float(s["gal"]) * ML_PER_GAL), 1.0)

## Hours until the food is gone, as things are now (INF = never).
static func hours_left(s: Dictionary) -> float:
	if not growing(s):
		return INF
	var t: Dictionary = s.duplicate()
	var h := 0.0
	while float(t["food"]) > 0.0 and h < 96.0:
		_grow(t, 15.0)
		h += 0.25
	return h

## 0 … 1: how much of it has sunk into the cone.
static func settled(s: Dictionary) -> float:
	return 1.0 - exp(-float(s["still"]) / SETTLES_IN)

## Brings a tank up to the clock.
static func catch_up(s: Dictionary, now: float) -> void:
	var left := now - float(s["at"])
	if float(s["at"]) < 0.0 or left < 0.0:
		left = 0.0
	s["at"] = now
	while left > 0.0:
		step(s, minf(left, STEP_MIN))
		left -= STEP_MIN

static func step(s: Dictionary, minutes: float) -> void:
	s["temp"] = move_toward(float(s["temp"]), float(s["set"]), WARMS * minutes / 60.0)
	_grow(s, minutes)
	# moving air or working yeast keeps it all mixed
	s["still"] = 0.0 if s["air"] or growing(s) else float(s["still"]) + minutes

static func _grow(s: Dictionary, minutes: float) -> void:
	var live: float = s["live"]
	if live <= 0.0:
		return
	var h := minutes / 60.0
	if float(s["temp"]) >= DEADLY_F:
		_die(s, 1.0 - pow(0.5, h))
	elif growing(s):
		var pace := _warmth(s["temp"]) * (1.0 if s["air"] else NO_AIR_SPEED) * maxf(start_health(s), 0.25)
		var use := 1.0 if s["air"] else NO_AIR_YIELD
		var more := minf(live * (pow(2.0, h * pace / DOUBLING_H) - 1.0), float(s["food"]) * use)
		s["live"] = live + more
		s["food"] = maxf(float(s["food"]) - more / use, 0.0)
		if float(s["food"]) < 0.01:
			s["food"] = 0.0
	elif float(s["food"]) <= 0.0:              # a hundredth a day in the cold, a tenth in the warm
		_die(s, h / 24.0 * lerpf(0.01, 0.10, clampf((float(s["temp"]) - 40.0) / 35.0, 0.0, 1.0)))

static func _die(s: Dictionary, share: float) -> void:
	var gone := float(s["live"]) * clampf(share, 0.0, 1.0)
	s["live"] = float(s["live"]) - gone
	s["dead"] = float(s["dead"]) + gone

static func room(s: Dictionary) -> float:
	return maxf(CAPACITY - float(s["gal"]), 0.0)

## `gal` of something run in: wort feeds the yeast, anything else only thins it.
static func pour_in(s: Dictionary, what: String, gal: float, temp_f: float) -> void:
	gal = minf(gal, room(s))
	if gal <= 0.0:
		return
	_first_in(s)
	var had: float = s["gal"]
	s["temp"] = (had * float(s["temp"]) + gal * temp_f) / (had + gal)
	s["gal"] = had + gal
	s["still"] = 0.0
	if what == "wort":
		s["food"] = float(s["food"]) + gal * food_per_gal()

## Yeast of another strain in the same tank takes on the name of whichever there's more of.
static func pitch(s: Dictionary, batch: YeastBatch) -> void:
	_first_in(s)
	var live := batch.cell_count_billions * batch.viability
	if live > float(s["live"]):
		s["strain"] = batch.yeast_name
		s["family"] = batch.yeast_family
	s["gen"] = maxi(int(s["gen"]), batch.generation) if cells(s) > 0.0 else batch.generation
	s["burden"] = maxf(float(s["burden"]), batch.off_flavor_burden)
	s["bad"] = s["bad"] or batch.contaminated
	s["live"] = float(s["live"]) + live
	s["dead"] = float(s["dead"]) + batch.cell_count_billions - live
	s["gal"] = minf(float(s["gal"]) + batch.slurry_pints / 8.0, CAPACITY)
	s["still"] = 0.0

## The first thing into a tank that wasn't washed may pick something up.
static func _first_in(s: Dictionary) -> void:
	if float(s["gal"]) <= 0.0 and cells(s) <= 0.0 and s["dirty"]:
		s["risky"] = true
		s["bad"] = randf() < HardPipe.DIRTY_RISK
	s["dirty"] = true

## The next `gal` out of the cone, as a pipe holds it. "live" and "dead" are billions a gallon.
static func draw_off(s: Dictionary, gal: float) -> Dictionary:
	var had: float = s["gal"]
	gal = minf(gal, had)
	if gal <= 0.0:
		return {}
	var mixed := cells(s) / had
	var out := minf(lerpf(mixed, maxf(SLURRY_B, mixed), settled(s)) * gal, cells(s))
	var share := out / cells(s) if cells(s) > 0.0 else 0.0
	if gal >= had - 0.0001:
		share = 1.0
	var live := float(s["live"]) * share
	var dead := float(s["dead"]) * share
	s["live"] = float(s["live"]) - live
	s["dead"] = float(s["dead"]) - dead
	s["food"] = float(s["food"]) * (1.0 - gal / had)
	s["gal"] = had - gal
	var f := PipeMeters.fluid("yeast" if live + dead > gal * food_per_gal() * 0.2 else "wort" if float(s["food"]) > 0.0 else "beer", s["temp"], _cloudy((live + dead) / gal))
	f.merge({"live": live / gal, "dead": dead / gal, "good": 1.0 if f["what"] == "yeast" else 0.0})
	if float(s["gal"]) <= 0.001:
		empty(s)
	return f

## How cloudy liquid with that many billion cells a gallon looks: thick yeast reads like a cone's.
static func _cloudy(per_gal: float) -> float:
	return 0.2 + 0.7 * minf(per_gal / food_per_gal(), 1.0) if per_gal < food_per_gal() * 2.0 else float(PipeMeters.FLUIDS["yeast"]["cloudy"])

## Everything out. It has to be washed before the next one.
static func empty(s: Dictionary) -> void:
	for k: String in ["gal", "food", "live", "dead", "still", "burden"]:
		s[k] = 0.0
	s["strain"] = ""
	s["gen"] = 1
	s["bad"] = false
	s["risky"] = false
	s["air"] = false

## `live` + `dead` billion cells of this tank's yeast, as the brewery stores it.
static func batch_of(s: Dictionary, live: float, dead: float, gal: float) -> YeastBatch:
	var b := YeastBatch.new()
	b.yeast_name = s["strain"]
	b.yeast_family = int(s["family"])
	b.generation = int(s["gen"])
	b.viability = live / maxf(live + dead, 0.001)
	b.cell_count_billions = live + dead
	b.cell_count_known = true
	b.slurry_pints = gal * 8.0
	b.harvest_method = YeastBatch.HarvestMethod.VESSEL
	b.harvest_game_day = _root().get_node("TimeManager").total_day_count()
	b.contaminated = s["bad"]
	b.off_flavor_burden = float(s["burden"])
	return b

## BBL of a standard ale (or lager) that the yeast in there is enough for.
static func pitches(s: Dictionary, lager := false) -> float:
	return YeastBatch.pitchable_bbl(s["live"], 1.0, YeastPropModel.REF_OG, lager)

## What's holding it back, or what's next, in words.
static func hint(s: Dictionary) -> String:
	if float(s["gal"]) <= 0.0 and cells(s) <= 0.0:
		return "It hasn't been washed since the last yeast. Wash it, or the next one may pick something up." if s["dirty"] else "Pour in wort, then a little yeast."
	if float(s["temp"]) >= DEADLY_F:
		return "It's so hot in there that the yeast is dying."
	if float(s["live"]) <= 0.0:
		return "There's wort but no yeast in it yet." if cells(s) <= 0.0 else "All the yeast is dead. Pour it away."
	if float(s["food"]) > 0.0:
		if _warmth(s["temp"]) <= 0.0:
			return "It's too cold to grow. Warm it up."
		if not s["air"]:
			return "It's growing without air, so it's slow and most of the wort goes to waste."
		if start_health(s) < 0.6:
			return "That's very little yeast for this much wort, so it will be slow to get going."
		if float(s["temp"]) < 62.0:
			return "It's growing, but it would go quicker if it was warmer."
		return "It was filled without a wash, so it may have picked something up." if s["risky"] else ""
	if s["air"]:
		return "It's done growing. Stop the air, and the yeast sinks into the cone."
	if settled(s) < 0.9:
		return "The yeast is sinking. Wait a little, or it comes out thin."
	return "It's ready to use. It has nothing left to eat, so cool it if it has to wait." if float(s["temp"]) > 45.0 else ""

# ─── On the floor ────────────────────────────────────────────────────────────

func _ready() -> void:
	super()
	add_to_group(TANKS_GROUP)
	name = "PropTank_%d" % tank_id             # a save finds it by this, to put its pipe back on
	var art := PropTankArt.new()
	art.name = "Works"
	art.state = entry[4]
	add_child(art)
	var v := TankValve.new()
	v.name = "FrontValve"
	v.valve_id = "bottom_cone"
	v.valve_size = 14.0
	v.valve_offset = HotWaterTankArt.spot(VALVE_AT)
	add_child(v)
	_add_zone(foot_at(item, Vector2.ZERO, flipped))
	PipeMeters.show_on(self)

func get_display_name() -> String:
	return "Prop tank %d" % tank_id

func beer_fill_fraction() -> float:
	return float(entry[4]["gal"]) / CAPACITY

## What its meters see (PipeMeters.in_tank).
func contents() -> Dictionary:
	var s: Dictionary = entry[4]
	if float(s["gal"]) <= 0.0:
		return {"level": 0.0}
	# a settled tank is clear at the meter: the yeast is down in the cone
	# and as the food is eaten the conductivity falls, which is how a program knows it's done
	return {"what": "yeast" if cells(s) > 0.0 else "wort", "temp": s["temp"], "level": beer_fill_fraction(),
			"ms": lerpf(MS[0], MS[1], minf(float(s["food"]) / (float(s["gal"]) * food_per_gal()), 1.0)),
			"cloudy": lerpf(_cloudy(minf(cells(s) / float(s["gal"]), food_per_gal())), 0.2, settled(s))}

func busy_reason() -> String:
	if float(entry[4]["gal"]) > 0.0 or cells(entry[4]) > 0.0:
		return "%s isn't empty. Take out what's in it first." % get_display_name()
	return ""

func take_away() -> void:
	PipeMeters.take_all_off(self)
	HeaderRouter.disconnect_equipment(self)
	super()

## A batch of yeast goes in, from wherever it was.
func store_yeast(batch: YeastBatch) -> void:
	pitch(entry[4], batch)
