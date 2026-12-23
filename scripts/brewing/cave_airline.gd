# cave_airline.gd — Autoload "CaveAirline".
#
# Cross-scene handoff between the cave (where Wild Yeast Cavern flavors are
# discovered — scripts/cave/cave_state.gd) and the Sour Warehouse (where an
# Air Intake Manifold pipes one of those flavors into the room). Mirrors
# scripts/brewing/sour_transfer.gd's pattern: state has to live in an autoload
# because the two scenes never overlap.
#
# Exposure is CALENDAR-DERIVED, not per-frame ticked — same reasoning as
# Coolship's cool_start_day / Foeder's souring_start_day: a vessel needs to
# answer "how much of note X have I been exposed to" correctly even after the
# Sour Warehouse scene has been unloaded for days. `_log` is a list of
# {note_key, tier, day_started, day_ended} segments (day_ended = -1 while
# still running); switching or losing power just closes the current segment
# and opens a new one, so a single batch's exposure can span multiple
# different notes over its life — this is what makes the TIMING of which
# flavor was blowing in, and for how long, actually matter.
extends Node

signal changed

const BATTERY_CAPACITY_DAYS := 3.0

# Yeast vents (user 12-21): a segment now carries a BLEND — mix = {note_key:
# share} summing to 1, strength = 0–1 (how much air the valves let through),
# source = "cave" (follows the cave's valves live) or "forced" (one note picked
# directly — tests / old saves). Old segments ({note_key, tier}) still read as
# {note_key: 1.0} at full strength — see _seg_mix().
var _log: Array = []   # { note_key, tier, mix, strength, source, day_started, day_ended }
var charge_days_remaining: float = 0.0

# ─── Fresh-air Intake role (cave_state.gd's pipe network v2) ──────────────
# A SEPARATE battery/charge tracker from the Exhaust one above — these are
# two competing jobs a pipe network can do, and per the design they must be
# able to run at once on two physically separate networks, so each needs its
# own independent charge rather than sharing _log/charge_days_remaining
# (which already means "Exhaust is active").
var intake_charge_days_remaining: float = 0.0

func intake_days_left() -> float:
	return maxf(0.0, intake_charge_days_remaining)

## Costs 1 cave_battery for a fresh charge unless one's already running.
func activate_intake() -> bool:
	if intake_charge_days_remaining > 0.0:
		return true
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove("cave_battery", 1):
		return false
	intake_charge_days_remaining = BATTERY_CAPACITY_DAYS
	changed.emit()
	return true

func deactivate_intake() -> void:
	intake_charge_days_remaining = 0.0
	changed.emit()

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

## Bumped on every change to the log, so vessels can cache their swing math.
var revision: int = 0

func _ready() -> void:
	changed.connect(func(): revision += 1)
	var cs = get_node_or_null("/root/CaveState")
	if cs and cs.has_signal("pipes_changed") and not cs.pipes_changed.is_connected(refresh_blend):
		cs.pipes_changed.connect(refresh_blend)

func is_active() -> bool:
	return not _log.is_empty() and int(_log[-1]["day_ended"]) == -1

## The blend's biggest note (the whole note for a single-note line).
func active_note_key() -> String:
	return String(_log[-1]["note_key"]) if is_active() else ""

func active_tier() -> int:
	return int(_log[-1]["tier"]) if is_active() else 0

## {note_key: share} of what's blowing now ({} when off).
func active_mix() -> Dictionary:
	return _seg_mix(_log[-1]) if is_active() else {}

## 0–1: how much air the valves let through (1 when off/forced).
func active_strength() -> float:
	return _seg_strength(_log[-1]) if is_active() else 0.0

## True while the line follows the cave's valves (vs. one forced note).
func follows_cave() -> bool:
	return is_active() and String(_log[-1].get("source", "forced")) == "cave"

static func _seg_mix(seg: Dictionary) -> Dictionary:
	if seg.has("mix") and not (seg["mix"] as Dictionary).is_empty():
		return seg["mix"]
	return { String(seg.get("note_key", "")): 1.0 }

static func _seg_strength(seg: Dictionary) -> float:
	return float(seg.get("strength", 1.0))

static func _top_note(mix: Dictionary) -> String:
	var top := ""
	for k in mix.keys():
		if top == "" or float(mix[k]) > float(mix[top]):
			top = String(k)
	return top

## The text both manifolds show, e.g. "25% White Grape · 75% Citrus (valves at 80%)".
func active_blend_text() -> String:
	if not is_active():
		return "OFF"
	var t := YeastBlend.blend_text(active_mix())
	var st := active_strength()
	if st < 0.995:
		t += " (valves at %d%%)" % int(round(st * 100.0))
	return t

static func _mix_same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a.keys():
		if not b.has(k) or absf(float(a[k]) - float(b[k])) > 0.004:
			return false
	return true

func _cave_blend() -> Dictionary:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or not cs.has_method("current_blend"):
		return { "mix": {}, "strength": 0.0, "tier": 1, "air_f": DEFAULT_AIR_F }
	return cs.current_blend()

## Turn the yeast vents on with whatever the cave's valves are blending right
## now. Costs 1 cave_battery for a fresh charge unless one's already running.
## False if no cavern air reaches the entrance or there's no battery.
func turn_on() -> bool:
	var b: Dictionary = _cave_blend()
	var mix: Dictionary = b.get("mix", {})
	if mix.is_empty():
		return false
	if not _charge():
		return false
	_open_segment(mix, float(b.get("strength", 1.0)), int(b.get("tier", 1)), "cave", float(b.get("air_f", DEFAULT_AIR_F)))
	return true

## Called whenever the cave's pipes/valves change (CaveState.pipes_changed):
## a running cave-fed line takes on the new blend at once. A change on the
## same day the segment opened just rewrites it (no zero-day segments piling
## up while the player fiddles with a slider).
func refresh_blend() -> void:
	if not follows_cave():
		return
	var b: Dictionary = _cave_blend()
	var mix: Dictionary = b.get("mix", {})
	if mix.is_empty():
		deactivate()
		var gm = get_node_or_null("/root/GameManager")
		if gm:
			gm.show_toast("No cavern air reaches the yeast vents any more — they've gone quiet.", 3.0)
		return
	var seg: Dictionary = _log[-1]
	var st := float(b.get("strength", 1.0))
	var air := float(b.get("air_f", DEFAULT_AIR_F))
	if _mix_same(_seg_mix(seg), mix) and absf(_seg_strength(seg) - st) < 0.004 and absf(seg_air_f(seg) - air) < 0.05:
		return
	if int(seg["day_started"]) == _today():
		seg["mix"] = mix.duplicate()
		seg["strength"] = st
		seg["air_f"] = air
		seg["note_key"] = _top_note(mix)
		seg["tier"] = int(b.get("tier", 1))
		changed.emit()
		return
	_open_segment(mix, st, int(b.get("tier", 1)), "cave", air)

func _charge() -> bool:
	if charge_days_remaining > 0.0:
		return true
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove("cave_battery", 1):
		return false
	charge_days_remaining = BATTERY_CAPACITY_DAYS
	return true

func _open_segment(mix: Dictionary, strength: float, tier: int, source: String, air_f: float = DEFAULT_AIR_F) -> void:
	_close_open_segment()
	_log.append({ "note_key": _top_note(mix), "tier": tier, "mix": mix.duplicate(), "strength": strength,
		"air_f": air_f, "source": source, "day_started": _today(), "day_ended": -1 })
	changed.emit()

func days_left() -> float:
	return maxf(0.0, charge_days_remaining)

## Costs 1 cave_battery for a fresh charge unless one's already running —
## switching notes mid-charge is free (same battery, just a new log segment).
## Blow ONE note, ignoring the cave's valves ("forced" — tests and the bot use
## this; the manifolds use turn_on()).
func activate(note_key: String, tier: int) -> bool:
	if not _charge():
		return false
	_open_segment({ note_key: 1.0 }, 1.0, tier, "forced")
	return true

func deactivate() -> void:
	_close_open_segment()
	changed.emit()

func _close_open_segment() -> void:
	if is_active():
		_log[-1]["day_ended"] = _today()

## note_key -> total days overlapped with [day_start, day_end] across every
## logged segment. A pure function over the log, so any vessel can ask this
## at any time without having "listened" continuously.
# ─── Cave air cools the warehouse (user 12-21) ───────────────────────────────
# Cave air is cold all year, and colder the deeper it comes from
# (CaveState.floor_air_f: 56°F on the Main Entrance Floor, 1°F colder each
# floor down, 3°F warmer each floor up). With two or more caverns blowing, the air's
# temperature is each cavern's floor temperature weighted by its share of the
# flow (CaveState.current_blend). Blown into the sealed Sour Warehouse it pulls
# the room's night air most of the way down to that, so a coolship can run in
# summer. Shallow air takes the edge off a heat wave; deep air beats it.
const DEFAULT_AIR_F := 56.0   # = CaveState.ENTRY_AIR_F (forced single-note lines, old saves)
const COOLING_SHARE := 0.65   # how far toward the air's temp a full-strength line pulls the room (either way)

static func seg_air_f(seg: Dictionary) -> float:
	return float(seg.get("air_f", DEFAULT_AIR_F))

## The segment blowing on a given day ({} when off).
func _segment_on_day(day: int) -> Dictionary:
	for i in range(_log.size() - 1, -1, -1):
		var seg: Dictionary = _log[i]
		var ended: int = int(seg.get("day_ended", -1))
		if int(seg.get("day_started", 0)) <= day and (ended == -1 or ended > day):
			return seg
	return {}

## Line strength blowing on a given day (0 when off).
func strength_on_day(day: int) -> float:
	var seg := _segment_on_day(day)
	return _seg_strength(seg) if not seg.is_empty() else 0.0

## Temperature of the air the vents blew on a given day (°F; DEFAULT when off).
func air_f_on_day(day: int) -> float:
	var seg := _segment_on_day(day)
	return seg_air_f(seg) if not seg.is_empty() else DEFAULT_AIR_F

## Temperature of the air blowing right now (°F).
func active_air_f() -> float:
	return seg_air_f(_log[-1]) if is_active() else DEFAULT_AIR_F

## The warehouse's night air, given the outside night air, on `day`.
func warehouse_night_f(outside_night_f: float, day: int) -> float:
	var seg := _segment_on_day(day)
	if seg.is_empty():
		return maxf(outside_night_f, MIN_ROOM_F)
	return maxf(_pulled(outside_night_f, seg), MIN_ROOM_F)

## `outside_f` pulled toward a segment's air temperature by the line's strength.
## Cave air cools a hot room and warms a freezing one.
static func _pulled(outside_f: float, seg: Dictionary) -> float:
	var s: float = clampf(_seg_strength(seg), 0.0, 1.0)
	return outside_f + (seg_air_f(seg) - outside_f) * COOLING_SHARE * s

# ─── The warehouse's temperature, and cool-air swings that pull oak (12-21) ───
# Inside the Sour Warehouse it's the weather outside, unless cave air is being
# pumped in: then the room is pulled toward the vents' air temperature
# (warehouse_temp_f). Wood breathes: every time the room warms, beer soaks
# into the staves, and every time it cools it's pushed back out. So every
# swing pulls oak in foeders and barrels: the weather's day to day (a steady
# line damps those), and above all each "pump-in", a day the vents switch on
# or off or change to warmer / colder air. The more often you pump cold air
# in, the more wood: no two runs of the same beer age quite alike.
const SWING_EVENT_F := 2.0     # a vent change that moves the room at least this much counts as a swing

## The building never freezes (user 12-21): even on the coldest night the
## Sour Warehouse stays just above freezing, so the beer never freezes.
const MIN_ROOM_F := 34.0

## The room with the vents off: the weather outside (°F), but never below
## freezing.
func room_temp_on_day(day: int) -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	var t: float = float(wm.air_temp_on_day(day)) if wm and wm.has_method("air_temp_on_day") else 60.0
	return maxf(t, MIN_ROOM_F)

## The warehouse's air on a given day (°F): the weather, pulled toward the
## cave air while the vents blow.
func warehouse_temp_f(day: int) -> float:
	var out := room_temp_on_day(day)
	var seg := _segment_on_day(day)
	return out if seg.is_empty() else maxf(_pulled(out, seg), MIN_ROOM_F)

## How far the vents moved the room on `day` (°F; negative = cooled it, 0
## when off). A same-day on-and-off doesn't count.
func room_shift_f(day: int) -> float:
	return warehouse_temp_f(day) - room_temp_on_day(day)

## What the vents were doing on a day, for spotting a change: "" when off,
## else the air's temperature and the line's strength. (A new blend at the
## same temperature doesn't swing the room.)
func _vent_state_on_day(day: int) -> String:
	var seg := _segment_on_day(day)
	if seg.is_empty():
		return ""
	return "%.1f|%.2f" % [seg_air_f(seg), clampf(_seg_strength(seg), 0.0, 1.0)]

## The warehouse's climate from day_start to day_end, replayed day by day:
##   weather_swing_f — °F the room swung on ordinary days (the weather; a
##                     steady vent line damps it)
##   vent_swing_f    — °F it swung on pump-in days
##   events          — how many pump-ins
##   mean_f          — the room's average temperature
##   vent_share      — share of the days the vents were blowing
func room_climate_between(day_start: int, day_end: int) -> Dictionary:
	var out := { "weather_swing_f": 0.0, "vent_swing_f": 0.0, "events": 0, "mean_f": warehouse_temp_f(day_start), "vent_share": 0.0 }
	if day_start <= 0 or day_end <= day_start:
		return out
	var prev_state := _vent_state_on_day(day_start)
	var prev := warehouse_temp_f(day_start)
	var weather := 0.0
	var vent := 0.0
	var events := 0
	var sum := 0.0
	var on_days := 0
	for d in range(day_start + 1, day_end + 1):
		var state := _vent_state_on_day(d)
		var cur := warehouse_temp_f(d)
		var dlt: float = absf(cur - prev)
		if state != prev_state and dlt >= SWING_EVENT_F:
			vent += dlt
			events += 1
		else:
			weather += dlt
		if state != "":
			on_days += 1
		sum += cur
		prev_state = state
		prev = cur
	var n: int = day_end - day_start
	return { "weather_swing_f": weather, "vent_swing_f": vent, "events": events,
		"mean_f": sum / float(n), "vent_share": float(on_days) / float(n) }

func exposure_between(day_start: int, day_end: int) -> Dictionary:
	var out: Dictionary = {}
	if day_end < day_start:
		return out
	for seg in _log:
		var seg_start: int = int(seg["day_started"])
		var seg_end: int = int(seg["day_ended"])
		if seg_end < 0:
			seg_end = _today()   # still running — counts up to today
		var overlap_start: int = maxi(day_start, seg_start)
		var overlap_end: int = mini(day_end, seg_end)
		var days: int = overlap_end - overlap_start
		if days <= 0:
			continue
		var mix: Dictionary = _seg_mix(seg)
		var st: float = _seg_strength(seg)
		for key in mix.keys():
			out[key] = float(out.get(key, 0.0)) + float(days) * float(mix[key]) * st
	return out

## Merges a vessel's baked-in `prior` notes (absorbed in EARLIER vessels, see
## the plan's "cave_notes_prior" snapshot-at-transfer approach) with fresh
## exposure accrued since `stage_start_day`. Called by Coolship/Foeder/
## BarrelPallet's own cave_notes() query — one shared place for the actual
## math so every vessel agrees on how it works.
##
## Each STAGE fills toward a ceiling instead of piling up forever:
##   pickup = sensitivity × STAGE_PICKUP_MAX × (1 − e^(−airline_days / fill_days))
## so a long stay can't swamp the beer, and the order of influence is set by
## each vessel's sensitivity (coolship 1.0 > foeder 0.6 > barrel 0.3 > the
## packaging day). When the airline blew several notes during one stage, that
## stage's pickup is shared between them by how many days each one ran — so
## WHICH air was blowing while the beer sat in WHICH vessel shapes the flavor.
const STAGE_PICKUP_MAX := 0.5
func compute_notes(prior: Dictionary, stage_start_day: int, sensitivity: float, fill_days: float = 30.0) -> Dictionary:
	var out: Dictionary = prior.duplicate(true)
	if sensitivity <= 0.0:
		return out
	var fresh: Dictionary = exposure_between(stage_start_day, _today())
	var total_days := 0.0
	for key in fresh.keys():
		total_days += float(fresh[key])
	if total_days <= 0.0:
		return out
	var pickup: float = sensitivity * STAGE_PICKUP_MAX * (1.0 - exp(-total_days / maxf(fill_days, 0.01)))
	# Cave seasons (user 12-01): each day counts by how ACTIVE that cavern's yeast
	# was — peak-week air gives a strong note, dormant air barely registers — and
	# peak days can carry the strain's rare bonus note.
	var w: Dictionary = weighted_exposure_between(stage_start_day, _today())
	for key in fresh.keys():
		var wk: Dictionary = w.get(key, {"weighted": float(fresh[key]), "peak": 0.0, "bonus": ""})
		out[key] = float(out.get(key, 0.0)) + pickup * float(wk.weighted) / total_days
		var bonus := String(wk.bonus)
		if bonus != "" and float(wk.peak) > 0.0:
			out[bonus] = float(out.get(bonus, 0.0)) + pickup * BONUS_SHARE * float(wk.peak) / total_days
	return out

## Packaging is the last, smallest exposure: whatever the airline is blowing
## on the day the beer is bottled gets a final light touch before it's sealed.
const PACKAGING_PICKUP := 0.05
func packaging_notes(prior: Dictionary) -> Dictionary:
	var out: Dictionary = prior.duplicate(true)
	if is_active():
		var sea = get_node_or_null("/root/CaveSeasons")
		var mix: Dictionary = active_mix()
		var st: float = active_strength()
		for key in mix.keys():
			var act: float = float(sea.note_activity(String(key), _today())[0]) if sea else 1.0
			out[key] = float(out.get(key, 0.0)) + PACKAGING_PICKUP * act * float(mix[key]) * st
	return out

# ─── Day roll (driven by end_day_hud's sleep path, like ForestState/CharringPitState) ─
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	if is_active():
		charge_days_remaining = maxf(0.0, charge_days_remaining - 1.0)
		if charge_days_remaining <= 0.0:
			deactivate()
			var gm = get_node_or_null("/root/GameManager")
			if gm:
				gm.show_toast("The blower's battery ran out — the air line has gone quiet.", 3.0)
	if intake_charge_days_remaining > 0.0:
		intake_charge_days_remaining = maxf(0.0, intake_charge_days_remaining - 1.0)
		if intake_charge_days_remaining <= 0.0:
			var gm2 = get_node_or_null("/root/GameManager")
			if gm2:
				gm2.show_toast("The intake blower's battery ran out — the cave's ventilation stopped.", 3.0)

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"log": _log.duplicate(true), "charge_days_remaining": charge_days_remaining,
		"intake_charge_days_remaining": intake_charge_days_remaining,
	}

func load_save_data(data: Dictionary) -> void:
	_log = (data.get("log", []) as Array).duplicate(true)
	revision += 1
	charge_days_remaining = float(data.get("charge_days_remaining", 0.0))
	intake_charge_days_remaining = float(data.get("intake_charge_days_remaining", 0.0))

# ─── Cave seasons weighting ───────────────────────────────────────────────────
const BONUS_SHARE := 0.35

## note_key -> {weighted: Σ activity over the exposed days, peak: peak days,
## bonus: the strain's bonus note} — exposure_between() with every day counted
## by how active that note's cavern was (CaveSeasons). Without CaveSeasons (or a
## note no known cavern carries) each day counts as 1, like before.
func weighted_exposure_between(day_start: int, day_end: int) -> Dictionary:
	var out: Dictionary = {}
	if day_end < day_start:
		return out
	var sea = get_node_or_null("/root/CaveSeasons")
	for seg in _log:
		var seg_start: int = int(seg["day_started"])
		var seg_end: int = int(seg["day_ended"])
		if seg_end < 0:
			seg_end = _today()
		var a: int = maxi(day_start, seg_start)
		var b: int = mini(day_end, seg_end)
		if b <= a:
			continue
		var mix: Dictionary = _seg_mix(seg)
		var st: float = _seg_strength(seg)
		for key in mix.keys():
			var share: float = float(mix[key]) * st
			var e: Dictionary = out.get(key, {"weighted": 0.0, "peak": 0.0, "bonus": ""})
			for d in range(a, b):
				var w: float = 1.0
				if sea:
					var na: Array = sea.note_activity(String(key), d)
					w = float(na[0])
					if int(na[1]) >= 0 and w >= sea.PEAK_LEVEL:
						e["peak"] = float(e.peak) + share
						e["bonus"] = sea.bonus_note_for(int(na[1]))
				e["weighted"] = float(e.weighted) + w * share
			out[key] = e
	return out
