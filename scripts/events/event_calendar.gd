# event_calendar.gd
extends Node
class_name EventCalendar

signal event_triggered(event: Dictionary)

# Events: {name, month, day, description, effect}
var events: Array = [
	{name="Harvest Festival",   month=10, day=1,  description="Maple Meadows annual harvest. Saisons sell double!",  effect="saison_bonus"},
	{name="Craft Beer Week",    month=5,  day=14, description="TheHeights goes hop-crazy. IPAs sell 50% more.",     effect="ipa_bonus"},
	{name="Oktoberfest",        month=9,  day=21, description="Clonewood loves lagers this week.",                  effect="lager_bonus"},
	{name="New Year's Party",   month=13, day=28, description="Last day of the year — everyone's celebrating!",     effect="all_bonus"},
	{name="Valentine's Day",    month=2,  day=14, description="Sweetness sells! Pastry stouts and milkshake IPAs.", effect="sweet_bonus"},
	{name="Summer Solstice",    month=7,  day=14, description="Sol month festival. All beers sell better.",         effect="all_bonus"},
]

var active_events: Array = []

func check_events(day: int, month: int) -> void:
	active_events.clear()
	for event in events:
		if event.month == month and event.day == day:
			active_events.append(event)
			event_triggered.emit(event)
			print("[EventCalendar] Event: ", event.event_name)

func has_active_effect(effect: String) -> bool:
	return active_events.any(func(e): return e.effect == effect)
