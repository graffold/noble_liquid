# weather_manager.gd — Autoload singleton. Register as "WeatherManager".
#
# Single source of truth for weather in Liquid Bliss. Rolls one condition per
# day (season-biased), tracks a slow-moving "air warmth" and a ground-water
# temperature that drifts within each season's range, and pre-rolls a 5-day
# forecast for the brewer's computer.
#
# Three systems read from this:
#   1) Taproom    — nicer weather pulls more customers (+ outdoor-seat bonus)
#   2) Crops      — rain auto-waters; hot/drought makes crops thirst faster
#   3) Brew water — mash-in & knockout read ground_water_temp_f() as their
#                   cold-water source temp instead of a hardcoded 55°F.
extends Node

# Condition order matches the season probability tables below.
enum Condition { RAINY, CLEAR, HOT, DROUGHT, SNOW }

signal weather_changed(condition: int)
signal forecast_changed

const FORECAST_DAYS: int = 5

# Season indices mirror TimeManager.Season: WINTER=0, SPRING=1, SUMMER=2, FALL=3.
const SEASON_WINTER: int = 0
const SEASON_SPRING: int = 1
const SEASON_SUMMER: int = 2
const SEASON_FALL: int   = 3

# Ground-water temperature ranges by season (°F).
const GROUND_WATER_RANGE := {
	SEASON_WINTER: [41.0, 48.0],
	SEASON_SPRING: [48.0, 65.0],
	SEASON_SUMMER: [75.0, 81.0],
	SEASON_FALL:   [55.0, 75.0],
}

# Air-temperature display ranges by season (°F) — used for the forecast readout.
const AIR_TEMP_RANGE := {
	SEASON_WINTER: [20.0, 40.0],
	SEASON_SPRING: [50.0, 70.0],
	SEASON_SUMMER: [78.0, 95.0],
	SEASON_FALL:   [45.0, 72.0],
}

# How "hot" each condition feels (0 cold .. 1 hot). Drives warmth + air temp.
const CONDITION_HEAT := {
	Condition.SNOW:    0.05,
	Condition.RAINY:   0.35,
	Condition.CLEAR:   0.55,
	Condition.HOT:     0.85,
	Condition.DROUGHT: 1.0,
}

# Smoothing — momentum so "a few hot weeks in a row" warms the ground water.
const WARMTH_LERP: float       = 0.18   # air-warmth memory (~1 week)
const GROUND_WATER_LERP: float = 0.12   # ground water chases its daily target

# ─── Live state ──────────────────────────────────────────────────────────────
var condition: int          = Condition.CLEAR
var air_warmth: float       = 0.5     # 0 cold .. 1 hot, smoothed
var ground_water_f: float   = 55.0    # current cold-water source temp
var world_seed: int         = 0       # stable per-save so forecast is consistent

# Forecast = Array of { "days_ahead", "condition", "air_temp_f", "ground_water_f" }
var forecast: Array = []

var _initialized: bool = false


func _ready() -> void:
	if world_seed == 0:
		world_seed = randi()
	var tm = _tm()
	if tm:
		if not tm.day_changed.is_connected(_on_day_changed):
			tm.day_changed.connect(_on_day_changed)
	_init_from_today()


## Seed initial warmth/ground-water from the current date, then roll today.
func _init_from_today() -> void:
	if _initialized:
		return
	_initialized = true
	var season := _current_season()
	var lo: float = GROUND_WATER_RANGE[season][0]
	var hi: float = GROUND_WATER_RANGE[season][1]
	air_warmth = 0.5
	ground_water_f = (lo + hi) * 0.5
	condition = _condition_for_day(_total_day(), season)
	_rebuild_forecast()
	weather_changed.emit(condition)


func _on_day_changed(_day: int, _month: int, _year: int) -> void:
	_step_day(_total_day(), _current_season())
	_rebuild_forecast()
	weather_changed.emit(condition)


## Advance one real day: roll the condition and move warmth / ground water.
func _step_day(total_day: int, season: int) -> void:
	condition = _condition_for_day(total_day, season)
	var heat: float = CONDITION_HEAT.get(condition, 0.5)
	air_warmth = lerp(air_warmth, heat, WARMTH_LERP)
	var lo: float = GROUND_WATER_RANGE[season][0]
	var hi: float = GROUND_WATER_RANGE[season][1]
	var target: float = lo + air_warmth * (hi - lo)
	ground_water_f = lerp(ground_water_f, target, GROUND_WATER_LERP)
	ground_water_f = clampf(ground_water_f, lo, hi)


# ─── Forecast ─────────────────────────────────────────────────────────────────
## Simulate the next FORECAST_DAYS forward from current state without mutating
## the live values. Conditions are deterministic per day, so today's forecast
## entry for "tomorrow" equals tomorrow's actual roll.
func _rebuild_forecast() -> void:
	forecast.clear()
	var sim_warmth := air_warmth
	var sim_gw := ground_water_f
	for i in range(1, FORECAST_DAYS + 1):
		var td := _total_day() + i
		var season := _future_season(i)
		var cond := _condition_for_day(td, season)
		var heat: float = CONDITION_HEAT.get(cond, 0.5)
		sim_warmth = lerp(sim_warmth, heat, WARMTH_LERP)
		var lo: float = GROUND_WATER_RANGE[season][0]
		var hi: float = GROUND_WATER_RANGE[season][1]
		var target: float = lo + sim_warmth * (hi - lo)
		sim_gw = clampf(lerp(sim_gw, target, GROUND_WATER_LERP), lo, hi)
		var air_lo: float = AIR_TEMP_RANGE[season][0]
		var air_hi: float = AIR_TEMP_RANGE[season][1]
		var day_heat: float = CONDITION_HEAT.get(cond, 0.5)
		forecast.append({
			"days_ahead":     i,
			"condition":      cond,
			"air_temp_f":     air_lo + day_heat * (air_hi - air_lo),
			"ground_water_f": sim_gw,
		})
	forecast_changed.emit()


# ─── Condition rolling ──────────────────────────────────────────────────────
## Deterministic condition for a given absolute day + season.
func _condition_for_day(total_day: int, season: int) -> int:
	var r := RandomNumberGenerator.new()
	r.seed = hash("%d:%d" % [world_seed, total_day])
	var c := _pick_condition(season, r.randf())
	return Condition.CLEAR if c == Condition.RAINY and is_fest_day(total_day) else c

static var _fest_dates := {}
## It never rains on a FEST (yours or anyone else's), and the forecast knows it.
func is_fest_day(total_day: int) -> bool:
	if _fest_dates.is_empty():
		for f in CupsFestsDatabase.all_fests():
			_fest_dates[Vector2i(f.month, f.day)] = true
	var tm = _tm()
	var dpm: int = tm.DAYS_PER_MONTH if tm else 28
	var mpy: int = tm.MONTHS_PER_YEAR if tm else 13
	var d := maxi(total_day, 1) - 1
	return _fest_dates.has(Vector2i((d / dpm) % mpy + 1, d % dpm + 1))

func fest_today() -> bool:
	return is_fest_day(_total_day())

func _pick_condition(season: int, roll: float) -> int:
	match season:
		SEASON_SPRING:
			if roll < 0.40: return Condition.RAINY
			elif roll < 0.85: return Condition.CLEAR
			return Condition.HOT
		SEASON_SUMMER:
			if roll < 0.15: return Condition.RAINY
			elif roll < 0.55: return Condition.CLEAR
			elif roll < 0.85: return Condition.HOT
			return Condition.DROUGHT
		SEASON_FALL:
			if roll < 0.35: return Condition.RAINY
			elif roll < 0.85: return Condition.CLEAR
			return Condition.HOT
		_: # WINTER
			if roll < 0.30: return Condition.SNOW
			return Condition.CLEAR
	return Condition.CLEAR


# ─── Public API: crops ─────────────────────────────────────────────────────
## True when today's weather waters every crop for free (rain or snowmelt).
func auto_waters_today() -> bool:
	return condition == Condition.RAINY or condition == Condition.SNOW

## How fast crops dry out today (1.0 normal, 2.0 in heat/drought, 0 when wet).
func crop_thirst_multiplier() -> float:
	if auto_waters_today():
		return 0.0
	if condition == Condition.HOT or condition == Condition.DROUGHT:
		return 2.0
	return 1.0

## Yield lost per dry day past a crop's water interval (fraction 0..1).
func missed_water_penalty_per_day() -> float:
	match condition:
		Condition.DROUGHT: return 0.12
		Condition.HOT:     return 0.06
		Condition.CLEAR:   return 0.03
		_:                 return 0.0   # rainy / snow — no penalty


# ─── Public API: taproom ───────────────────────────────────────────────────
func is_nice_for_taproom() -> bool:
	return condition == Condition.CLEAR or condition == Condition.HOT

## Multiplier applied to the taproom spawn interval (lower = more customers).
func taproom_spawn_multiplier() -> float:
	if is_nice_for_taproom():
		return 0.7
	if condition == Condition.RAINY or condition == Condition.SNOW:
		return 1.35
	return 1.0   # drought

## Added to taproom max-customer capacity for the day.
func taproom_capacity_delta() -> int:
	if is_nice_for_taproom():
		return 2
	if condition == Condition.RAINY or condition == Condition.SNOW:
		return -2
	return 0


# ─── Public API: brew water ────────────────────────────────────────────────
## Cold-water source temperature right now (°F). Read by mash-in & knockout.
func ground_water_temp_f() -> float:
	return ground_water_f

func current_air_temp_f() -> float:
	var season := _current_season()
	var lo: float = AIR_TEMP_RANGE[season][0]
	var hi: float = AIR_TEMP_RANGE[season][1]
	var heat: float = CONDITION_HEAT.get(condition, 0.5)
	return lo + heat * (hi - lo)


# ─── Display helpers ───────────────────────────────────────────────────────
func condition_name(c: int = -1) -> String:
	var v := condition if c < 0 else c
	match v:
		Condition.RAINY:   return "Rainy"
		Condition.CLEAR:   return "Clear"
		Condition.HOT:     return "Hot"
		Condition.DROUGHT: return "Drought"
		Condition.SNOW:    return "Snow"
	return "Clear"

func condition_icon(c: int = -1) -> String:
	var v := condition if c < 0 else c
	match v:
		Condition.RAINY:   return "🌧"
		Condition.CLEAR:   return "☀"
		Condition.HOT:     return "🔥"
		Condition.DROUGHT: return "🌵"
		Condition.SNOW:    return "❄"
	return "☀"


# ─── Season helpers ────────────────────────────────────────────────────────
func _season_for_month(m: int) -> int:
	# same split as TimeManager.season_for_month: Dec-Feb winter, Mar-May spring (12-13)
	if m <= 2 or m >= 13: return SEASON_WINTER
	elif m <= 5: return SEASON_SPRING
	elif m <= 9: return SEASON_SUMMER
	return SEASON_FALL

## Outdoor air temp (°F) on any absolute day, past or future — conditions are
## deterministic per day, so calendar-derived systems (barrel aging) can replay
## the weather a vessel sat through without having been loaded for it.
func air_temp_on_day(total_day: int) -> float:
	var tm = _tm()
	var dpm: int = tm.DAYS_PER_MONTH if tm else 28
	var mpy: int = tm.MONTHS_PER_YEAR if tm else 13
	var m: int = (int((maxi(total_day, 1) - 1) / dpm) % mpy) + 1
	var season := _season_for_month(m)
	var heat: float = CONDITION_HEAT.get(_condition_for_day(total_day, season), 0.5)
	return AIR_TEMP_RANGE[season][0] + heat * (AIR_TEMP_RANGE[season][1] - AIR_TEMP_RANGE[season][0])

func _current_season() -> int:
	var tm = _tm()
	if tm:
		return _season_for_month(tm.month)
	return SEASON_SPRING

## Season of a date `days_ahead` from today (handles month/year wrap).
func _future_season(days_ahead: int) -> int:
	var tm = _tm()
	if not tm:
		return SEASON_SPRING
	var d: int = tm.day + days_ahead
	var m: int = tm.month
	while d > tm.DAYS_PER_MONTH:
		d -= tm.DAYS_PER_MONTH
		m += 1
		if m > tm.MONTHS_PER_YEAR:
			m = 1
	return _season_for_month(m)

func _total_day() -> int:
	var tm = _tm()
	if tm and tm.has_method("total_day_count"):
		return tm.total_day_count()
	return 1

func _tm() -> Node:
	return get_node_or_null("/root/TimeManager")


# ─── Save / Load ───────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"world_seed":     world_seed,
		"condition":      condition,
		"air_warmth":     air_warmth,
		"ground_water_f": ground_water_f,
	}

func load_save_data(data: Dictionary) -> void:
	world_seed     = int(data.get("world_seed", randi()))
	condition      = int(data.get("condition", Condition.CLEAR))
	air_warmth     = float(data.get("air_warmth", 0.5))
	ground_water_f = float(data.get("ground_water_f", 55.0))
	_initialized   = true   # don't re-seed from scratch
	if condition == Condition.RAINY and fest_today():      # saved before FEST days were always dry
		condition = Condition.CLEAR
	_rebuild_forecast()
