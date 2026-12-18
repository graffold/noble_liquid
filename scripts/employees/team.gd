# team.gd
# A TEAM owns a set of stations, has a lead and crew, and carries a cohesion
# score. Teams do not exist below MIN_CREW — below that it's just an
# assignment, which is why team management arrives naturally as you scale
# rather than being imposed on a two-person brewery.
#
# `is_lead` is deliberately NOT stored on Employee — it is derived from
# `lead_id` here so the two can never desync.
class_name Team

enum Kind { BREWING, CELLAR, FILTER, PACKAGING, FARM,
            FRONT_OF_HOUSE, FACILITIES }

## Cohesion is shown as a WORD, not a bar — the label maps 1:1 onto the
## escalation stages, so the label IS the warning.
enum Cohesion { TIGHT, STEADY, STRAINED, FRACTURING, BREAKING }

const COHESION_FLOOR := {
	Cohesion.TIGHT:      85.0,
	Cohesion.STEADY:     65.0,
	Cohesion.STRAINED:   45.0,
	Cohesion.FRACTURING: 25.0,
}

## A team needs at least this many crew (excluding the lead) to be a team.
const MIN_CREW: int = 2

var id: String = ""
var team_name: String = ""
var kind: int = Kind.BREWING
var station_ids: Array = []
var lead_id: String = ""            # "" = no lead
var crew_ids: Array = []            # does NOT include the lead
var cohesion: float = 100.0
var parent_team_id: String = ""     # Filter remembers it split out of Cellar
var formed_on_day: int = 0
## Populated at FRACTURING — [[ids...], [ids...]] clusters around the lead
## and their rival. Rendered on the team screen.
var factions: Array = []
## Day the current lead took over — "held cohesion for 30 days" reads this.
var lead_since_day: int = 0


func member_ids() -> Array:
	var out := crew_ids.duplicate()
	if lead_id != "":
		out.push_front(lead_id)
	return out


func size() -> int:
	return crew_ids.size() + (1 if lead_id != "" else 0)


func has_member(eid: String) -> bool:
	return eid == lead_id or eid in crew_ids


## True once this is a real team rather than a bare assignment.
func is_formed() -> bool:
	return crew_ids.size() >= MIN_CREW


func cohesion_state() -> int:
	if cohesion >= float(COHESION_FLOOR[Cohesion.TIGHT]):      return Cohesion.TIGHT
	if cohesion >= float(COHESION_FLOOR[Cohesion.STEADY]):     return Cohesion.STEADY
	if cohesion >= float(COHESION_FLOOR[Cohesion.STRAINED]):   return Cohesion.STRAINED
	if cohesion >= float(COHESION_FLOOR[Cohesion.FRACTURING]): return Cohesion.FRACTURING
	return Cohesion.BREAKING


static func cohesion_label(c: int) -> String:
	match c:
		Cohesion.TIGHT:      return "TIGHT"
		Cohesion.STEADY:     return "STEADY"
		Cohesion.STRAINED:   return "STRAINED"
		Cohesion.FRACTURING: return "FRACTURING"
		Cohesion.BREAKING:   return "BREAKING"
	return "—"


static func kind_label(k: int) -> String:
	match k:
		Kind.BREWING:        return "Brewing"
		Kind.CELLAR:         return "Cellar"
		Kind.FILTER:         return "Filter"
		Kind.PACKAGING:      return "Packaging"
		Kind.FARM:           return "Farm"
		Kind.FRONT_OF_HOUSE: return "Front of House"
		Kind.FACILITIES:     return "Facilities"
	return "—"


## The production chain, in order. Handoff friction is evaluated between
## adjacent pairs — this is where "the brewhouse blames the cellar" lives.
static func chain() -> Array:
	return [Kind.FARM, Kind.BREWING, Kind.CELLAR, Kind.FILTER,
			Kind.PACKAGING, Kind.FRONT_OF_HOUSE]


func to_dict() -> Dictionary:
	return {
		"id": id, "team_name": team_name, "kind": kind,
		"station_ids": station_ids.duplicate(),
		"lead_id": lead_id, "crew_ids": crew_ids.duplicate(),
		"cohesion": cohesion, "parent_team_id": parent_team_id,
		"formed_on_day": formed_on_day, "factions": factions.duplicate(true),
		"lead_since_day": lead_since_day,
	}


static func from_dict(d: Dictionary) -> Team:
	var t := Team.new()
	t.id             = str(d.get("id", ""))
	t.team_name      = str(d.get("team_name", ""))
	t.kind           = int(d.get("kind", Kind.BREWING))
	t.station_ids    = (d.get("station_ids", []) as Array).duplicate()
	t.lead_id        = str(d.get("lead_id", ""))
	t.crew_ids       = (d.get("crew_ids", []) as Array).duplicate()
	t.cohesion       = float(d.get("cohesion", 100.0))
	t.parent_team_id = str(d.get("parent_team_id", ""))
	t.formed_on_day  = int(d.get("formed_on_day", 0))
	t.factions       = (d.get("factions", []) as Array).duplicate(true)
	t.lead_since_day = int(d.get("lead_since_day", 0))
	return t
