# cave_seasons.gd — Autoload "CaveSeasons" (user 12-01; design: memory
# cave-seasons-design). The cave's LAYOUT never changes; what's happening in it
# does, on the game's 13-month calendar:
#
#  • WILD YEAST WAKES AND SLEEPS — every Wild Yeast Cavern's strain has a peak
#    season, a 1-3 week peak window and a weather taste (rain-lover, cold-lover,
#    heat-lover, or steady). Its daily ACTIVITY (0..1) rises to the peak weeks
#    and falls off after; the day's weather nudges it. Air pulled from a cavern
#    on a peak day gives the beer a much stronger note (CaveAirline weights every
#    logged day by this), and peak-window air can carry a rare BONUS note.
#  • SETTLE PLATES — the real way to check (no instant "spore meter" exists): set
#    an open agar dish in a cavern for 15-60 min, it DEVELOPS for 2-3 days, then
#    you count colonies. Plain agar shows everything mixed (yeast + bacteria +
#    mold); Lin's copper agar holds the junk back so only wild yeast grows — a
#    clean read. Leaving a plate out too long dries the agar → it reads LOW.
#    Summer air carries far more bacteria ("too much summer", like lambic).
#  • SPRING — after a run of rain, natural water channels FLOOD (impassable) and
#    "mud seams" (part of a cavern's sealed rock) soften so you can dig through.
#  • WINTER — the waterfall freezes into an ICE CLIMB down to a hidden grotto
#    with a winter-only strain (climbing back UP is always possible).
#
# Weather is deterministic per day (WeatherManager._condition_for_day), so any
# past or future day's activity can be recomputed — nothing per-day is stored.
extends Node

signal changed

const DAYS_PER_YEAR := 364
const DAYS_PER_MONTH := 28
const PEAK_LEVEL := 0.85          # activity at/above this = a peak day (bonus note)
const BONUS_SHARE := 0.35         # the bonus note's share of a peak day's pickup
const WET_RAIN_DAYS := 2          # rainy days in the last week of spring = wet
const TASTES := ["rain", "cold", "heat", "steady"]
const TASTE_TEXT := {
	"rain": "loves damp — wakes after rain",
	"cold": "loves cold — wakes in snow",
	"heat": "loves heat — wakes in hot spells",
	"steady": "steady — weather barely moves it",
}

const PLATE_KINDS := {
	"agar_plate": {"name": "Settle Plate (plain agar)", "develop": 3, "clean": false},
	"lcsm_plate": {"name": "Settle Plate (Lin's copper agar)", "develop": 2, "clean": true},
}
const PLATE_IDEAL_MIN := 30.0
const PLATE_DRY_MIN := 60.0       # longer than this and the agar dries → reads low

var plates: Array = []            # {id, cavern_id, kind, day_set, minutes, ready_day, yeast, bacteria, mold, read}
var sightings: Dictionary = {}    # cavern_id -> {day, activity}
var _next_plate: int = 1

func _cs():
	return get_node_or_null("/root/CaveState")

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 1

# ─── Calendar + weather (deterministic for any day) ─────────────────────────
static func day_of_year(total_day: int) -> int:
	return posmod(total_day - 1, DAYS_PER_YEAR) + 1

static func month_of(total_day: int) -> int:
	return (day_of_year(total_day) - 1) / DAYS_PER_MONTH + 1

## 0 winter (months 1-3), 1 spring (4-6), 2 summer (7-9), 3 fall (10-13) — TimeManager's split.
static func season_of(total_day: int) -> int:
	# same split as TimeManager.season_for_month: Dec-Feb winter, Mar-May spring (12-13)
	var m := month_of(total_day)
	if m <= 2 or m >= 13:
		return 0
	if m <= 5:
		return 1
	if m <= 9:
		return 2
	return 3

## WeatherManager.Condition for that day (RAINY 0, CLEAR 1, HOT 2, DROUGHT 3, SNOW 4).
func weather_on(total_day: int) -> int:
	var wm = get_node_or_null("/root/WeatherManager")
	if wm == null or not wm.has_method("_condition_for_day"):
		return 1
	return int(wm._condition_for_day(total_day, season_of(total_day)))

## Spring + at least WET_RAIN_DAYS rainy days in the last 7 → channels flood, mud softens.
func is_wet(total_day: int = -1) -> bool:
	var d: int = _today() if total_day < 0 else total_day
	if season_of(d) != 1:
		return false
	var rain := 0
	for i in 7:
		if weather_on(d - i) == 0:
			rain += 1
	return rain >= WET_RAIN_DAYS

func is_frozen(total_day: int = -1) -> bool:
	var d: int = _today() if total_day < 0 else total_day
	return season_of(d) == 0

# ─── Strains ─────────────────────────────────────────────────────────────────
func _hash01(a: int, b: int, salt: int) -> float:
	var cs = _cs()
	var seed_v: int = int(cs.get("_seed")) if cs else 0
	return float(abs(hash([seed_v, a, b, salt])) % 100000) / 100000.0

func _cavern(cid: int) -> Dictionary:
	var cs = _cs()
	if cs == null:
		return {}
	var defs: Array = cs._cavern_defs()
	return defs[cid] if cid >= 0 and cid < defs.size() else {}

## A cavern strain's personality: {peak_day (1..364), window (days), taste, bonus_note}.
func strain(cid: int) -> Dictionary:
	var c := _cavern(cid)
	if c.is_empty():
		return {}
	var grotto: bool = bool(c.get("grotto", false))
	var taste: String = "cold" if grotto else TASTES[int(_hash01(cid, 0, 401) * TASTES.size()) % TASTES.size()]
	# where in the year it peaks: cold-lovers in winter, damp + heat lovers in
	# summer (summer humidity), steady ones anywhere
	var start_month := 1
	var span := 13
	match taste:
		"cold":
			start_month = 1; span = 3
		"rain":
			start_month = 6; span = 4      # late spring rains into summer humidity
		"heat":
			start_month = 7; span = 3
	var peak_day: int = (start_month - 1) * DAYS_PER_MONTH + 1 + int(_hash01(cid, 1, 402) * float(span * DAYS_PER_MONTH))
	var window: int = 7 + int(_hash01(cid, 2, 403) * 14.0)    # 1-3 weeks
	var pool: Array = CaveState.CAVERN_TIER3_NOTES if int(c.get("tier", 1)) >= 2 else CaveState.CAVERN_TIER2_NOTES
	var bonus: String = pool[int(_hash01(cid, 3, 404) * pool.size()) % pool.size()]
	if bonus == String(c.get("note_key", "")):
		bonus = pool[(pool.find(bonus) + 1) % pool.size()]
	return {"peak_day": ((peak_day - 1) % DAYS_PER_YEAR) + 1, "window": window, "taste": taste, "bonus_note": bonus}

## Activity 0..1 of cavern `cid`'s yeast on `total_day`.
func activity(cid: int, total_day: int) -> float:
	var s := strain(cid)
	if s.is_empty():
		return 1.0
	var doy := day_of_year(total_day)
	var d: int = absi(doy - int(s.peak_day))
	d = mini(d, DAYS_PER_YEAR - d)                       # the year wraps
	var x: float = float(d) / float(s.window)
	var base: float = 0.08 + 0.92 * exp(-x * x)
	var w := weather_on(total_day)
	var mult := 1.0
	match String(s.taste):
		"rain":
			mult = 1.3 if w == 0 else (0.8 if w == 2 or w == 3 else 1.0)
		"cold":
			mult = 1.3 if w == 4 else (0.75 if w == 2 or w == 3 else 1.0)
		"heat":
			mult = 1.3 if w == 2 or w == 3 else (0.8 if w == 4 else 1.0)
	return clampf(base * mult * _vent_mult(cid), 0.0, 1.0)

## Outside air through the cellar's openings brings in spores — and bugs.
func _vent_exposure(cid: int) -> float:
	var cc = get_node_or_null("/root/CaveCellarState")
	var c := _cavern(cid)
	if cc == null or c.is_empty() or not cc.has_method("swing_exposure"):
		return 0.0
	return clampf(float(cc.swing_exposure(c["cells"][0])), 0.0, 1.0)

func _vent_mult(cid: int) -> float:
	return 1.0 + 0.3 * _vent_exposure(cid)

## Share of the stuff a plate catches that ISN'T the wild yeast you want:
## summer air is thick with bacteria (lambic's "too much summer"), winter clean.
func contamination(cid: int, total_day: int) -> float:
	var base: float = [0.08, 0.25, 0.45, 0.2][season_of(total_day)]
	if weather_on(total_day) == 2 or weather_on(total_day) == 3:
		base += 0.08
	return clampf(base + 0.3 * _vent_exposure(cid), 0.0, 0.9)

static func activity_word(a: float) -> String:
	if a >= PEAK_LEVEL:
		return "PEAK"
	if a >= 0.45:
		return "Active"
	if a >= 0.2:
		return "Stirring"
	return "Dormant"

## The most active discovered cavern carrying `note_key` on `total_day`:
## [activity, cavern_id] — [1.0, -1] when no cavern has that note (old air).
func note_activity(note_key: String, total_day: int) -> Array:
	var cs = _cs()
	if cs == null:
		return [1.0, -1]
	var best := -1.0
	var best_id := -1
	for c in cs._cavern_defs():
		if String(c["note_key"]) != note_key or not cs._cavern_discovered.has(int(c["id"])):
			continue
		var a := activity(int(c["id"]), total_day)
		if a > best:
			best = a
			best_id = int(c["id"])
	return [1.0, -1] if best_id < 0 else [best, best_id]

func bonus_note_for(cid: int) -> String:
	return String(strain(cid).get("bonus_note", ""))

# ─── Sightings (standing in a cavern = you see its wall bloom) ───────────────
func note_seen(cid: int) -> void:
	var today := _today()
	var s: Dictionary = sightings.get(cid, {})
	if int(s.get("day", -1)) == today:
		return
	sightings[cid] = {"day": today, "activity": activity(cid, today)}
	changed.emit()

# ─── Settle plates ───────────────────────────────────────────────────────────
## Set a plate out in cavern `cid` for `minutes`. Uses one plate from
## CraftingInventory and that much game time. "" or why not.
func set_plate(cid: int, kind: String, minutes: float) -> String:
	if not PLATE_KINDS.has(kind):
		return "Unknown plate."
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove(kind, 1):
		return "No %s in your pack — make them at the glass station." % String(PLATE_KINDS[kind].name)
	var today := _today()
	var a := activity(cid, today)
	var contam := contamination(cid, today)
	# colonies scale with time open; past PLATE_DRY_MIN the agar dries out and reads low
	var t: float = minf(minutes, PLATE_DRY_MIN) / PLATE_IDEAL_MIN
	if minutes > PLATE_DRY_MIN:
		t *= 0.3   # a dried-out dish: far fewer colonies come up than really landed
	var total: float = 40.0 * t * (0.25 + a)
	var yeast := int(round(total * (1.0 - contam)))
	var junk: float = total * contam
	var bacteria := int(round(junk * 0.7))
	var mold := int(round(junk * 0.3 + 2.0 * _hash01(cid, today, 405)))
	plates.append({
		"id": _next_plate, "cavern_id": cid, "kind": kind, "day_set": today, "minutes": minutes,
		"ready_day": today + int(PLATE_KINDS[kind].develop),
		"yeast": yeast, "bacteria": bacteria, "mold": mold, "read": false,
		"activity": a,
	})
	_next_plate += 1
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(minutes)
	note_seen(cid)
	changed.emit()
	return ""

func plate_ready(p: Dictionary) -> bool:
	return _today() >= int(p.get("ready_day", 0))

## What the player sees on a developed plate. A plain-agar plate can't tell the
## colonies apart for sure; Lin's copper agar only grows the wild yeast.
func plate_reading(p: Dictionary) -> Dictionary:
	var clean: bool = bool(PLATE_KINDS.get(String(p.kind), {}).get("clean", false))
	var y := int(p.yeast)
	var b := 0 if clean else int(p.bacteria)
	var m := 0 if clean else int(p.mold)
	var txt: String
	if clean:
		txt = "%d wild-yeast colonies — a clean count." % y
	else:
		txt = "%d colonies: about %d creamy (yeast?), %d small glossy (bacteria?), %d fuzzy (mold)." % [y + b + m, y, b, m]
	if float(p.minutes) > PLATE_DRY_MIN:
		txt += " The agar dried out — this reads low."
	return {"yeast": y, "bacteria": b, "mold": m, "text": txt, "clean": clean}

func mark_read(id: int) -> void:
	for p in plates:
		if int(p.id) == id:
			p["read"] = true
	changed.emit()

func plates_for(cid: int) -> Array:
	return plates.filter(func(p): return int(p.cavern_id) == cid)

# ─── Save / load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var s := {}
	for k in sightings:
		s[str(k)] = sightings[k]
	return {"plates": plates.duplicate(true), "sightings": s, "next_plate": _next_plate}

func load_save_data(d: Dictionary) -> void:
	plates = (d.get("plates", []) as Array).duplicate(true)
	sightings.clear()
	var s: Dictionary = d.get("sightings", {})
	for k in s:
		sightings[int(k)] = s[k]
	_next_plate = int(d.get("next_plate", 1))
	changed.emit()

func reset() -> void:
	load_save_data({})

# ─── Trend (repeated plates over time — real "trend monitoring") ─────────────
## A plate's wild-yeast count scaled to a standard 30-minute exposure (how labs
## compare plates exposed for different times). A dried-out plate isn't
## corrected — it really does read low, like it would in a lab.
static func normalized_count(p: Dictionary) -> float:
	var mins: float = float(p.get("minutes", PLATE_IDEAL_MIN))
	var y: float = float(p.get("yeast", 0))
	if mins > PLATE_DRY_MIN:
		return y
	return y * PLATE_IDEAL_MIN / maxf(mins, 1.0)

## Every READ plate for a cavern, oldest first: [{day, value}] (value = yeast
## per 30 min), plus which way the last two plates moved: "up" / "down" /
## "steady" (within 15%) / "" (fewer than two plates).
func trend(cid: int) -> Dictionary:
	var pts: Array = []
	for p in plates:
		if int(p.cavern_id) == cid and bool(p.read):
			pts.append({"day": int(p.day_set), "value": normalized_count(p)})
	pts.sort_custom(func(a, b): return int(a.day) < int(b.day))
	var arrow := ""
	if pts.size() >= 2:
		var a: float = float(pts[pts.size() - 2].value)
		var b: float = float(pts[pts.size() - 1].value)
		if b > a * 1.15:
			arrow = "up"
		elif b < a * 0.85:
			arrow = "down"
		else:
			arrow = "steady"
	return {"points": pts, "arrow": arrow}
