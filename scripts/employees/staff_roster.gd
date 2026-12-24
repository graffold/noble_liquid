# staff_roster.gd — Autoload "StaffRoster". Replaces the old EmployeeManager.
#
# THE TRUTH LAYER. Owns every employee, team and relationship, and runs the
# daily simulation. It knows nothing about presentation — what the PLAYER can
# see and how wrong it looks lives entirely in StaffLens.
#
# ── The three formulas ───────────────────────────────────────────────────────
# CHEMISTRY (pairwise): a moderate Drive gap is the BEST pairing in the game;
#   a large one is friction. Ego only collides when BOTH are high. Unearned ego
#   (loud + less skilled than their partner) is the worst case. Rigor clash
#   makes people unhappy but produces MORE consistent work.
#
# COHESION (team): average pair chemistry + lead fit − under-skilled-lead
#   penalty − surplus ego with nowhere to lead.
#
# FULFILMENT (individual): growth / utilisation / variety / chemistry, all
#   scaled by AMBITION. That scaling is the whole design — a low-ambition
#   Casual is genuinely content weighing grain forever, so hiring one for the
#   dull job is correct play, not a compromise.
extends Node

signal roster_changed
signal employee_hired(id: String)
signal employee_left(id: String, reason: String)
signal fulfillment_stage_changed(id: String, old_stage: int, new_stage: int)
signal ultimatum_raised(id: String, demand: Dictionary)
signal team_changed(team_id: String)
signal cohesion_stage_changed(team_id: String, old_state: int, new_state: int)
signal lead_changed(team_id: String, old_id: String, new_id: String)
signal relationship_discovered(a: String, b: String)

const TRACKS := ["brewing", "cellar", "filter", "packaging", "farm", "trades", "front"]

## Shifts on a shared station before the player can read a pair's chemistry.
const SHIFTS_TO_DISCOVER: int = 6
## How fast a relationship settles toward its personality-implied target.
const CHEM_DRIFT_BASE: float = 0.04
## Points of fulfilment moved per day toward the computed target.
const FULFIL_DRIFT: float = 6.0
## Fulfilment cost to survivors when someone they liked walks out.
const CASCADE_MAX: float = 22.0

var employees: Dictionary = {}      # id -> Employee
var teams: Dictionary = {}          # id -> Team
var relationships: Dictionary = {}  # "a|b" -> StaffRelationship
## Snapshots of everyone who has left — the alumni loop reads this to found
## rival breweries staffed by the skills YOU taught them.
var alumni: Array = []

var _next_id: int = 1


# ─── Helpers ─────────────────────────────────────────────────────────────────

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0


func _learning():
	return get_node_or_null("/root/LearningSystem")


func _mgmt() -> float:
	var ls = _learning()
	if ls == null:
		return 0.0
	return ls.skill("management")


## Headcount is gated on Management — you cannot grow the business past your
## ability to run it. This is the strongest statement of what the skill IS.
func max_staff() -> int:
	var m := _mgmt()
	if m >= 90.0: return 20
	if m >= 70.0: return 14
	if m >= 40.0: return 10
	if m >= 25.0: return 8
	return 5


## How many teams may have a lead. This is the pressure valve on the ego
## pyramid: more Management = more ambitious people you can productively hold.
func max_lead_slots() -> int:
	var m := _mgmt()
	if m >= 90.0: return 6
	if m >= 70.0: return 4
	if m >= 55.0: return 3
	if m >= 40.0: return 2
	return 1


func get_employee(eid: String) -> Employee:
	return employees.get(eid, null)


func get_team(tid: String) -> Team:
	return teams.get(tid, null)


func all_employees() -> Array:
	return employees.values()


func all_teams() -> Array:
	return teams.values()


func unassigned() -> Array:
	var out := []
	for e in employees.values():
		if (e as Employee).team_id == "":
			out.append(e)
	return out


func total_daily_wages() -> float:
	var total := 0.0
	for e in employees.values():
		total += (e as Employee).daily_wage
	return total


func team_of(eid: String) -> Team:
	var e := get_employee(eid)
	if e == null or e.team_id == "":
		return null
	return get_team(e.team_id)


func is_lead(eid: String) -> bool:
	var t := team_of(eid)
	return t != null and t.lead_id == eid


# ─── Relationships ───────────────────────────────────────────────────────────

func relationship(a: String, b: String) -> StaffRelationship:
	if a == b:
		return null
	var key := StaffRelationship.key_for(a, b)
	if not relationships.has(key):
		relationships[key] = StaffRelationship.new()
	return relationships[key]


## Hand-seeded backstory. Survives the daily recompute (authored = true).
func author_relationship(a: String, b: String, value: float, note: String) -> void:
	var r := relationship(a, b)
	if r == null:
		return
	r.value = clampf(value, -100.0, 100.0)
	r.authored = true
	r.discovered = true
	r.note = note


## The personality-implied TARGET for a pair. Chemistry drifts toward this as
## they work together, so new hires start neutral and reveal themselves.
func _chemistry_target(a: Employee, b: Employee) -> float:
	var score := 0.0

	# ── Drive: a moderate gap is the best pairing; a large one is friction.
	var gap: float = absf(a.drive - b.drive)
	if gap <= 30.0:
		score += lerpf(2.0, 14.0, gap / 30.0)
	elif gap <= 65.0:
		score += lerpf(14.0, 0.0, (gap - 30.0) / 35.0)
	else:
		score += lerpf(0.0, -28.0, (gap - 65.0) / 35.0)

	# ── Ego: you need BOTH to be high. One headstrong + one deferential is a
	# natural lead/follower pair and works fine.
	var m: float = minf(a.ego, b.ego)
	if m > 55.0:
		score -= ((m - 55.0) / 45.0) * 40.0

	# ── Unearned ego: loud AND less competent than the person beside them.
	score -= _unearned_ego_penalty(a, b)
	score -= _unearned_ego_penalty(b, a)

	# ── Rigor clash: distressing to work through, but the pair catches each
	# other's mistakes — see _team_quality_band(), where it REDUCES variance.
	var rgap: float = absf(a.rigor - b.rigor)
	if rgap > 40.0:
		score -= ((rgap - 40.0) / 60.0) * 18.0

	# ── Sociability.
	if a.sociability > 65.0 and b.sociability > 65.0:
		score += 8.0
	if minf(a.sociability, b.sociability) < 30.0:
		score -= 6.0

	return clampf(score, -100.0, 100.0)


func _unearned_ego_penalty(loud: Employee, other: Employee) -> float:
	if loud.ego <= 60.0:
		return 0.0
	var gap: float = other.best_talent() - loud.best_talent()
	if gap <= 15.0:
		return 0.0
	var ego_f: float = (loud.ego - 60.0) / 40.0
	var skill_f: float = clampf((gap - 15.0) / 40.0, 0.0, 1.0)
	return ego_f * skill_f * 30.0


func _recompute_relationships() -> void:
	var ids: Array = employees.keys()
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Employee = employees[ids[i]]
			var b: Employee = employees[ids[j]]
			var r := relationship(a.id, b.id)
			if r == null or r.authored:
				continue

			# Shared-station shifts are what build (or sour) a relationship.
			var shared := false
			for s in a.assigned_stations:
				if s in b.assigned_stations:
					shared = true
					break
			if shared or (a.team_id != "" and a.team_id == b.team_id):
				r.shifts_together += 1

			var target := _chemistry_target(a, b)
			var rate: float = CHEM_DRIFT_BASE * (2.0 if shared else 1.0)
			r.value = lerpf(r.value, target, clampf(rate, 0.0, 1.0))

			if not r.discovered and r.shifts_together >= SHIFTS_TO_DISCOVER \
					and r.is_notable():
				r.discovered = true
				relationship_discovered.emit(a.id, b.id)


## Weighted chemistry an employee has with their own team, -100..100.
## The relationship with the LEAD counts double: you can dislike a colleague
## and still do the job, but you cannot take direction from someone you can't
## stand. Getting this wrong is what made a Climber under a rival lead read as
## "content" when the design says they should be heading for the door.
func _chemistry_for(e: Employee) -> float:
	var t := team_of(e.id)
	if t == null:
		return 0.0
	var total := 0.0
	var weight := 0.0
	for other_id in t.member_ids():
		if other_id == e.id:
			continue
		var r := relationship(e.id, other_id)
		if r == null:
			continue
		var w: float = 2.0 if other_id == t.lead_id else 1.0
		total += r.value * w
		weight += w
	return total / weight if weight > 0.0 else 0.0


# ─── Lead fit ────────────────────────────────────────────────────────────────

## How well a lead's PERSONALITY suits the stations their team owns, 0..1.
## Every station carries the ideal Rigor and Drive for whoever runs it, so
## "Type A leading Cellar ⇒ diacetyl" is data, not a special case.
func _lead_fit(lead: Employee, t: Team) -> float:
	if t.station_ids.is_empty():
		return 1.0
	var rigor_dev := 0.0
	var drive_dev := 0.0
	var n := 0
	for sid in t.station_ids:
		var st = StationDatabase.get_station(sid)
		if st == null:
			continue
		rigor_dev += absf(lead.rigor - st.rigor_weight * 100.0) / 100.0
		drive_dev += absf(lead.drive - st.drive_weight * 100.0) / 100.0
		n += 1
	if n == 0:
		return 1.0
	rigor_dev /= float(n)
	drive_dev /= float(n)
	return clampf(1.0 - (rigor_dev * 0.55 + drive_dev * 0.45), 0.0, 1.0)


## The single worst-fitting station for a lead — what the UI names when it
## explains why this lead is hurting the team.
func worst_station_for_lead(lead: Employee, t: Team) -> String:
	var worst := ""
	var worst_dev := -1.0
	for sid in t.station_ids:
		var st = StationDatabase.get_station(sid)
		if st == null:
			continue
		var dev: float = absf(lead.rigor - st.rigor_weight * 100.0) * 0.55 \
			+ absf(lead.drive - st.drive_weight * 100.0) * 0.45
		if dev > worst_dev:
			worst_dev = dev
			worst = sid
	return worst


## Highest crew competence on the team's own work, and who holds it.
func _best_crew(t: Team) -> Array:
	var best_id := ""
	var best := 0.0
	for cid in t.crew_ids:
		var e := get_employee(cid)
		if e == null:
			continue
		for sid in t.station_ids:
			var v := e.skill_at_station(sid)
			if v > best:
				best = v
				best_id = cid
	return [best_id, best]


func _lead_competence(t: Team) -> float:
	var lead := get_employee(t.lead_id)
	if lead == null:
		return 0.0
	var best := 0.0
	for sid in t.station_ids:
		best = maxf(best, lead.skill_at_station(sid))
	return best


# ─── Cohesion ────────────────────────────────────────────────────────────────

func _recompute_cohesion() -> void:
	for t in teams.values():
		var team: Team = t
		var old_state := team.cohesion_state()
		var target := _cohesion_target(team)
		team.cohesion = lerpf(team.cohesion, target, 0.18)
		var new_state := team.cohesion_state()
		if new_state != old_state:
			cohesion_stage_changed.emit(team.id, old_state, new_state)
			team_changed.emit(team.id)
		if new_state >= Team.Cohesion.FRACTURING:
			team.factions = _compute_factions(team)
		else:
			team.factions = []


func _cohesion_target(t: Team) -> float:
	var ids: Array = t.member_ids()
	if ids.size() < 2:
		return 100.0

	# 1) Average pairwise chemistry, mapped -100..100 → 0..100.
	var total := 0.0
	var count := 0
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var r := relationship(ids[i], ids[j])
			if r == null:
				continue
			total += r.value
			count += 1
	var chem: float = (total / float(count)) if count > 0 else 0.0
	var score: float = 50.0 + chem * 0.5

	var lead := get_employee(t.lead_id)
	if lead == null:
		# No lead: the crew improvise. Tolerable when small, corrosive when not.
		score -= 6.0 * float(maxi(0, t.crew_ids.size() - 1))
	else:
		# 2) Lead fit — ±25.
		score += (_lead_fit(lead, t) - 0.5) * 50.0

		# 3) Under-skilled lead: the classic bad promotion. Hits hardest when
		# the passed-over crew member is much better at the actual work.
		var best := _best_crew(t)
		var gap: float = float(best[1]) - _lead_competence(t)
		if gap > 10.0:
			score -= clampf((gap - 10.0) / 40.0, 0.0, 1.0) * 30.0

	# 4) Surplus ego with nowhere to lead — "everyone thinks they're the
	# smartest". One headstrong person is a lead; three is a war.
	var loud := 0
	for eid in ids:
		var e := get_employee(eid)
		if e and e.ego > 65.0 and e.id != t.lead_id:
			loud += 1
	score -= float(maxi(0, loud - 1)) * 12.0

	return clampf(score, 0.0, 100.0)


## Split the team into two clusters around the lead and their loudest
## detractor. Only meaningful at FRACTURING and below.
func _compute_factions(t: Team) -> Array:
	if t.lead_id == "" or t.crew_ids.size() < 2:
		return []
	var rival := ""
	var worst := 0.0
	for cid in t.crew_ids:
		var r := relationship(t.lead_id, cid)
		if r and r.value < worst:
			worst = r.value
			rival = cid
	if rival == "":
		return []
	var with_lead := [t.lead_id]
	var with_rival := [rival]
	for cid in t.crew_ids:
		if cid == rival:
			continue
		var to_lead := relationship(cid, t.lead_id)
		var to_rival := relationship(cid, rival)
		var lv: float = to_lead.value if to_lead else 0.0
		var rv: float = to_rival.value if to_rival else 0.0
		if rv > lv:
			with_rival.append(cid)
		else:
			with_lead.append(cid)
	return [with_lead, with_rival]


## Quality floor/ceiling this team produces. The lead sets the FLOOR, the crew
## set the CEILING — which is why both halves are worth investing in for
## different reasons. A wide rigor spread narrows the band (they catch each
## other); an all-improviser team widens it (inconsistent batches).
func team_quality_band(t: Team) -> Array:
	var floor_v := _lead_competence(t)
	var best := _best_crew(t)
	var ceil_v: float = maxf(float(best[1]), floor_v)
	var spread := _rigor_spread(t)
	# Wide spread ⇒ tighter band around the midpoint.
	var mid: float = (floor_v + ceil_v) * 0.5
	var tighten: float = clampf(spread / 60.0, 0.0, 1.0) * 0.35
	return [lerpf(floor_v, mid, tighten), lerpf(ceil_v, mid, tighten)]


func _rigor_spread(t: Team) -> float:
	var lo := 101.0
	var hi := -1.0
	for eid in t.member_ids():
		var e := get_employee(eid)
		if e == null:
			continue
		lo = minf(lo, e.rigor)
		hi = maxf(hi, e.rigor)
	return maxf(0.0, hi - lo) if hi >= 0.0 else 0.0


## Friction between two teams' leads. This is where "the brewhouse blames the
## cellar" lives — a bad handoff degrades the receiving team's inputs.
func handoff_friction(a: Team, b: Team) -> float:
	if a == null or b == null or a.lead_id == "" or b.lead_id == "":
		return 0.0
	var r := relationship(a.lead_id, b.lead_id)
	if r == null or r.value >= 0.0:
		return 0.0
	return clampf(-r.value / 100.0, 0.0, 1.0)


# ─── Fulfilment ──────────────────────────────────────────────────────────────

## The four inputs, each 0..1. Returned raw so StaffLens can present them
## individually — the diagnosis is what the player actually acts on.
func fulfil_parts_for(e: Employee) -> Dictionary:
	var today := _today()
	var ls = _learning()

	# GROWTH — are they still learning, or capped on everything you let them
	# touch? Being capped is the quiet killer: it never improves on its own.
	var growth := 1.0
	var capped := true
	if e.assigned_stations.is_empty():
		capped = false
	for sid in e.assigned_stations:
		var skill_id := StationDatabase.skill_for(sid)
		if skill_id == "" or ls == null:
			continue
		var cur: float = ls.skill(skill_id, e.id)
		var cap: float = minf(ls.ceiling(skill_id, e.id), e.talent_cap(skill_id))
		if cur < cap - 1.0:
			capped = false
			break
	if capped and not e.assigned_stations.is_empty():
		growth = 0.15
	else:
		growth = 1.0 - clampf(float(e.days_since_skill_gain(today)) / 21.0, 0.0, 1.0) * 0.85

	# UTILISATION — the sharp one. Not "do they repeat a task" but "how far is
	# what I use them for from what they could be". A 30-talent worker on the
	# scale is fine; an 85-talent cellar hand on the same scale is not.
	var utilization := 1.0
	var best := e.best_talent()
	if best > 1.0 and not e.assigned_stations.is_empty():
		var used := 0.0
		for sid in e.assigned_stations:
			var skill_id := StationDatabase.skill_for(sid)
			if skill_id == "" or ls == null:
				continue
			used = maxf(used, float(e.talent.get(ls.track_of(skill_id), 0.0)))
		utilization = clampf(used / best, 0.0, 1.0)

	# VARIETY — the smaller factor, but real. Three distinct stations is plenty.
	var variety: float = clampf(float(e.station_variety()) / 3.0, 0.0, 1.0)

	# CHEMISTRY — their own relationships, plus how the team is holding up.
	var chem_raw := _chemistry_for(e)
	var chemistry: float = clampf(0.5 + chem_raw / 200.0, 0.0, 1.0)
	var t := team_of(e.id)
	if t != null:
		chemistry = clampf(chemistry * lerpf(0.55, 1.0, t.cohesion / 100.0), 0.0, 1.0)

	return {
		"growth": growth, "utilization": utilization,
		"variety": variety, "chemistry": chemistry,
	}


## Weighted 0..1 → a fulfilment target, scaled by AMBITION.
## A low-ambition employee's target stays high no matter how narrow the job.
func _fulfillment_target(e: Employee, parts: Dictionary) -> float:
	var raw: float = \
		float(parts["growth"])      * 0.33 + \
		float(parts["utilization"]) * 0.29 + \
		float(parts["variety"])     * 0.10 + \
		float(parts["chemistry"])   * 0.28
	var need: float = clampf(e.ambition / 100.0, 0.0, 1.0)
	return clampf(100.0 * (1.0 - need * (1.0 - raw)), 0.0, 100.0)


## What this person most wants — the single actionable line the screen shows.
## With eleven staff the player cannot diagnose four inputs each per week.
func primary_want(e: Employee) -> Dictionary:
	var parts := fulfil_parts_for(e)
	var worst := ""
	var worst_v := 2.0
	for k in parts:
		if float(parts[k]) < worst_v:
			worst_v = float(parts[k])
			worst = str(k)
	var t := team_of(e.id)
	match worst:
		"growth":
			return {"cause": "growth",
				"text": "Something new to learn — they've stopped growing here."}
		"utilization":
			var b := e.best_track()
			return {"cause": "utilization",
				"text": "Work that uses their %s. They're being wasted." % b}
		"variety":
			return {"cause": "variety",
				"text": "A change of station — same handful of tasks for weeks."}
		"chemistry":
			if t != null and t.lead_id != "" and t.lead_id != e.id:
				var lead := get_employee(t.lead_id)
				if lead:
					return {"cause": "chemistry",
						"text": "A team of their own, or a lead they can work with (%s)." % lead.employee_name}
			return {"cause": "chemistry", "text": "Distance from someone on this team."}
	return {"cause": "", "text": "Nothing — they're fine."}


# ─── Daily tick ──────────────────────────────────────────────────────────────

## Order matters: chemistry feeds cohesion, cohesion feeds each individual's
## chemistry input. Get it wrong and the diagnosis reads a day stale.
func tick_day() -> void:
	var today := _today()

	_accrue_station_days()
	_accrue_practice()
	_recompute_relationships()
	_recompute_cohesion()
	_recompute_fulfillment(today)
	_advance_notices(today)
	_pay_everyone()

	roster_changed.emit()


func _accrue_station_days() -> void:
	for e in employees.values():
		var emp: Employee = e
		for sid in emp.assigned_stations:
			emp.station_days[sid] = int(emp.station_days.get(sid, 0)) + 1


## Employees learn from the work you actually give them — and only that.
## Delegation is the fastest teacher precisely because it is the only one
## that runs without you.
func _accrue_practice() -> void:
	var ls = _learning()
	if ls == null:
		return
	var today := _today()
	for e in employees.values():
		var emp: Employee = e
		var cap_from_lead: float = _lead_learning_cap(emp)
		for sid in emp.assigned_stations:
			var skill_id := StationDatabase.skill_for(sid)
			if skill_id == "":
				continue
			var track = ls.track_of(skill_id)
			var apt: float = float(emp.aptitude.get(track, 1.0))
			var ceiling: float = float(emp.talent.get(track, 50.0))
			# A crew member cannot outgrow their lead. This is what makes the
			# HOARDER failure real: a lead who won't (or can't) develop anyone
			# silently flatlines the whole team's growth, and nobody notices
			# for a season.
			if cap_from_lead >= 0.0:
				ceiling = minf(ceiling, maxf(cap_from_lead, 0.0))
			if ls.skill(skill_id, emp.id) >= ceiling - 0.5:
				continue
			var pace := _lead_pace_mult(emp)
			var quality := _lead_quality_mult(emp)
			var gained: float = ls.add_practice(skill_id, 0.9 * apt * pace, emp.id, quality)
			if gained > 0.0:
				emp.last_skill_gain_day = today


## The ceiling a crew member's lead imposes on them, or -1.0 if none applies
## (they're the lead, unassigned, or the team has no lead). A lead with low
## sociability or high ego teaches grudgingly and caps their crew harder.
func _lead_learning_cap(emp: Employee) -> float:
	var t := team_of(emp.id)
	if t == null or t.lead_id == "" or t.lead_id == emp.id:
		return -1.0
	var lead := get_employee(t.lead_id)
	if lead == null:
		return -1.0
	var best_lead_skill := 0.0
	for sid in t.station_ids:
		best_lead_skill = maxf(best_lead_skill, lead.skill_at_station(sid))
	var margin := 15.0
	if lead.sociability < 35.0 or lead.ego > 70.0:
		margin = 25.0
	return best_lead_skill - margin


## How much practice a crew member gets through in a day, scaled by their
## lead's DRIVE (Type B <-> Type A — see employee.gd). A fast-tempo lead
## pushes their whole shift through more reps; a slow one drags. Neutral
## drive (50) reproduces today's flat 0.9-per-day rate exactly, so only
## leads with a real personality skew move this. Returns 1.0 (no change) for
## the lead themselves, an unassigned employee, or a team with no lead.
func _lead_pace_mult(emp: Employee) -> float:
	var lead := _crew_lead_of(emp)
	if lead == null:
		return 1.0
	return lerpf(0.80, 1.20, clampf(lead.drive, 0.0, 100.0) / 100.0)


## How MUCH each of those reps actually teaches, scaled by their lead's
## RIGOR (improviser <-> exacting). A meticulous lead makes every rep count;
## a loose one lets sloppy reps slide, which add_practice() already
## converts to skill more weakly (see its `quality` weighting). Neutral
## rigor (50) reproduces today's flat 0.8 quality exactly.
func _lead_quality_mult(emp: Employee) -> float:
	var lead := _crew_lead_of(emp)
	if lead == null:
		return 0.8
	return clampf(0.8 + (clampf(lead.rigor, 0.0, 100.0) - 50.0) / 50.0 * 0.2, 0.6, 1.0)


## The lead of `emp`'s team, or null if they ARE the lead, are unassigned,
## or their team has no lead — the same "does a lead apply to me" check
## _lead_learning_cap() makes, factored out so both traits share it.
func _crew_lead_of(emp: Employee) -> Employee:
	var t := team_of(emp.id)
	if t == null or t.lead_id == "" or t.lead_id == emp.id:
		return null
	return get_employee(t.lead_id)


func _recompute_fulfillment(today: int) -> void:
	for e in employees.values():
		var emp: Employee = e
		var old_stage := emp.stage()
		var parts := fulfil_parts_for(emp)
		emp.set_fulfil_parts(parts)
		var target := _fulfillment_target(emp, parts)
		emp.fulfillment = move_toward(emp.fulfillment, target, FULFIL_DRIFT)

		var new_stage := emp.stage()
		if new_stage != old_stage:
			fulfillment_stage_changed.emit(emp.id, old_stage, new_stage)
			# The moment they ASK is the biggest retention opportunity in the
			# game — surface it loudly.
			if new_stage == Employee.Stage.ASKING:
				ultimatum_raised.emit(emp.id, primary_want(emp))

		# Notice: never a surprise. Seven days to fix it.
		if emp.notice_given_on_day < 0 and emp.fulfillment < 15.0:
			emp.notice_given_on_day = today
			emp.leave_reason = str(primary_want(emp).get("cause", "unknown"))
			ultimatum_raised.emit(emp.id, {"cause": emp.leave_reason,
				"text": "Giving notice.", "final": true})


func _advance_notices(today: int) -> void:
	var leaving := []
	for e in employees.values():
		var emp: Employee = e
		if emp.notice_given_on_day >= 0 \
				and today - emp.notice_given_on_day >= Employee.NOTICE_DAYS:
			leaving.append(emp.id)
	for eid in leaving:
		depart(eid, get_employee(eid).leave_reason)


func _pay_everyone() -> void:
	for e in employees.values():
		var emp: Employee = e
		emp.rest()
		emp.pay()


# ─── Departure, cascade and alumni ───────────────────────────────────────────

## Someone leaves. Everyone who liked them takes a hit — which is how you lose
## three people in a week off one bad promotion.
func depart(eid: String, reason: String = "quit") -> void:
	var emp := get_employee(eid)
	if emp == null:
		return

	_snapshot_alumnus(emp, reason)

	# Cascade to whoever was aligned with them.
	for other in employees.values():
		var o: Employee = other
		if o.id == eid:
			continue
		var r := relationship(eid, o.id)
		if r == null or r.value <= 0.0:
			continue
		var hit: float = (r.value / 100.0) * CASCADE_MAX
		if o.team_id == emp.team_id and emp.team_id != "":
			hit *= 1.4
		o.fulfillment = maxf(0.0, o.fulfillment - hit)

	_remove_from_team(emp)
	employees.erase(eid)

	# Clean up their relationships.
	for key in relationships.keys():
		if str(key).begins_with(eid + "|") or str(key).ends_with("|" + eid):
			relationships.erase(key)

	var ls = _learning()
	if ls:
		ls.forget_owner(eid)
		# You learn most from failure — but only ONCE per cause, so churning
		# staff to farm Management XP gets you nothing after the first.
		match reason:
			"growth":      ls.note_management_event("lost_to_stagnation")
			"utilization": ls.note_management_event("lost_to_underuse")
			"chemistry":   ls.note_management_event("lost_to_conflict")
			"pay":         ls.note_management_event("lost_to_pay")

	employee_left.emit(eid, reason)
	roster_changed.emit()


## Everything they knew, kept for the alumni loop: the employee you
## mismanaged founds a brewery with the skills YOU taught them — and can come
## back years later as the one person who'll teach you what you did wrong.
func _snapshot_alumnus(emp: Employee, reason: String) -> void:
	var ls = _learning()
	var snap: Dictionary = ls.snapshot(emp.id) if ls else {}
	alumni.append({
		"id": emp.id,
		"employee_name": emp.employee_name,
		"left_on_day": _today(),
		"reason": reason,
		"tier": emp.tier,
		"archetype": emp.archetype,
		"drive": emp.drive, "ego": emp.ego,
		"rigor": emp.rigor, "sociability": emp.sociability,
		"ambition": emp.ambition,
		"talent": emp.talent.duplicate(),
		"skills": snap.get("skills", {}),
		"taught_by_player": emp.taught_by_player.duplicate(),
		# Ambitious + capable + headstrong is the profile that founds a rival
		# rather than just taking another job. The player can see it coming.
		"founds_brewery": emp.ambition >= 60.0 and emp.ego >= 55.0 \
			and emp.best_talent() >= 60.0,
	})


# ─── Hiring ──────────────────────────────────────────────────────────────────

## Archetype presets:
##   [drive, ego, rigor, sociability, ambition, tier, reliability]
## Reliability is deliberately NOT correlated with talent — the Grinder is the
## most dependable person you can hire and the Prodigy is the least.
const ARCHETYPE_PRESETS := {
	Employee.Archetype.GRINDER:     [30.0, 25.0, 70.0, 45.0, 15.0, Employee.Tier.CASUAL,     88.0],
	Employee.Archetype.PRODIGY:     [80.0, 82.0, 30.0, 55.0, 90.0, Employee.Tier.APPRENTICE, 42.0],
	Employee.Archetype.TECHNICIAN:  [25.0, 25.0, 92.0, 35.0, 45.0, Employee.Tier.SPECIALIST, 85.0],
	Employee.Archetype.FIREFIGHTER: [85.0, 55.0, 25.0, 60.0, 55.0, Employee.Tier.JOURNEYMAN, 55.0],
	Employee.Archetype.OLD_HAND:    [30.0, 62.0, 82.0, 50.0, 20.0, Employee.Tier.VETERAN,    80.0],
	Employee.Archetype.HOST:        [75.0, 40.0, 50.0, 88.0, 50.0, Employee.Tier.JOURNEYMAN, 62.0],
	Employee.Archetype.HERMIT:      [25.0, 35.0, 80.0, 12.0, 30.0, Employee.Tier.SPECIALIST, 78.0],
	Employee.Archetype.CLIMBER:     [82.0, 78.0, 75.0, 55.0, 95.0, Employee.Tier.JOURNEYMAN, 72.0],
}

## Talent ceilings by tier: [spread_low, spread_high, peak_low, peak_high]
const TIER_TALENT := {
	Employee.Tier.CASUAL:     [12.0, 30.0, 22.0, 34.0],
	Employee.Tier.APPRENTICE: [15.0, 35.0, 70.0, 92.0],
	Employee.Tier.JOURNEYMAN: [30.0, 50.0, 55.0, 72.0],
	Employee.Tier.SPECIALIST: [22.0, 38.0, 84.0, 96.0],
	Employee.Tier.VETERAN:    [45.0, 62.0, 78.0, 90.0],
}


## Roll one candidate.
##
## `favour_tracks` biases WHERE their talent peaks land — this is how a job
## title narrows the pool. A "Cellar Tech" posting doesn't produce BETTER
## people than "Brewery Help", it produces people whose peak is in the cellar.
## Same quality distribution, far less noise.
func generate_candidate(archetype: int = -1, rng_seed: int = -1,
		favour_tracks: Array = []) -> Employee:
	var rng := RandomNumberGenerator.new()
	if rng_seed >= 0:
		rng.seed = rng_seed
	else:
		rng.randomize()

	var arch: int = archetype
	if arch < 0:
		arch = ARCHETYPE_PRESETS.keys()[rng.randi() % ARCHETYPE_PRESETS.size()]

	var p: Array = ARCHETYPE_PRESETS[arch]
	var e := Employee.new()
	e.id = "emp_%d" % _next_id
	_next_id += 1
	e.archetype = arch
	e.tier = int(p[5])
	e.employee_name = _random_name(rng)
	e.drive       = clampf(float(p[0]) + rng.randf_range(-10.0, 10.0), 0.0, 100.0)
	e.ego         = clampf(float(p[1]) + rng.randf_range(-10.0, 10.0), 0.0, 100.0)
	e.rigor       = clampf(float(p[2]) + rng.randf_range(-10.0, 10.0), 0.0, 100.0)
	e.sociability = clampf(float(p[3]) + rng.randf_range(-10.0, 10.0), 0.0, 100.0)
	e.ambition    = clampf(float(p[4]) + rng.randf_range(-8.0, 8.0), 0.0, 100.0)
	e.reliability = clampf(float(p[6]) + rng.randf_range(-12.0, 12.0), 0.0, 100.0)

	# Talent: a flat spread across every track, then one or two peaks. A
	# Specialist is sharp in ONE track and mediocre everywhere else.
	var band: Array = TIER_TALENT[e.tier]
	for track in TRACKS:
		e.talent[track] = rng.randf_range(float(band[0]), float(band[1]))
		e.aptitude[track] = rng.randf_range(0.7, 1.3)
	var peaks: int = 1 if e.tier == Employee.Tier.SPECIALIST else 2
	var pool: Array = favour_tracks if not favour_tracks.is_empty() else TRACKS
	for i in peaks:
		# Even a targeted posting lets one peak land anywhere — people are not
		# only the job they applied for.
		var use: Array = pool
		if i > 0 and not favour_tracks.is_empty() and rng.randf() < 0.4:
			use = TRACKS
		var track: String = str(use[rng.randi() % use.size()])
		e.talent[track] = rng.randf_range(float(band[2]), float(band[3]))
		e.aptitude[track] = rng.randf_range(1.1, 1.8)

	# Bartenders: some are trained to clean tap lines too (and charge for it).
	# Likelier on a Bartender posting, with front-of-house talent, and if exacting.
	if float(e.talent.get("front", 0.0)) >= 45.0 or "front" in favour_tracks:
		var p_clean: float = LINE_CLEANER_CHANCE + (e.rigor - 50.0) / 250.0
		e.can_clean_lines = rng.randf() < clampf(p_clean, 0.1, 0.7)

	e.daily_wage = _wage_for(e)
	return e


## Chance a front-of-house candidate can also clean tap lines (before rigor).
const LINE_CLEANER_CHANCE: float = 0.35
## Wage multiplier for a bartender who can clean tap lines.
const LINE_CLEANER_WAGE_MULT: float = 1.2

func _wage_for(e: Employee) -> float:
	var base := 40.0 + e.best_talent() * 0.85
	match e.tier:
		Employee.Tier.CASUAL:     base *= 0.7
		Employee.Tier.APPRENTICE: base *= 0.8
		Employee.Tier.SPECIALIST: base *= 1.25
		Employee.Tier.VETERAN:    base *= 1.5
	if e.can_clean_lines:
		base *= LINE_CLEANER_WAGE_MULT
	return round(base)


const FIRST_NAMES := ["Marta","Ruthie","Devin","Abe","Bex","Sol","Wen","Pim",
	"Ines","Tam","Kell","Josef","Nix","Hal","Junie","Otis","Vale","Cyd",
	"Rowan","Mika","Dessa","Bram","Lior","Ferd","Noa","Wells"]
const LAST_NAMES := ["Oyelaran","Vann","Doyle","Crowe","Sarr","Bex","Ashfield",
	"Mott","Rhee","Calder","Puig","Nowak","Sterling","Oakwell","Vane","Lund",
	"Ferreira","Attah","Kovac","Deane"]


func _random_name(rng: RandomNumberGenerator) -> String:
	return "%s %s" % [
		FIRST_NAMES[rng.randi() % FIRST_NAMES.size()],
		LAST_NAMES[rng.randi() % LAST_NAMES.size()],
	]


func hire(e: Employee) -> bool:
	if employees.size() >= max_staff():
		return false
	if e.id == "":
		e.id = "emp_%d" % _next_id
		_next_id += 1
	e.hired_on_day = _today()
	var ls = _learning()
	if ls:
		e.skills_at_hire = (ls.snapshot(e.id).get("skills", {}) as Dictionary).duplicate()
	employees[e.id] = e
	employee_hired.emit(e.id)
	roster_changed.emit()
	return true


func fire(eid: String) -> void:
	depart(eid, "fired")


# ─── Teams ───────────────────────────────────────────────────────────────────

func create_team(kind: int, team_name: String = "") -> Team:
	var t := Team.new()
	t.id = "team_%d" % _next_id
	_next_id += 1
	t.kind = kind
	t.team_name = team_name if team_name != "" else Team.kind_label(kind)
	t.formed_on_day = _today()
	for s in StationDatabase.stations_for_kind(kind):
		t.station_ids.append(s.id)
	teams[t.id] = t
	team_changed.emit(t.id)
	roster_changed.emit()
	return t


func _remove_from_team(e: Employee) -> void:
	var t := get_team(e.team_id)
	if t == null:
		return
	if t.lead_id == e.id:
		var old := t.lead_id
		t.lead_id = ""
		lead_changed.emit(t.id, old, "")
	t.crew_ids.erase(e.id)
	e.team_id = ""
	team_changed.emit(t.id)


func assign_to_team(eid: String, tid: String) -> bool:
	var e := get_employee(eid)
	var t := get_team(tid)
	if e == null:
		return false
	_remove_from_team(e)
	if t == null:
		roster_changed.emit()
		return true
	t.crew_ids.append(eid)
	e.team_id = tid
	# Default them onto a NARROW slice of the team's work, not all of it.
	# Handing someone every station would max their variety on day one and
	# quietly disable the whole "narrow assignment breeds boredom" mechanic —
	# widening someone's rotation has to be a decision the player makes.
	if e.assigned_stations.is_empty() and not t.station_ids.is_empty():
		e.assigned_stations = t.station_ids.slice(0, mini(2, t.station_ids.size()))
	team_changed.emit(tid)
	roster_changed.emit()
	return true


func set_stations(eid: String, station_ids: Array) -> void:
	var e := get_employee(eid)
	if e == null:
		return
	e.assigned_stations = station_ids.duplicate()
	roster_changed.emit()


## Promote. The lead slot is where high ego becomes PRODUCTIVE instead of
## corrosive — but promoting the wrong person is the single most expensive
## mistake available to the player.
func promote_lead(tid: String, eid: String) -> bool:
	var t := get_team(tid)
	var e := get_employee(eid)
	if t == null or e == null:
		return false
	var used := 0
	for other in teams.values():
		if (other as Team).lead_id != "" and (other as Team).id != tid:
			used += 1
	if used >= max_lead_slots():
		return false

	var old := t.lead_id
	if old != "" and old != eid:
		var demoted := get_employee(old)
		if demoted:
			t.crew_ids.append(old)
			# Demotion is never free — an ego that had a slot and lost it.
			demoted.fulfillment = maxf(0.0, demoted.fulfillment - (demoted.ego / 100.0) * 30.0)
	t.crew_ids.erase(eid)
	t.lead_id = eid
	t.lead_since_day = _today()
	e.team_id = tid
	lead_changed.emit(tid, old, eid)
	team_changed.emit(tid)
	roster_changed.emit()
	return true


## Split a team in two — the CORRECT answer to two strong headstrong workers,
## and it costs you a lead slot to do it.
func split_team(tid: String, move_ids: Array, new_kind: int = -1,
		new_name: String = "") -> Team:
	var src := get_team(tid)
	if src == null:
		return null
	var kind: int = new_kind if new_kind >= 0 else src.kind
	var t := create_team(kind, new_name)
	t.parent_team_id = tid
	for eid in move_ids:
		var e := get_employee(eid)
		if e == null:
			continue
		if src.lead_id == eid:
			src.lead_id = ""
		src.crew_ids.erase(eid)
		t.crew_ids.append(eid)
		e.team_id = t.id
	var ls = _learning()
	if ls:
		ls.note_management_event("clean_team_split")
	team_changed.emit(tid)
	team_changed.emit(t.id)
	roster_changed.emit()
	return t


# ─── Training ────────────────────────────────────────────────────────────────

## Direct instruction. Requires the player at 50+ in the skill; caps the
## student below you, because you cannot teach past your own understanding.
func instruct(eid: String, skill_id: String) -> Dictionary:
	var e := get_employee(eid)
	var ls = _learning()
	if e == null or ls == null:
		return {"ok": false, "reason": "missing"}
	var mine: float = ls.skill(skill_id)
	if mine < 50.0:
		return {"ok": false, "reason": "You don't know this well enough to teach it."}
	var cap: float = minf(mine - 15.0, e.talent_cap(skill_id))
	var cur: float = ls.skill(skill_id, e.id)
	if cur >= cap:
		return {"ok": false, "reason": "They've learned all you can teach them."}
	ls.grant(skill_id, minf(8.0, cap - cur), e.id)
	e.last_skill_gain_day = _today()
	if not (skill_id in e.taught_by_player):
		e.taught_by_player.append(skill_id)
	# Teaching restores a lot — it is the answer to the growth input, and the
	# single biggest retention lever short of a promotion.
	e.fulfillment = minf(100.0, e.fulfillment + 18.0)
	ls.note_management_event("taught_a_skill")
	roster_changed.emit()
	return {"ok": true}


## Cross-training: staff teaching staff. Requires 70+ AND non-negative
## chemistry — a veteran cannot teach someone who can't stand them. That
## constraint is what stops the self-developing org from being automatic.
func cross_train(teacher_id: String, student_id: String, skill_id: String) -> Dictionary:
	var teacher := get_employee(teacher_id)
	var student := get_employee(student_id)
	var ls = _learning()
	if teacher == null or student == null or ls == null:
		return {"ok": false, "reason": "missing"}
	var tv: float = ls.skill(skill_id, teacher_id)
	if tv < 70.0:
		return {"ok": false, "reason": "%s isn't skilled enough to teach that." % teacher.employee_name}
	var r := relationship(teacher_id, student_id)
	if r and r.value < 0.0:
		return {"ok": false, "reason": "%s won't learn from %s." %
			[student.employee_name, teacher.employee_name]}
	var cap: float = minf(tv - 15.0, student.talent_cap(skill_id))
	var cur: float = ls.skill(skill_id, student_id)
	if cur >= cap:
		return {"ok": false, "reason": "Nothing left to pass on."}
	ls.grant(skill_id, minf(6.0, cap - cur), student_id)
	student.last_skill_gain_day = _today()
	student.fulfillment = minf(100.0, student.fulfillment + 10.0)
	# A veteran's fulfilment comes from MENTORING, not from learning.
	teacher.fulfillment = minf(100.0, teacher.fulfillment + 6.0)
	ls.note_management_event("unsupervised_crosstrain")
	roster_changed.emit()
	return {"ok": true}


## Send them to the institute on your money. They come back more capable and
## more loyal — and more poachable.
func send_to_institute(eid: String, skill_id: String, cost: float) -> Dictionary:
	var e := get_employee(eid)
	var ls = _learning()
	var em = get_node_or_null("/root/EconomyManager")
	if e == null or ls == null:
		return {"ok": false, "reason": "missing"}
	if em and em.has_method("spend_money") and not em.spend_money(cost):
		return {"ok": false, "reason": "Not enough money."}
	ls.raise_ceiling(skill_id, "research", e.id)
	ls.grant(skill_id, 15.0, e.id)
	e.last_skill_gain_day = _today()
	e.fulfillment = minf(100.0, e.fulfillment + 25.0)
	roster_changed.emit()
	return {"ok": true}


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	var emps := {}
	for eid in employees:
		emps[eid] = (employees[eid] as Employee).to_dict()
	var tms := {}
	for tid in teams:
		tms[tid] = (teams[tid] as Team).to_dict()
	var rels := {}
	for key in relationships:
		rels[key] = (relationships[key] as StaffRelationship).to_dict()
	return {
		"employees": emps, "teams": tms, "relationships": rels,
		"alumni": alumni.duplicate(true), "next_id": _next_id,
	}


func load_save_data(data: Dictionary) -> void:
	employees.clear()
	teams.clear()
	relationships.clear()
	for eid in (data.get("employees", {}) as Dictionary):
		employees[eid] = Employee.from_dict(data["employees"][eid])
	for tid in (data.get("teams", {}) as Dictionary):
		teams[tid] = Team.from_dict(data["teams"][tid])
	for key in (data.get("relationships", {}) as Dictionary):
		relationships[key] = StaffRelationship.from_dict(data["relationships"][key])
	alumni = (data.get("alumni", []) as Array).duplicate(true)
	_next_id = int(data.get("next_id", 1))
	roster_changed.emit()


# ─── Legacy EmployeeManager compatibility ────────────────────────────────────

func get_by_role(role: int) -> Array:
	var out := []
	for e in employees.values():
		if (e as Employee).role == role:
			out.append(e)
	return out


## Everyone who can run the bar: hired as a bartender, or on front of house this week.
func bartenders() -> Array:
	var wp = get_node_or_null("/root/WeeklyPlan")
	var ts = get_node_or_null("/root/TrailState")
	return employees.values().filter(func(e): return (e.role == Employee.Role.BARTENDER \
			or (wp != null and str(wp.get_worker_focus(e.id)) == "front")) \
			and not (ts != null and LegalTaproom.is_posted(ts, e.id)))   # not if they're out at a trail taproom


func average_happiness() -> float:
	if employees.is_empty():
		return 100.0
	var total := 0.0
	for e in employees.values():
		total += (e as Employee).fulfillment
	return total / float(employees.size())
