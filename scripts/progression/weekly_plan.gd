# weekly_plan.gd — Autoload "WeeklyPlan".
#
# The week is planned, not enforced. At the start of each week the player lays
# out a rough draft — which days they mean to brew, farm, dig, tend the
# taproom — with the weather forecast in front of them and the week's
# OBLIGATIONS already surfaced. None of it locks the day: a "brew day" is an
# intention and a coordination signal (interviews warn against it; workers
# follow it), never a cage. Miss a self-set brew day and it simply goes
# unbrewed.
#
# ── Where obligations come from ──────────────────────────────────────────────
# The game already knows most of what's coming:
#   • CalendarEvents — fermentor_tank.gd auto-adds BREW_DAY, YEAST_HARVEST and
#     FILTER events when a brew starts. The yeast-harvest date already carries
#     a brew-day suggestion, which is exactly the "yeast ready ⇒ brew that day"
#     rule: pitch the fresh cone the day you pull it.
#   • FarmState — projects each growing crop's harvest-ready date.
#   • CupsFestsDatabase — FESTs (day 20) and CUPs (day 28).
#   • Live fermentors (group "fermentor_tanks") — dry-hop windows, when the
#     brewery scene is loaded.
extends Node

signal plan_changed
signal plan_prompt_due(week_start: int)

## What the player means to spend a day on. Soft — a hint, not a gate.
enum Focus { UNSET, BREW, FARM, CAVE, FOREST, TAPROOM, CRAFT, ADMIN, REST }

const DAYS_PER_WEEK: int = 7

# total_day (int) -> Focus
var day_focus: Dictionary = {}
# total_day (int) -> recipe name (String), for a BREW-focus day. What the
# assigned brewer (see worker_rota) will actually brew that day.
var day_recipe: Dictionary = {}
# total_day (int) -> CraftingInventory output var (String), for a CRAFT-focus
# day. What the assigned trades hand (see worker_rota) will actually craft
# that day — see CraftingAutomation.
var day_craft_item: Dictionary = {}
# week_start (int, the week's Monday total_day) -> { employee_id -> track/team id }.
# A week with no rota of its own follows the most recent earlier one, so the
# crew keeps working through the week rollover until the player changes it,
# and a future week can be set ahead of time.
var worker_rota: Dictionary = {}
## Highest week-start we've already prompted for, so the morning prompt fires
## once per week and not again.
var last_prompted_week: int = -1


func _ready() -> void:
	# day_changed is dead on the sleep path (see time_manager); the morning
	# flow calls on_morning() directly. We still connect in case a normal
	# midnight rollover ever fires it.
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(func(_d, _m, _y): _check_prompt())


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 1


# ─── Week math ───────────────────────────────────────────────────────────────

## The Monday (week start) on or before a given absolute day. Weeks run
## Monday-first: day_of_week()==0 is Monday, and (total_day-1) % 7 == 0 there.
static func week_start_of(total_day: int) -> int:
	return total_day - ((total_day - 1) % DAYS_PER_WEEK)


func current_week_start() -> int:
	return week_start_of(_today())


## The seven absolute days of the week containing `total_day`.
static func week_days(total_day: int) -> Array:
	var start := week_start_of(total_day)
	var out := []
	for i in DAYS_PER_WEEK:
		out.append(start + i)
	return out


static func is_week_start(total_day: int) -> bool:
	return (total_day - 1) % DAYS_PER_WEEK == 0


# ─── Day focus (soft plan) ───────────────────────────────────────────────────

func get_focus(total_day: int) -> int:
	return int(day_focus.get(total_day, Focus.UNSET))


func set_focus(total_day: int, focus: int) -> void:
	if focus == Focus.UNSET:
		day_focus.erase(total_day)
	else:
		day_focus[total_day] = focus
	if focus != Focus.BREW:
		day_recipe.erase(total_day)
	if focus != Focus.CRAFT:
		day_craft_item.erase(total_day)
	plan_changed.emit()


func is_brew_day(total_day: int) -> bool:
	return get_focus(total_day) == Focus.BREW


func is_forest_day(total_day: int) -> bool:
	return get_focus(total_day) == Focus.FOREST


func is_cave_day(total_day: int) -> bool:
	return get_focus(total_day) == Focus.CAVE


func is_craft_day(total_day: int) -> bool:
	return get_focus(total_day) == Focus.CRAFT


## The recipe (by name) planned for a BREW-focus day, or "" if none is set
## yet. Clears itself if the day's focus is ever changed away from BREW.
func get_day_recipe(total_day: int) -> String:
	return str(day_recipe.get(total_day, ""))


func set_day_recipe(total_day: int, recipe_name: String) -> void:
	if recipe_name == "":
		day_recipe.erase(total_day)
	else:
		day_recipe[total_day] = recipe_name
	plan_changed.emit()


## The CraftingInventory output var planned for a CRAFT-focus day, or "" if
## none is set yet. Clears itself if the day's focus is ever changed away
## from CRAFT.
func get_day_craft_item(total_day: int) -> String:
	return str(day_craft_item.get(total_day, ""))


func set_day_craft_item(total_day: int, output_var: String) -> void:
	if output_var == "":
		day_craft_item.erase(total_day)
	else:
		day_craft_item[total_day] = output_var
	plan_changed.emit()


static func focus_label(focus: int) -> String:
	match focus:
		Focus.BREW:    return "Brew"
		Focus.FARM:    return "Farm"
		Focus.CAVE:    return "Cave"
		Focus.FOREST:  return "Forest"
		Focus.TAPROOM: return "Taproom"
		Focus.CRAFT:   return "Workshop"
		Focus.ADMIN:   return "Admin"
		Focus.REST:    return "Rest"
	return "—"


static func all_focuses() -> Array:
	return [Focus.BREW, Focus.FARM, Focus.CAVE, Focus.FOREST,
			Focus.TAPROOM, Focus.CRAFT, Focus.ADMIN, Focus.REST]


# ─── Worker assignment (week-long) ───────────────────────────────────────────
# Each morning (on the sleep day-roll, after the calendar advances) the
# automations ask get_worker_focus() who's on what — e.g. an employee on
# "brewing" auto-brews a BREW day's day_recipe (BrewhouseManager._try_auto_brew),
# "farm" tends the farm/malt house/kiln, "trades" mines on CAVE days. Tracks
# with no automation yet ("cellar", "filter", ...) are display-only.

## Assign `employee_id` for the week containing `total_day` (default: this
## week). The first edit to a week starts from whatever rota it was following,
## so changing one person never clears the others.
func set_worker_focus(employee_id: String, track_or_team: String, total_day: int = -1) -> void:
	var ws := week_start_of(_today() if total_day < 0 else total_day)
	if not worker_rota.has(ws):
		worker_rota[ws] = rota_for_week(ws)
	if track_or_team == "":
		(worker_rota[ws] as Dictionary).erase(employee_id)
	else:
		worker_rota[ws][employee_id] = track_or_team
	_prune_rota()
	plan_changed.emit()


## What `employee_id` is assigned to on `total_day` (default: today).
func get_worker_focus(employee_id: String, total_day: int = -1) -> String:
	var ws := week_start_of(_today() if total_day < 0 else total_day)
	return str(rota_for_week(ws).get(employee_id, ""))


## The rota in effect for the week starting `week_start`: its own if set,
## otherwise the most recent earlier week's (a copy).
func rota_for_week(week_start: int) -> Dictionary:
	var best := -1
	for k in worker_rota.keys():
		if int(k) <= week_start and int(k) > best:
			best = int(k)
	return (worker_rota[best] as Dictionary).duplicate() if best >= 0 else {}


## True when this week has its own rota (vs. carrying one over).
func week_has_own_rota(week_start: int) -> bool:
	return worker_rota.has(week_start)


## Keep the save small: drop past weeks except the latest one at/before this
## week (it's what this week carries over from).
func _prune_rota() -> void:
	var cur := current_week_start()
	var keep := -1
	for k in worker_rota.keys():
		if int(k) <= cur and int(k) > keep:
			keep = int(k)
	for k in worker_rota.keys():
		if int(k) < keep:
			worker_rota.erase(k)


# ─── Obligations ─────────────────────────────────────────────────────────────
# An obligation is something the game KNOWS is landing this week. Each carries a
# suggested focus so "Apply suggestions" can pre-fill the draft.

class Obligation:
	var total_day: int = 0
	var title: String = ""
	var detail: String = ""
	var suggested_focus: int = Focus.UNSET
	var kind: String = ""     # "yeast" / "harvest" / "fest" / "cup" / "filter" / "dry_hop" / "event"


func _oblig(day: int, title: String, detail: String, focus: int, kind: String) -> Obligation:
	var o = Obligation.new()
	o.total_day = day
	o.title = title
	o.detail = detail
	o.suggested_focus = focus
	o.kind = kind
	return o


## Everything landing in the week that contains `anchor_day` (defaults to
## today), sorted by day. Read fresh each time — these track live game state.
func obligations_for_week(anchor_day: int = -1) -> Array:
	var anchor := anchor_day if anchor_day > 0 else _today()
	var days: Array = week_days(anchor)
	var lo: int = days[0]
	var hi: int = days[days.size() - 1]
	var out: Array = []

	_scan_calendar(lo, hi, out)
	_scan_crops(lo, hi, out)
	_scan_fests(lo, hi, out)
	_scan_live_fermentors(lo, hi, out)

	out.sort_custom(func(a, b): return a.total_day < b.total_day)
	return out


## CalendarEvents already holds fermentor-generated obligations (yeast harvest,
## filter) plus anything the player added by hand.
func _scan_calendar(lo: int, hi: int, out: Array) -> void:
	var cal = get_node_or_null("/root/CalendarEvents")
	if cal == null or not ("events" in cal):
		return
	for ev in cal.events:
		var e: Dictionary = ev
		var total: int = _event_total_day(e)
		if total < lo or total > hi:
			continue
		var t: int = int(e.get("type", -1))
		var focus := Focus.UNSET
		var kind := "event"
		match t:
			CalendarEvents.EventType.YEAST_HARVEST:
				# The rule: pull the yeast and brew the same day to pitch it fresh.
				focus = Focus.BREW; kind = "yeast"
			CalendarEvents.EventType.BREW_DAY:
				focus = Focus.BREW; kind = "brew"
			CalendarEvents.EventType.HARVEST, CalendarEvents.EventType.WATER_CROP:
				focus = Focus.FARM; kind = "harvest"
			CalendarEvents.EventType.FILTER:
				focus = Focus.BREW; kind = "filter"
			CalendarEvents.EventType.DRY_HOP:
				focus = Focus.BREW; kind = "dry_hop"
		out.append(_oblig(total, str(e.get("title", "Event")),
			str(e.get("notes", "")), focus, kind))


## Crops don't add calendar events — project their ready-date from FarmState.
func _scan_crops(lo: int, hi: int, out: Array) -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null or not fs.has_method("cell_count"):
		return
	var today := _today()
	# Roll up identical ready-days so twelve barley cells are one line.
	var buckets: Dictionary = {}   # total_day -> { label: count }
	for i in fs.cell_count():
		var c: Dictionary = fs.get_cell(i)
		if c.is_empty():
			continue
		var state: int = int(c.get("state", 0))
		var ready_day := -1
		if state == FarmPlot.PlotState.HARVESTABLE:
			ready_day = today
		elif state == FarmPlot.PlotState.PLANTED or state == FarmPlot.PlotState.GROWING:
			ready_day = today + fs.days_remaining(i)
		if ready_day < lo or ready_day > hi:
			continue
		var label := _crop_label_for(fs, c)
		var b: Dictionary = buckets.get(ready_day, {})
		b[label] = int(b.get(label, 0)) + 1
		buckets[ready_day] = b
	for day in buckets:
		var parts := []
		for label in buckets[day]:
			parts.append("%d× %s" % [int(buckets[day][label]), label])
		out.append(_oblig(int(day), "Harvest ready",
			", ".join(parts), Focus.FARM, "harvest"))


func _crop_label_for(fs, c: Dictionary) -> String:
	if fs.has_method("crop_label_public"):
		return fs.crop_label_public(c)
	var crop: int = int(c.get("crop_type", 0))
	if crop == FarmPlot.CropType.HOPS and str(c.get("hop_variety", "")) != "":
		return str(c.get("hop_variety"))
	return FarmPlot.crop_display_name(crop)


func _scan_fests(lo: int, hi: int, out: Array) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	# Walk the week's days and check the FEST/CUP calendar (fixed monthly days).
	for day in range(lo, hi + 1):
		var md: Dictionary = _month_day_of(day)
		var fest = CupsFestsDatabase.fest_on(md["month"], md["day"])
		if fest:
			out.append(_oblig(day, "FEST — %s" % fest.event_name,
				"Enter a beer in the Competition zone.", Focus.ADMIN, "fest"))
		var cup = CupsFestsDatabase.cup_on(md["month"], md["day"])
		if cup:
			out.append(_oblig(day, "CUP — %s" % cup.event_name,
				"Awards show. Enter your best.", Focus.ADMIN, "cup"))


## Live dry-hop windows, only when the brewery scene is loaded.
func _scan_live_fermentors(lo: int, hi: int, out: Array) -> void:
	var tree := get_tree()
	if tree == null:
		return
	for tank in tree.get_nodes_in_group("fermentor_tanks"):
		if not tank.has_method("get_harvest_readiness"):
			continue
		# Only surface a tank that wants a dry hop in the window, if it exposes
		# that. Defensive: many tanks won't, and that's fine.
		if tank.has_method("dry_hop_due_day"):
			var d: int = int(tank.dry_hop_due_day())
			if d >= lo and d <= hi:
				out.append(_oblig(d, "Dry hop due",
					"A fermentor is in its biotransformation window.", Focus.BREW, "dry_hop"))


func _event_total_day(e: Dictionary) -> int:
	var y: int = int(e.get("year", 1))
	var m: int = int(e.get("month", 1))
	var d: int = int(e.get("day", 1))
	return (y - 1) * 364 + (m - 1) * 28 + d


func _month_day_of(total_day: int) -> Dictionary:
	# 13 months × 28 days = 364-day year.
	var day_in_year: int = ((total_day - 1) % 364)
	var month: int = day_in_year / 28 + 1
	var day: int = day_in_year % 28 + 1
	return {"month": month, "day": day}


# ─── Suggestions ─────────────────────────────────────────────────────────────

## Pre-fill the draft from this week's obligations. Only fills days the player
## hasn't already set — it drafts, it doesn't overwrite decisions.
func apply_suggestions(anchor_day: int = -1) -> int:
	var filled := 0
	for o in obligations_for_week(anchor_day):
		var ob: Obligation = o
		if ob.suggested_focus == Focus.UNSET:
			continue
		if get_focus(ob.total_day) == Focus.UNSET:
			day_focus[ob.total_day] = ob.suggested_focus
			filled += 1
	if filled > 0:
		plan_changed.emit()
	return filled


# ─── Weather (for the farming rows) ──────────────────────────────────────────

## Forecast condition for an absolute day, or -1 if beyond the forecast window.
func forecast_for_day(total_day: int) -> Dictionary:
	var wm = get_node_or_null("/root/WeatherManager")
	if wm == null or not ("forecast" in wm):
		return {}
	var ahead: int = total_day - _today()
	if ahead == 0:
		return {"condition": wm.condition, "air_temp_f": wm.current_air_temp_f()
			if wm.has_method("current_air_temp_f") else 0.0}
	for f in wm.forecast:
		if int((f as Dictionary).get("days_ahead", -1)) == ahead:
			return f
	return {}


# ─── Morning prompt ──────────────────────────────────────────────────────────

## Called from the wake-up flow. On the first morning of a not-yet-planned
## week, asks the UI to open the planner.
func on_morning() -> void:
	_check_prompt()


func _check_prompt() -> void:
	var ws := current_week_start()
	if is_week_start(_today()) and ws > last_prompted_week:
		last_prompted_week = ws
		plan_prompt_due.emit(ws)


## True when a fresh week has begun and hasn't been drafted or dismissed.
func prompt_pending() -> bool:
	return is_week_start(_today()) and current_week_start() > last_prompted_week


func mark_prompt_seen() -> void:
	last_prompted_week = current_week_start()


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	# Dictionary keys serialise as strings through JSON — keep them as-is and
	# coerce back on load.
	return {
		"day_focus": day_focus.duplicate(),
		"day_recipe": day_recipe.duplicate(),
		"day_craft_item": day_craft_item.duplicate(),
		"worker_rota": worker_rota.duplicate(true),
		"last_prompted_week": last_prompted_week,
	}


func load_save_data(data: Dictionary) -> void:
	day_focus.clear()
	for k in (data.get("day_focus", {}) as Dictionary):
		day_focus[int(k)] = int(data["day_focus"][k])
	day_recipe.clear()
	for k in (data.get("day_recipe", {}) as Dictionary):
		day_recipe[int(k)] = str(data["day_recipe"][k])
	day_craft_item.clear()
	for k in (data.get("day_craft_item", {}) as Dictionary):
		day_craft_item[int(k)] = str(data["day_craft_item"][k])
	worker_rota.clear()
	for k in (data.get("worker_rota", {}) as Dictionary):
		worker_rota[int(k)] = (data["worker_rota"][k] as Dictionary).duplicate()
	# Older saves kept a single week's rota; it carries forward from that week.
	if data.has("worker_focus") and int(data.get("worker_week_start", -1)) >= 0 \
			and not worker_rota.has(int(data["worker_week_start"])):
		worker_rota[int(data["worker_week_start"])] = (data["worker_focus"] as Dictionary).duplicate()
	last_prompted_week = int(data.get("last_prompted_week", -1))
	plan_changed.emit()
