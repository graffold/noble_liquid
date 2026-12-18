# calendar_events.gd — Autoload singleton. Register as "CalendarEvents".
# Holds every scheduled calendar event in Liquid Bliss.
#
# Calendar rules (from "2 worldbuilding"):
#   13 months (an extra month "Sol" between June and July)
#   28 days per month
#   Last day of the year = massive party day
extends Node

signal event_added(event: Dictionary)
signal event_removed(index: int)

enum EventType {
	BREW_DAY,
	HARVEST,
	DRY_HOP,
	FILTER,
	BOTTLE_RELEASE,
	CUP,
	FEST,
	WATER_CROP,
	YEAST_HARVEST,
	CUSTOM,
}

## Each event is a Dictionary:
##   { "type": int, "title": String, "month": int, "day": int,
##     "year": int, "notes": String }
var events: Array = []

func add_event(event_type: int, title: String, month: int, day: int, year: int = -1, notes: String = "") -> Dictionary:
	# Default to the TimeManager year if none supplied.
	var use_year = year
	if use_year < 0:
		var tm = get_node_or_null("/root/TimeManager")
		use_year = tm.year if tm and "year" in tm else 1
	var ev = {
		"type":  event_type,
		"title": title,
		"month": month,
		"day":   day,
		"year":  use_year,
		"notes": notes,
	}
	events.append(ev)
	event_added.emit(ev)
	return ev

func remove_event(index: int) -> void:
	if index >= 0 and index < events.size():
		events.remove_at(index)
		event_removed.emit(index)

## Label text for UI rendering.
func type_name(t: int) -> String:
	match t:
		EventType.BREW_DAY:       return "Brew Day"
		EventType.HARVEST:        return "Harvest"
		EventType.DRY_HOP:        return "Dry Hop"
		EventType.FILTER:         return "Filter"
		EventType.BOTTLE_RELEASE: return "Bottle Release"
		EventType.CUP:            return "CUP"
		EventType.FEST:           return "FEST"
		EventType.WATER_CROP:     return "Water Crop"
		EventType.YEAST_HARVEST:  return "Yeast Harvest"
		EventType.CUSTOM:         return "Event"
	return "Event"

## "M/D" style for list rendering.
func format_date(ev: Dictionary) -> String:
	return "M%02d D%02d (Y%d)" % [ev.get("month", 0), ev.get("day", 0), ev.get("year", 0)]

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "events": events.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	events = data.get("events", [])
