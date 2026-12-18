# bottle_conditioning.gd — gueuze-style blends referment in the bottle (user 12-07).
#
# Real gueuze: young lambic still has sugar; old lambic has depth but none.
# Blend them, bottle it STILL, and the young beer's sugar ferments in the
# sealed bottle — that's where the champagne fizz comes from. Blenders cellar
# the bottles at least ~6 months before release, and Brett keeps working the
# whole time (a little more funk, drier).
#
# In the game every pallet bottled off the Sour Blending Tank conditions in the
# Sour Warehouse, a pure function of the calendar (like the sour clock):
#   • it needs DAYS of "effective" time — warmer room = faster (the same room
#     model and SourTimeline.rate_for_temp as the barrels);
#   • the blend's leftover sugar (stamped at bottling) decides how it comes out:
#       lively (just right)      → full quality
#       gentle (a bit low)       → fine
#       flat   (no sugar at all) → it never carbonates: ×0.9 — the blend needed young beer
#       gusher (too much sugar)  → bottles blow in the racks: lose GUSH_LOSS of the
#                                  cases, and the rest gush when opened: ×0.92
#   • it can't leave the warehouse (Sealed Bottles hatch / grabbing a case)
#     until it's conditioned. finish() bakes the result into the case data.
extends RefCounted
class_name BottleConditioning

const DAYS := 182                  # ~6 months in the bottle
const GUSH_LOSS := 0.08            # share of a gusher's bottles that blow in the racks
const BRETT_NOTES := {"barnyard": 0.08, "leather": 0.05}   # what Brett adds in the bottle
const ROOM_BASE_F := 60.0          # the warehouse with no weather (BarrelPallet.ROOM_BASE_F)
const ROOM_FOLLOW := 0.35          # how far the room follows the outdoor air

## Does this packaged data still need to condition before it can leave?
static func needs(data: Dictionary) -> bool:
	return data.has("conditioning") and not bool(data.get("conditioned", false))

## Stamp a freshly bottled blend: the clock starts today, its sugar is remembered,
## and the score kept aside is the one BEFORE fizz (fizz comes from the bottle).
static func start(data: Dictionary, today: int, base_score: float) -> void:
	data["conditioning"] = {"start_day": today, "sugar": float(data.get("residual_sugar", 0.0)),
		"base_score": base_score}
	data["conditioned"] = false

static func _air(day: int) -> float:
	var ml := Engine.get_main_loop() as SceneTree
	var wm = ml.root.get_node_or_null("/root/WeatherManager") if ml else null
	if wm and wm.has_method("air_temp_on_day"):
		return float(wm.air_temp_on_day(day))
	return ROOM_BASE_F

## The warehouse's average temperature between two days (sampled weekly).
static func room_mean_f(from_day: int, to_day: int) -> float:
	if to_day <= from_day:
		return ROOM_BASE_F + (_air(from_day) - ROOM_BASE_F) * ROOM_FOLLOW
	var s := 0.0
	var n := 0
	var d := from_day
	while d <= to_day:
		s += _air(d)
		n += 1
		d += 7
	return ROOM_BASE_F + (s / float(n) - ROOM_BASE_F) * ROOM_FOLLOW

## The room on one day.
static func room_f(day: int) -> float:
	return ROOM_BASE_F + (_air(day) - ROOM_BASE_F) * ROOM_FOLLOW

## Effective conditioning days between two days: each week runs at the speed of
## that week's room temperature (SourTimeline.rate_for_temp).
static func eff_between(from_day: int, to_day: int) -> float:
	var eff := 0.0
	var d := from_day
	while d < to_day:
		var chunk: int = mini(7, to_day - d)
		eff += float(chunk) * SourTimeline.rate_for_temp(room_f(d))
		d += 7
	return eff

## Where the bottles are: {progress 0-1, eff_days, days_left, room_f, fizz, done}.
## days_left walks forward through the coming weather (the calendar is known).
static func state(data: Dictionary, today: int) -> Dictionary:
	var c: Dictionary = data.get("conditioning", {})
	if c.is_empty():
		return {"progress": 1.0, "eff_days": 0.0, "days_left": 0, "room_f": ROOM_BASE_F, "fizz": "", "done": true}
	var start_day: int = int(c.get("start_day", today))
	var eff: float = eff_between(start_day, today)
	var p: float = clampf(eff / float(DAYS), 0.0, 1.0)
	var left := 0
	var need: float = float(DAYS) - eff
	var d := today
	while need > 0.0 and left < 1000:
		var r: float = SourTimeline.rate_for_temp(room_f(d))
		if need <= 7.0 * r:
			left += int(ceil(need / r))
			break
		need -= 7.0 * r
		left += 7
		d += 7
	return {"progress": p, "eff_days": eff, "days_left": left, "room_f": room_mean_f(start_day, today),
		"fizz": fizz_word(float(c.get("sugar", 0.0)), p), "done": p >= 1.0}

## What the bottles are doing, from the sugar they were bottled with.
static func fizz_word(sugar: float, progress: float) -> String:
	var c: Array = SourTimeline.carbonation(sugar)
	var end_word := String(c[0])
	if progress >= 1.0:
		return end_word
	if end_word == "flat":
		return "not carbonating (no sugar to ferment)"
	if end_word == "gusher risk":
		return "building pressure fast — too much sugar"
	return "carbonating"

## The finished bottle: flavor + Brett, score × fizz, and gusher losses.
## Mutates and returns data; cases_lost says how many cases blew.
static func finish(data: Dictionary, cases: int) -> Dictionary:
	var c: Dictionary = data.get("conditioning", {})
	var sugar: float = float(c.get("sugar", 0.0))
	var carb: Array = SourTimeline.carbonation(sugar)
	var mult: float = float(carb[1])
	var base: float = float(c.get("base_score", data.get("total_score", 60.0)))
	var score: float = clampf(base * mult, 0.0, 100.0)
	data["flavor_profile"] = FlavorProfile.merged(data.get("flavor_profile", {}), [BRETT_NOTES])
	data["total_score"] = score
	data["grade"] = BeerQualityCalculator._grade_from_score(score)
	data["bottle_fizz"] = String(carb[0])
	data["residual_sugar"] = 0.0
	data["conditioned"] = true
	var lost := 0
	if String(carb[0]) == "gusher risk":
		lost = int(round(float(cases) * GUSH_LOSS))
	data["cases_lost_gushing"] = lost
	return data

## A short tag for the pallet label: "Conditioning 71% · ~45 d · too sweet!".
static func short_line(data: Dictionary, today: int) -> String:
	if not data.has("conditioning"):
		return ""
	if bool(data.get("conditioned", false)):
		return "Conditioned · %s" % String(data.get("bottle_fizz", ""))
	var s := state(data, today)
	var end_word := String(SourTimeline.carbonation(float(data.conditioning.get("sugar", 0.0)))[0])
	var warn := " · too sweet!" if end_word == "gusher risk" else (" · won't fizz" if end_word == "flat" else "")
	if bool(s.done):
		return "Ready to ship" + warn
	return "Conditioning %d%% · ~%d d%s" % [int(float(s.progress) * 100.0), int(s.days_left), warn]

## One line for labels and panels.
static func line(data: Dictionary, today: int) -> String:
	if not data.has("conditioning"):
		return ""
	if bool(data.get("conditioned", false)):
		return "Bottle conditioned · %s" % String(data.get("bottle_fizz", ""))
	var s := state(data, today)
	if bool(s.done):
		return "Conditioned — ready to ship (%s)" % String(s.fizz)
	return "Conditioning %d%% · ~%d days · %s" % [int(float(s.progress) * 100.0), int(s.days_left), String(s.fizz)]
