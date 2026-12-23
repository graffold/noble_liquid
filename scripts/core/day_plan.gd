# day_plan.gd — Autoload "DayPlan".
# The week plan (user 12-13): each day the player picks what kind of day it is.
#   BREW_ERRAND  — brew 1 batch + one other thing (farm, deliveries, cave…), then
#                  open the taproom in the evening.
#   DOUBLE_BREW  — brew 2 batches, nothing else; the taproom stays CLOSED
#                  (unless a bartender is on staff to run it).
#   ERRANDS      — no brewing; farm / deliver / explore, taproom in the evening.
# Workers raise the ceiling: a hired brewer adds one more batch a day.
# The "one other thing" is paced by the clock (TimeManager: 6 AM→5 PM work day
# ≈ 12 real minutes) — a brew takes about half of it.
#
# Brewing asks can_start_brew() before a brew begins (BrewhouseManager.start_brew)
# and calls note_brew_started(); opening the taproom asks can_open_taproom().
extends Node

signal plan_changed

const BREW_ERRAND := "brew_errand"
const DOUBLE_BREW := "double_brew"
const ERRANDS := "errands"
const DAY_TYPES := [BREW_ERRAND, DOUBLE_BREW, ERRANDS]

const TYPE_INFO := {
	BREW_ERRAND: { "name": "Brew + Errand", "brews": 1, "taproom": true,
		"blurb": "Brew one batch, do one other thing (farm, deliveries, the cave…), open the taproom tonight." },
	DOUBLE_BREW: { "name": "Double Brew", "brews": 2, "taproom": false,
		"blurb": "Brew two batches back to back. No time for anything else — the taproom stays closed (a bartender can open it for you)." },
	ERRANDS: { "name": "Errands + Taproom", "brews": 0, "taproom": true,
		"blurb": "No brewing. Farm, deliver, explore — then open the taproom tonight." },
}

## total_day (int) -> day type. Days not set are DEFAULT_TYPE. Set from the
## computer's Planner ("The Week Ahead"), one card per day.
const DEFAULT_TYPE := BREW_ERRAND
var by_day: Dictionary = {}

var _stamp_day: int = -1          # total_day_count the counters below belong to
var brews_started_today: int = 0
var taproom_opened_today: bool = false

## TESTING (user 12-14): crowd size picked on the "Open the Taproom?" card —
## "slow", "mid" or "packed" (packed = the full rush tuning). Read by
## CustomerSpawner when the shift starts. Not saved.
const CROWDS := ["slow", "mid", "packed"]
var crowd_choice: String = "packed"
## TESTING (user 12-14): shift length picked right after the crowd — "short"
## (4 min), "mid" (8 min), "long" (10-15 min, longer the bigger the crowd).
## "" = automatic (length from the crowd size).
const SHIFT_LENGTHS := ["short", "mid", "long"]
var shift_choice: String = ""

func _tm():
	return get_node_or_null("/root/TimeManager")

func _today() -> int:
	var tm = _tm()
	return int(tm.total_day_count()) if tm else 0

## Reset the per-day counters when the calendar has moved on.
func _roll() -> void:
	var d := _today()
	if d != _stamp_day:
		_stamp_day = d
		brews_started_today = 0
		taproom_opened_today = false

func plan_for(total_day: int) -> String:
	return str(by_day.get(total_day, DEFAULT_TYPE))

func today_plan() -> String:
	return plan_for(_today())

static func type_name(t: String) -> String:
	return str(TYPE_INFO.get(t, TYPE_INFO[BREW_ERRAND]).name)

static func type_blurb(t: String) -> String:
	return str(TYPE_INFO.get(t, TYPE_INFO[BREW_ERRAND]).blurb)

# ─── Staff help ──────────────────────────────────────────────────────────────
func _has_role(role: int) -> bool:
	var sr = get_node_or_null("/root/StaffRoster")
	if sr == null or not sr.has_method("all_employees"):
		return false
	for e in sr.all_employees():
		if e != null and int(e.get("role")) == role:
			return true
	return false

func has_bartender() -> bool:
	var sr = get_node_or_null("/root/StaffRoster")
	return sr != null and not sr.bartenders().is_empty()

func has_brewer() -> bool:
	return _has_role(Employee.Role.BREWER)

# ─── Limits ──────────────────────────────────────────────────────────────────
## Batches the player may start today under today's plan (+1 with a hired brewer).
func max_brews_today() -> int:
	var n: int = int(TYPE_INFO.get(today_plan(), TYPE_INFO[BREW_ERRAND]).brews)
	if has_brewer() and n > 0:
		n += 1
	return n

func brews_left_today() -> int:
	_roll()
	return maxi(0, max_brews_today() - brews_started_today)

## "" if a new brew may start now, else the reason (shown to the player).
func can_start_brew() -> String:
	_roll()
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and tes.release_blocks_brewing():
		return "Today's bottle release line runs past the brewhouse. No brewing with people standing there."
	var plan := today_plan()
	if int(TYPE_INFO[plan].brews) == 0:
		return "Today is an Errands day — no brewing. Change today's plan on the computer (Planner tab)."
	if brews_started_today >= max_brews_today():
		if plan == BREW_ERRAND:
			return "You've brewed today's batch. Want a second? Make today a Double Brew on the computer (Planner tab) — the taproom stays closed."
		return "That's all the brewing today's crew can handle."
	if plan == DOUBLE_BREW and taproom_opened_today and not has_bartender():
		return "The taproom was open today — no time left for a double brew."
	return ""

func note_brew_started() -> void:
	_roll()
	brews_started_today += 1

## "" if the taproom may open tonight, else the reason.
func can_open_taproom() -> String:
	_roll()
	var plan := today_plan()
	if not bool(TYPE_INFO[plan].taproom) and not has_bartender():
		return "Double Brew day — the taproom stays closed today. (Hire a bartender to open it on brew days.)"
	var fd = get_node_or_null("/root/FestDay")
	if fd and fd.in_your_taproom():
		return "Your FEST is in the taproom today, so the tables are put away. Walk in under the arch to join it!"
	return ""

func note_taproom_opened() -> void:
	_roll()
	taproom_opened_today = true

## Can `total_day` switch to `t`? Past days are fixed; today can't drop below
## what's already been done.
func can_set(total_day: int, t: String) -> String:
	if not TYPE_INFO.has(t):
		return "Unknown day type."
	if total_day < _today():
		return "That day is over."
	if total_day > _today():
		return ""
	_roll()
	var brews_allowed: int = int(TYPE_INFO[t].brews) + (1 if has_brewer() and int(TYPE_INFO[t].brews) > 0 else 0)
	if brews_started_today > brews_allowed:
		return "You've already brewed %d batch%s today." % [brews_started_today, "" if brews_started_today == 1 else "es"]
	if t == DOUBLE_BREW and taproom_opened_today and not has_bartender():
		return "The taproom already opened today."
	return ""

func set_plan(total_day: int, t: String) -> bool:
	if can_set(total_day, t) != "":
		return false
	if t == DEFAULT_TYPE:
		by_day.erase(total_day)
	else:
		by_day[total_day] = t
	# keep the dictionary small: forget days more than a week gone
	for k in by_day.keys():
		if int(k) < _today() - 7:
			by_day.erase(k)
	plan_changed.emit()
	return true

# ─── Save / Load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	_roll()
	var days := {}
	for k in by_day:
		days[str(k)] = by_day[k]
	return { "by_day": days, "stamp_day": _stamp_day,
		"brews_started_today": brews_started_today, "taproom_opened_today": taproom_opened_today }

func load_save_data(data: Dictionary) -> void:
	by_day.clear()
	var days: Dictionary = data.get("by_day", {})
	for k in days:
		if TYPE_INFO.has(str(days[k])):
			by_day[int(k)] = str(days[k])
	_stamp_day = int(data.get("stamp_day", -1))
	brews_started_today = int(data.get("brews_started_today", 0))
	taproom_opened_today = bool(data.get("taproom_opened_today", false))
