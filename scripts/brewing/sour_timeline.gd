# sour_timeline.gd — how a wild (cave-yeast) sour grows up, stage by stage.
#
# Retuned 12-07 to the real relay of microbes (LB_Sour_Blending_Design.md), on
# the game calendar (13 months × 28 days = a 364-day year). Each group can only
# take over once the one before has changed the beer for it, so it is SLOW:
#
#   COOLSHIP   1 night (2 if the night is warm; 3+ nights = vinegar). Cold-season
#              brewing, like the real ones.
#   Waking        0–3    bugs waking up
#   Wild ferment  3–28   enteric bacteria (cooked corn / onion notes that fade
#                        once the pH drops) + the main yeast ferment, blow-off
#   Souring       28+    Pedio + Lacto build the acid, slowly
#   SICK          the first WARM STRETCH after ~2 months (or ~8 months at the
#                 latest): Pedio makes it ropy for ~8 weeks. Calendar-driven —
#                 see sick_window(). Don't bottle; wait it out.
#   Tart & bright 168    6 months: drinkable straight from a foeder
#   Funk          240    Brett takes over: eats the rope + leftover sugar, builds
#                        barnyard / leather, lays a PELLICLE (shields from air)
#   Young         364    1 year: classic blending stock — still has sugar
#   Mature        546    1.5 years: rounded, complex
#   Old           728    2 years: past the peak — deep, sharp, little sugar left.
#                        Slips slowly (old_mult) but NEVER more than one quality
#                        grade below its peak (one_grade_floor). Blend it.
#
# Everything is a pure function of the beer's "sour age" (effective days; warm
# barrel spots count more than a day), how much air the vessel lets in (o2), and
# — for the sick window only — the calendar day the batch started souring.
extends RefCounted
class_name SourTimeline

const COOLSHIP_NIGHTS := 1
const COOLSHIP_WARM_NIGHTS := 2          # a warm night doesn't cool the pan enough
const COOLSHIP_WARM_F := 62.0            # night air above this = a warm night
const COOLSHIP_OVERSTAY_NIGHTS := 3      # from this night on the open pan sours to vinegar
const COOLSHIP_VINEGAR_PER_NIGHT := 0.07
const COOLSHIP_WARM_VINEGAR := 0.06      # per °F-scaled warm cooling night (see coolship_fault)

const FOEDER_READY_DAYS := 168           # 6 months: tart & bright, drink it straight
const FOEDER_HOLD_DAYS := 728            # a foeder holds a beer well for ~2 years
const BARREL_MIN_OAK_DAYS := 168         # the oak needs 6 months to show
const BARREL_READY_AGE := 364            # …and the beer must be a year old (young lambic)
const BARREL_READY_DAYS := BARREL_MIN_OAK_DAYS   # (old name, kept for callers)
const PEAK_END := 728                    # young → mature is the peak; after this the beer is "Old"
const OLD_SLIP := 0.06                   # Old slowly loses up to 6 % of its score…
const OLD_SLIP_DAYS := 728.0             # …over two more years —
                                         # and never more than ONE quality grade (one_grade_floor)

const PELLICLE_AGE := 240.0              # Brett's skin forms with the funk
const PELLICLE_O2 := 0.65                # …and cuts the air a barrel lets in

## The sick window: Pedio goes ropy in the first warm stretch after SICK_EARLIEST
## days (SICK_WARM_RUN days in a row at/above SICK_WARM_F outdoors), or at
## SICK_LATEST at the latest, and stays ropy for SICK_DAYS.
const SICK_EARLIEST := 56
const SICK_LATEST := 240
const SICK_DAYS := 56
const SICK_WARM_F := 70.0
const SICK_WARM_RUN := 3

## Oxygen a vessel lets in (0..1). A barrel's own value comes from its spot.
const FOEDER_O2 := 0.05

const STAGES := [
	{"key": "waking",  "name": "Waking",        "from": 0,    "tip": "Wild yeast and bacteria waking up. Nothing to see yet."},
	{"key": "wild",    "name": "Wild ferment",  "from": 3,    "tip": "Enteric bugs (cooked corn, onion) then the main ferment and its blow-off. The off notes fade as the pH drops."},
	{"key": "souring", "name": "Souring",       "from": 28,   "tip": "Pedio and Lacto are building the acid, slowly. Thin and one-note for now."},
	{"key": "tart",    "name": "Tart & bright", "from": 168,  "tip": "Six months: clean lactic tartness. Drinkable straight, but Brett hasn't really started."},
	{"key": "funk",    "name": "Funk",          "from": 240,  "tip": "Brett takes over: eats the leftover sugar, builds barnyard and leather. A pellicle has formed."},
	{"key": "young",   "name": "Young",         "from": 364,  "tip": "A year old: fresh, tart, still some sugar. Classic blending stock."},
	{"key": "mature",  "name": "Mature",        "from": 546,  "tip": "Rounded and complex. Lovely straight, the backbone of a blend."},
	{"key": "old",     "name": "Old",           "from": 728,  "tip": "Past its peak: deep, sharp, nearly dry. It slips a little (never more than one grade) — blend it with young beer to lift it."},
]
const SICK_STAGE := {"key": "sick", "name": "Sick (ropy)", "from": -1,
	"tip": "The first warm stretch woke Pedio up: thick and ropy. Don't bottle; Brett will clear it in a few weeks."}

## Age-only stage (no sick window). Use stage_for() when the start day is known.
static func stage(age: float) -> Dictionary:
	var out: Dictionary = STAGES[0]
	for s in STAGES:
		if age >= float(s.from):
			out = s
	return out

static func stage_key(age: float) -> String:
	return String(stage(age).key)

## The real stage: sick while today is inside the batch's sick window.
static func stage_for(age: float, start_day: int, today: int) -> Dictionary:
	if is_sick_on(start_day, today):
		return SICK_STAGE
	return stage(age)

static func stage_key_for(age: float, start_day: int, today: int) -> String:
	return String(stage_for(age, start_day, today).key)

static func _today() -> int:
	var ml := Engine.get_main_loop() as SceneTree
	var tm = ml.root.get_node_or_null("/root/TimeManager") if ml else null
	return tm.total_day_count() if tm else 0

## The Sour Warehouse's air on a day (user 12-21): the weather outside, unless
## cave air is being pumped in (CaveAirline.warehouse_temp_f).
static func warehouse_f(day: int) -> float:
	var ml := Engine.get_main_loop() as SceneTree
	var al = ml.root.get_node_or_null("/root/CaveAirline") if ml else null
	if al and al.has_method("warehouse_temp_f"):
		return float(al.warehouse_temp_f(day))
	var wm = ml.root.get_node_or_null("/root/WeatherManager") if ml else null
	if wm and wm.has_method("air_temp_on_day"):
		return float(wm.air_temp_on_day(day))
	return 60.0

static func _air_on(day: int) -> float:
	return warehouse_f(day)

static func _airline_rev() -> int:
	var ml := Engine.get_main_loop() as SceneTree
	var al = ml.root.get_node_or_null("/root/CaveAirline") if ml else null
	return int(al.revision) if al and "revision" in al else 0

static var _sick_cache: Dictionary = {}

## [first sick day, first day well again] on the calendar for a batch that started
## souring on `start_day`. [0, 0] for no start day.
static func sick_window(start_day: int) -> Vector2i:
	if start_day <= 0:
		return Vector2i.ZERO
	var ck := "%d|%d" % [start_day, _airline_rev()]   # the vents cool (or warm) the room
	if _sick_cache.has(ck):
		return _sick_cache[ck]
	var from := start_day + SICK_LATEST
	var run := 0
	for d in range(start_day + SICK_EARLIEST, start_day + SICK_LATEST):
		run = run + 1 if _air_on(d) >= SICK_WARM_F else 0
		if run >= SICK_WARM_RUN:
			from = d - SICK_WARM_RUN + 1
			break
	var w := Vector2i(from, from + SICK_DAYS)
	_sick_cache[ck] = w
	return w

static func is_sick_on(start_day: int, today: int) -> bool:
	if start_day <= 0:
		return false
	var w := sick_window(start_day)
	return today >= w.x and today < w.y

## Has this batch been through its sick spell yet (so Brett has cleared it)?
static func sick_done(start_day: int, today: int) -> bool:
	return start_day > 0 and today >= sick_window(start_day).y

## "Souring · 34 days" style one-liner.
static func stage_line(age: float, start_day: int = 0, today: int = -1) -> String:
	var t := today if today >= 0 else _today()
	return "%s · %d days" % [String(stage_for(age, start_day, t).name), int(round(age))]

## How fast a spot runs the sour clock, from its average indoor temperature.
## Lacto and Brett like it warm: 75 °F ≈ ×1.33, 65 °F = ×1, 55 °F ≈ ×0.67.
static func rate_for_temp(mean_f: float) -> float:
	return clampf(1.0 + (mean_f - 65.0) / 30.0, 0.6, 1.4)

static func has_pellicle(age: float) -> bool:
	return age >= PELLICLE_AGE

## Residual sugar (0..1): what the main yeast left behind (dextrins) that Brett
## slowly eats. Young beer still has plenty — it's what carbonates a blend in the
## bottle; old beer has none (bottled alone it comes out flat).
static func sugar(age: float) -> float:
	return exp(-maxf(0.0, age - 90.0) / 220.0)

## Carbonation in the bottle from residual sugar: [word, quality multiplier].
static func carbonation(sug: float) -> Array:
	if sug > 0.75:
		return ["gusher risk", 0.92]
	if sug < 0.04:
		return ["flat", 0.9]
	if sug < 0.1:
		return ["gentle", 1.0]
	return ["lively", 1.0]

## The flavor the souring itself adds at a given sour age.
##   o2: 0 = sealed foeder … 1 = a dry barrel at the top of a hot stack.
static func notes(age: float, o2: float = FOEDER_O2) -> Dictionary:
	var out := {}
	if age <= 0.0:
		return out
	var ox := clampf(o2, 0.0, 1.0)
	# enteric bacteria: cooked corn / onion, first weeks only — gone once the pH drops
	var ent := 0.26 * clampf(age / 4.0, 0.0, 1.0) * exp(-maxf(0.0, age - 5.0) / 9.0)
	# lactic tartness: slow build over the first year, then levels off
	var tart := 0.62 * (1.0 - exp(-maxf(0.0, age - 21.0) / 160.0))
	# young lactic "yogurt" — early, Brett cleans it up
	var yog := 0.2 * clampf((age - 21.0) / 40.0, 0.0, 1.0) * exp(-maxf(0.0, age - 120.0) / 150.0)
	# Brett: from ~7 months; more air = more Brett character
	var brett := 1.0 + 0.4 * ox
	var barn := 0.38 * (1.0 - exp(-maxf(0.0, age - 200.0) / 220.0)) * brett
	var leather := 0.2 * (1.0 - exp(-maxf(0.0, age - 300.0) / 300.0)) * brett
	# Brett's fruity esters: a hump in the second year, livelier with air
	var peach := 0.16 * exp(-pow((age - 450.0) / 200.0, 2.0)) * (0.5 + ox) * clampf((age - 200.0) / 100.0, 0.0, 1.0)
	# acetic: needs air and a long time
	var vin := clampf(ox * maxf(0.0, age - 300.0) / 1200.0, 0.0, 0.6)
	for kv in [["corn", ent], ["onion", ent * 0.6], ["tart", tart], ["yogurt", yog], ["barnyard", barn],
			["leather", leather], ["funky_peach", peach], ["vinegar", vin]]:
		if float(kv[1]) > 0.005:
			out[kv[0]] = float(kv[1])
	return out

## Extra vinegar from the coolship: overstaying the open pan, and warm nights.
##   nights: nights in the pan; warm_excess_f: Σ (night temp − COOLSHIP_WARM_F) over warm nights.
static func coolship_fault(nights: int, warm_excess_f: float) -> float:
	var v := 0.0
	if nights >= COOLSHIP_OVERSTAY_NIGHTS:
		v += COOLSHIP_VINEGAR_PER_NIGHT * float(nights - COOLSHIP_OVERSTAY_NIGHTS + 1)
	v += COOLSHIP_WARM_VINEGAR * clampf(warm_excess_f / 10.0, 0.0, 2.0)
	return v

## Quality multiplier for bottling a beer STRAIGHT in a given stage.
static func quality_mult_for_key(key: String) -> float:
	match key:
		"waking", "wild":
			return 0.6    # it's barely beer yet (and tastes of cooked corn)
		"souring":
			return 0.8    # thin and one-note
		"sick":
			return 0.65   # ropy
		"tart", "funk":
			return 0.95
		"old":
			return 1.0 - OLD_SLIP * 0.5   # (age unknown: halfway down its slip)
	return 1.0            # young, mature

## Age-only version (no sick window).
static func packaging_quality_mult(age: float) -> float:
	return quality_mult_for_key(stage_key(age))

## How much an Old beer has slipped: 1.0 at the peak's end, down to 1 − OLD_SLIP.
static func old_mult(age: float) -> float:
	return 1.0 - OLD_SLIP * clampf((age - float(PEAK_END)) / OLD_SLIP_DAYS, 0.0, 1.0)

## The lowest score a beer past its peak can fall to: the bottom of the grade
## just below the one it had at its peak (grades are 10 points wide, 40+).
static func one_grade_floor(peak_score: float) -> float:
	if peak_score < 40.0:
		return 0.0
	return maxf(0.0, floorf(minf(peak_score, 99.9) / 10.0) * 10.0 - 10.0)

## Everything the bottler applies to a sour batch dict: stage (data.sour_stage,
## else from data.sour_age), carbonation from data.residual_sugar, and a blend's
## own multiplier (data.blend_score_mult).
## → {"mult", "reasons": [String], "age_mult"} — age_mult is the Old slip inside
## mult; the bottler keeps the score within one grade of the peak with it.
static func package_mult(data: Dictionary) -> Dictionary:
	var mult := 1.0
	var age_m := 1.0
	var why: Array = []
	if data.has("sour_age") or data.has("sour_stage"):
		var key: String = String(data.get("sour_stage", stage_key(float(data.get("sour_age", 0.0)))))
		var m := quality_mult_for_key(key)
		if key == "old" and data.has("sour_age"):
			m = old_mult(float(data["sour_age"]))
		if key == "old":
			age_m = m
		if m < 1.0:
			why.append("'%s' x%.2f" % [_stage_name(key), m])
		mult *= m
	if data.has("residual_sugar"):
		var c := carbonation(float(data["residual_sugar"]))
		if float(c[1]) < 1.0:
			why.append("%s x%.2f" % [c[0], c[1]])
		mult *= float(c[1])
	if data.has("blend_score_mult"):
		var b := float(data["blend_score_mult"])
		if absf(b - 1.0) > 0.001:
			why.append("blend x%.2f" % b)
		mult *= b
	return {"mult": mult, "reasons": why, "age_mult": age_m}

## The bottled score for a sour: base × package_mult, but an Old beer never
## drops more than one grade below what it scored at its peak.
static func packaged_score(base_score: float, pm: Dictionary) -> float:
	var s := minf(100.0, base_score * float(pm.mult))
	var am := float(pm.get("age_mult", 1.0))
	if am < 1.0:
		var peak := minf(100.0, base_score * float(pm.mult) / am)
		s = maxf(s, one_grade_floor(peak))
	return s

static func _stage_name(key: String) -> String:
	if key == "sick":
		return String(SICK_STAGE.name)
	for s in STAGES:
		if String(s.key) == key:
			return String(s.name)
	return key

## Merge two note dicts (sums).
static func add_notes(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := a.duplicate(true)
	for k in b.keys():
		out[k] = float(out.get(k, 0.0)) + float(b[k])
	return out
