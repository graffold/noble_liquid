# brewer_visits.gd — who comes to your brewery vs who you seek out.
#
# Design [[brewer-first-meetings]]: 7 brewers visit YOU (staggered arrivals), 3
# you meet on their turf. next_unmet() feeds a BrewerVisitSpawner so first
# meetings arrive one at a time rather than all at once.
class_name BrewerVisits

## Come-to-you brewers, in arrival order. Ron is the day-1 mentor, so first.
const COME_TO_YOU := [
	"Taproom Ron", "Brad", "Taproom Liz", "Farmer Otis",
	"Hipster Warwick", "Gus 'Keller' Marlow", "Dashiell 'Dash' Okonkwo",
]

## Met on their own turf (a recluse, and the two trick reads — the fork & the tell).
const ON_TURF := ["Hipster Thuban", "Leslie", "Wren"]


## The next come-to-you brewer the player hasn't met yet, or "" if all met.
## `skip` = brewers whose first meeting waits for their lesson (LessonRunner).
static func next_unmet(rel, skip: Array = []) -> String:
	if rel == null or not rel.has_method("has_met"):
		return ""
	for n in COME_TO_YOU:
		if not rel.has_met(n) and not skip.has(n):
			return n
	return ""
