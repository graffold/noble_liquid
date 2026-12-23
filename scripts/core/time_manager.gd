# time_manager.gd — Autoload singleton. Add to Project > Autoload as "TimeManager"
extends Node

enum Season { WINTER, SPRING, SUMMER, FALL }

signal day_changed(day: int, month: int, year: int)
signal hour_changed(hour: int)
signal season_changed(season: int)
signal year_end

const MONTHS_PER_YEAR: int   = 13
const DAYS_PER_MONTH: int    = 28
const TOTAL_DAYS_YEAR: int   = 364   # 13 * 28
const REAL_SECONDS_PER_DAY: float = 900.0  # 15 real minutes
const HOURS_PER_DAY: int     = 24

const MONTH_NAMES: Array = [
	"January","February","March","April","May","June",
	"Sol","July","August","September","October","November","December"
]

@export var start_day: int   = 1
@export var start_month: int = 3   # Spring start
@export var start_year: int  = 1
@export var time_scale: float = 1.0   # 12-13: back to normal (was the 0.1 cave-testing slow-down)

var day: int   = 1
var month: int = 1
var year: int  = 1
var hour: int  = 0
var minute_of_day: float = 0.0
var current_season: int = Season.SPRING

var _day_timer: float = 0.0
var _running: bool    = false
var hold_min: float   = -1.0   ## >= 0: the clock waits at this minute of the day (FEST: stay as long as you like)
var skip_rate: float  = 0.0    ## > 0 while time is being fast-forwarded (skip_to)
var _prev_hour: int   = 0

## If start_hour is >= 0 it was set by SaveSystem before this call.
## Otherwise default to 6 AM for a new game.
var start_hour: int = -1

func start_time() -> void:
	# IMPORTANT: this runs every time main.tscn (the brewery) loads — including
	# every time the player walks back in from outside. Only a BRAND-NEW game may
	# establish the starting date; a loaded game already has its date set by
	# SaveSystem, and simply re-entering the brewery must NOT rewind the calendar.
	# (Resetting day/month/year here was making total_day_count() non-monotonic,
	# which broke every calendar-based system — e.g. the malt house never maturing.)
	var gm = get_node_or_null("/root/GameManager")
	var fresh: bool = gm.is_new_game if gm else false
	if fresh:
		day   = start_day
		month = start_month
		year  = start_year
		hour  = 6                 # new-game default: 6 AM
	elif start_hour >= 0:
		hour = start_hour         # just loaded a save — keep its date, apply its hour
	# else: resuming (re-entered the brewery) — keep the current date & time.
	start_hour = -1               # consume any override
	_day_timer = (hour / 24.0) * REAL_SECONDS_PER_DAY
	_prev_hour = hour
	_running   = true

func set_time_scale(scale: float) -> void:
	time_scale = clamp(scale, 0.1, 10.0)

# ─── Day pacing (user 12-13) ────────────────────────────────────────────────
# A day should feel like ~12 real minutes of work: brew a batch + one other thing
# (or a double brew), then the taproom on its OWN clock (4-10 real min).
# _day_timer still maps linearly to game minutes (REAL_SECONDS_PER_DAY = 1440
# game-min), so everything that reads or jumps the clock keeps working — only
# how fast it runs changes with the part of the day:
#   6 AM → 5 PM  work day       = WORK_DAY_REAL_SEC real seconds
#   taproom open → 11 PM close  = the shift's length (begin_taproom_shift)
#   other hours                 = nominal (REAL_SECONDS_PER_DAY per 24 h)
const WORK_START_MIN: float = 360.0      # 6 AM
const TAPROOM_OPEN_MIN: float = 1020.0   # 5 PM — evening, the taproom's hour
const TAPROOM_CLOSE_MIN: float = 1380.0  # 11 PM
const WORK_DAY_REAL_SEC: float = 720.0   # 12 real minutes for the 11-hour work day
var _taproom_rate: float = 0.0           # >0 while a taproom shift sets the pace

## How much faster (>1) or slower (<1) than nominal the clock runs right now.
func rate_mult() -> float:
	if skip_rate > 0.0:
		return skip_rate
	if _taproom_rate > 0.0:
		return _taproom_rate
	if minute_of_day >= WORK_START_MIN and minute_of_day < TAPROOM_OPEN_MIN:
		var nominal: float = (TAPROOM_OPEN_MIN - WORK_START_MIN) / 1440.0 * REAL_SECONDS_PER_DAY
		return nominal / WORK_DAY_REAL_SEC
	return 1.0

## Game minutes that pass per real second right now (CIP credit etc. use this).
func game_minutes_per_real_second() -> float:
	return 1440.0 / REAL_SECONDS_PER_DAY * time_scale * rate_mult()

## The taproom opened: run the clock so closing time (11 PM) lands after
## `shift_real_sec` real seconds. Opened late (past ~10:30 PM) → nominal pace.
func begin_taproom_shift(shift_real_sec: float) -> void:
	var remain: float = TAPROOM_CLOSE_MIN - minute_of_day
	if remain <= 30.0 or shift_real_sec <= 1.0:
		_taproom_rate = 1.0
		return
	_taproom_rate = (remain / 1440.0 * REAL_SECONDS_PER_DAY) / shift_real_sec

## Fast-forward to a minute of today, over a few real seconds. Stop with end_skip().
func skip_to(minute: float, real_sec: float) -> void:
	hold_min = minute
	skip_rate = maxf(1.0, (minute - minute_of_day) / 1440.0 * REAL_SECONDS_PER_DAY / maxf(real_sec * time_scale, 0.1))

func end_skip() -> void:
	skip_rate = 0.0

func end_taproom_shift() -> void:
	_taproom_rate = 0.0

## Advance the clock by a number of IN-GAME minutes (e.g. the player spends time
## staging a photo and writing a social post). 1 game-day = 1440 game-minutes =
## REAL_SECONDS_PER_DAY of timer, so we convert minutes → timer-seconds and reuse
## the same derivation _process() uses, including day rollover.
func spend_minutes(mins: float) -> void:
	if mins <= 0.0:
		return
	_day_timer += (mins / 1440.0) * REAL_SECONDS_PER_DAY
	while _day_timer >= REAL_SECONDS_PER_DAY:
		_day_timer -= REAL_SECONDS_PER_DAY
		_advance_day()
	var progress = _day_timer / REAL_SECONDS_PER_DAY
	hour = int(progress * HOURS_PER_DAY) % HOURS_PER_DAY
	minute_of_day = fmod(progress * 1440.0, 1440.0)
	if hour != _prev_hour:
		_prev_hour = hour
		hour_changed.emit(hour)

func total_day_count() -> int:
	return (year - 1) * TOTAL_DAYS_YEAR + (month - 1) * DAYS_PER_MONTH + day

func month_name() -> String:
	var idx = clampi(month - 1, 0, MONTH_NAMES.size() - 1)
	return MONTH_NAMES[idx]

func formatted_date() -> String:
	return "%s, %s %d, Year %d" % [weekday_name(), month_name(), day, year]

## Weekday index, 0 = Monday … 5 = Saturday, 6 = Sunday. Because every month is
## exactly 4 weeks (28 days), a given day-of-month always falls on the same
## weekday — Saturdays land on days 6, 13, 20, 27 (so the 3rd Saturday is day 20).
const WEEKDAY_NAMES := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

func day_of_week() -> int:
	return (total_day_count() - 1) % 7

func weekday_name() -> String:
	return WEEKDAY_NAMES[day_of_week()]

func is_weekend() -> bool:
	return (total_day_count() - 1) % 7 >= 5

func is_friday() -> bool:
	return (total_day_count() - 1) % 7 == 4

func is_last_day_of_year() -> bool:
	return month == MONTHS_PER_YEAR and day == DAYS_PER_MONTH

func _process(delta: float) -> void:
	if not _running or (hold_min >= 0.0 and minute_of_day >= hold_min):
		return
	_day_timer += delta * time_scale * rate_mult()
	if hold_min >= 0.0:                              # (a fast clock mustn't shoot past it)
		_day_timer = minf(_day_timer, hold_min / 1440.0 * REAL_SECONDS_PER_DAY + 0.001)
	var progress = _day_timer / REAL_SECONDS_PER_DAY
	hour        = int(progress * HOURS_PER_DAY) % HOURS_PER_DAY
	minute_of_day = fmod(progress * 1440.0, 1440.0)
	if hour != _prev_hour:
		_prev_hour = hour
		hour_changed.emit(hour)
	if _day_timer >= REAL_SECONDS_PER_DAY:
		_day_timer -= REAL_SECONDS_PER_DAY
		_advance_day()

func _advance_day() -> void:
	if is_last_day_of_year():
		year_end.emit()
		day   = 1
		month = 1
		year += 1
	else:
		day += 1
		if day > DAYS_PER_MONTH:
			day    = 1
			month += 1
			if month > MONTHS_PER_YEAR:
				month = 1
				year += 1
	var new_season = _calculate_season()
	if new_season != current_season:
		current_season = new_season
		season_changed.emit(current_season)

func _calculate_season() -> int:
	return season_for_month(month)

## 13 months → seasons like the real calendar (user 12-13: "March is spring"):
## Winter = Dec, Jan, Feb (13, 1, 2) · Spring = Mar, Apr, May (3-5) ·
## Summer = Jun, Sol, Jul, Aug (6-9) · Fall = Sep, Oct, Nov (10-12).
static func season_for_month(m: int) -> int:
	if m <= 2 or m >= 13:
		return Season.WINTER
	elif m <= 5:
		return Season.SPRING
	elif m <= 9:
		return Season.SUMMER
	return Season.FALL

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"day": day,
		"month": month,
		"year": year,
		"hour": hour,
		"current_season": current_season,
	}

func load_save_data(data: Dictionary) -> void:
	day            = int(data.get("day", 1))
	month          = int(data.get("month", 1))
	year           = int(data.get("year", 1))
	start_hour     = int(data.get("hour", 6))
	# Derived from the month (old saves stored the old months-1-3 = winter split).
	current_season = season_for_month(month)
