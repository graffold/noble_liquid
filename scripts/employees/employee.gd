# employee.gd
# One member of staff. Plain data + derived helpers; the SIMULATION lives in
# StaffRoster and the PRESENTATION lives in StaffLens. Nothing outside those
# two should read this object directly.
#
# Skills are NOT stored here — they live in LearningSystem keyed by this
# employee's `id`, so the player and every employee share one skill model.
# What IS stored here is who they are: talent (their personal ceiling per
# track), aptitude (learn rate), personality, and history.
#
# ⚠ class_name Employee and the Role enum are PRESERVED — taproom_reputation.gd
# calls Employee.Role.BARTENDER. No longer `extends Resource`: state is saved
# as a Dictionary like every other system in this project.
class_name Employee

enum Role  { BREWER, BARTENDER, FARMER, CLEANER, MANAGER }

## Hiring ladder. Tiers are about CEILING and PRICE, not personality — and
## CASUAL/VETERAN both have low ambition for opposite reasons (one has no
## ceiling to waste, the other has already arrived).
enum Tier  { CASUAL, APPRENTICE, JOURNEYMAN, SPECIALIST, VETERAN }

enum Archetype { GRINDER, PRODIGY, TECHNICIAN, FIREFIGHTER,
                 OLD_HAND, HOST, HERMIT, CLIMBER }

## Fulfilment bands. These ARE the escalation stages — the label is the warning.
enum Stage { CONTENT, RESTLESS, ASKING, SLIPPING, NOTICE, GONE }

const STAGE_FLOOR := {
	Stage.CONTENT:  70.0,
	Stage.RESTLESS: 50.0,
	Stage.ASKING:   30.0,
	Stage.SLIPPING: 15.0,
}

const NOTICE_DAYS: int = 7
const HAPPINESS_DECAY: float = 2.0
const ENERGY_REGEN: float    = 40.0

# ─── Identity ────────────────────────────────────────────────────────────────
var id: String = ""                  # stable; keys relationships, teams, skills
var employee_name: String = "Unknown"
var tier: int = Tier.JOURNEYMAN
var archetype: int = Archetype.GRINDER
var role: int = Role.BREWER
var daily_wage: float = 80.0
var hired_on_day: int = 0

# ─── Capability ──────────────────────────────────────────────────────────────
## Per-TRACK personal ceiling (0..100). Seven tracks, not twenty-two skills —
## matches how you'd actually describe someone ("great cellar hand"), and every
## skill inherits its track's cap.
var talent: Dictionary = {}          # track -> 0..100
var aptitude: Dictionary = {}        # track -> 0.5..2.0 learn-rate multiplier

# ─── Personality (0..100, 50 = neutral) ──────────────────────────────────────
var drive: float = 50.0              # Type B     ←→ Type A
var ego: float = 50.0                # deferential←→ headstrong
var rigor: float = 50.0              # improviser ←→ exacting
var sociability: float = 50.0        # solitary   ←→ sociable
var ambition: float = 50.0           # how much growth they NEED
## WORK ETHIC. Deliberately its own axis rather than a composite: talent is
## "can they", ambition is "do they want more", and reliability is "do they
## turn up and do it properly every time". Keeping it separate is what lets you
## hire a lazy-but-precise Technician or a tireless-but-sloppy Firefighter —
## combinations that make characters instead of stat blocks.
## Shows up mechanically as inconsistent auto-run output, not as a mood.
var reliability: float = 60.0
## Bartenders only: trained to clean tap lines (TapLineState overnight). Costs more.
var can_clean_lines: bool = false

# ─── Live state ──────────────────────────────────────────────────────────────
var fulfillment: float = 100.0
var energy: float = 100.0
var team_id: String = ""             # "" = unassigned
var assigned_stations: Array = []    # station ids

# ─── History (feeds fulfilment AND the alumni loop) ──────────────────────────
var station_days: Dictionary = {}    # station_id -> int      (variety input)
var last_skill_gain_day: int = -1    #                        (growth input)
var skills_at_hire: Dictionary = {}
var taught_by_player: Array = []     # skill ids YOU personally taught
var notice_given_on_day: int = -1    # -1 = not leaving
var leave_reason: String = ""

# ─── Derived cache ───────────────────────────────────────────────────────────
# Recomputed once per tick_day so readings are STABLE within a day — StaffLens
# seeds its distortion on (subject, field, day), and a value that moved mid-day
# would shimmer and give the noise away.
var _fulfil_parts: Dictionary = {}   # growth/utilization/variety/chemistry -> 0..1


# ─── Legacy compat ───────────────────────────────────────────────────────────
## DEPRECATED shim — taproom_reputation.gd reads emp.skill_level for the
## bartender bonus. Migrate that call site to skill_in("draft_service"), then
## delete this.
var skill_level: int:
	get: return int(skill_in("draft_service"))

## DEPRECATED alias. Older UI read `happiness`; fulfilment replaced it.
var happiness: float:
	get: return fulfillment


# ─── Skills (delegated to LearningSystem) ────────────────────────────────────

func skill_in(skill_id: String) -> float:
	var ls = Engine.get_main_loop().root.get_node_or_null("LearningSystem") \
		if Engine.get_main_loop() else null
	if ls == null:
		return 0.0
	return ls.skill(skill_id, id)


## Their personal ceiling for a skill = the talent of the track it belongs to.
func talent_cap(skill_id: String) -> float:
	var ls = Engine.get_main_loop().root.get_node_or_null("LearningSystem") \
		if Engine.get_main_loop() else null
	if ls == null:
		return 50.0
	var track = ls.track_of(skill_id)
	return float(talent.get(track, 50.0))


## Competence at a station = the skill that station exercises.
func skill_at_station(station_id: String) -> float:
	var sid := StationDatabase.skill_for(station_id)
	return skill_in(sid) if sid != "" else 0.0


## Their single strongest track — the yardstick "am I being used to my
## potential" is measured against.
func best_track() -> String:
	var best := ""
	var best_v := -1.0
	for t in talent:
		if float(talent[t]) > best_v:
			best_v = float(talent[t])
			best = str(t)
	return best


func best_talent() -> float:
	var b := best_track()
	return float(talent.get(b, 0.0)) if b != "" else 0.0


# ─── Fulfilment ──────────────────────────────────────────────────────────────

func stage() -> int:
	if notice_given_on_day >= 0:
		return Stage.NOTICE
	if fulfillment >= float(STAGE_FLOOR[Stage.CONTENT]):
		return Stage.CONTENT
	if fulfillment >= float(STAGE_FLOOR[Stage.RESTLESS]):
		return Stage.RESTLESS
	if fulfillment >= float(STAGE_FLOOR[Stage.ASKING]):
		return Stage.ASKING
	return Stage.SLIPPING


static func stage_label(s: int) -> String:
	match s:
		Stage.CONTENT:  return "content"
		Stage.RESTLESS: return "restless"
		Stage.ASKING:   return "asking"
		Stage.SLIPPING: return "slipping"
		Stage.NOTICE:   return "GIVING NOTICE"
		Stage.GONE:     return "gone"
	return "—"


func fulfil_part(key: String) -> float:
	return float(_fulfil_parts.get(key, 1.0))


func set_fulfil_parts(parts: Dictionary) -> void:
	_fulfil_parts = parts.duplicate()


func station_variety() -> int:
	return station_days.size()


func days_employed(today: int) -> int:
	return maxi(0, today - hired_on_day)


func days_since_skill_gain(today: int) -> int:
	if last_skill_gain_day < 0:
		return maxi(0, today - hired_on_day)
	return maxi(0, today - last_skill_gain_day)


# ─── Legacy behaviour (kept so existing callers don't break) ─────────────────

func work() -> float:
	var efficiency: float = (best_talent() / 100.0) * (energy / 100.0)
	energy = max(0.0, energy - 20.0)
	return efficiency


func rest() -> void:
	energy = min(100.0, energy + ENERGY_REGEN)


func pay() -> bool:
	var em = Engine.get_main_loop().root.get_node_or_null("EconomyManager") \
		if Engine.get_main_loop() else null
	if em and em.has_method("spend_money"):
		if not em.spend_money(daily_wage):
			fulfillment = max(0.0, fulfillment - 20.0)
			return false
	return true


## A raise buys TIME, not contentment — money does not fix boredom. The bump
## is small and it decays back, which is the honest answer.
func bonus(amount: float) -> void:
	var em = Engine.get_main_loop().root.get_node_or_null("EconomyManager") \
		if Engine.get_main_loop() else null
	if em and em.has_method("spend_money"):
		if em.spend_money(amount):
			fulfillment = min(100.0, fulfillment + 10.0)


func role_name() -> String:
	return Role.keys()[role].capitalize()


static func tier_label(t: int) -> String:
	match t:
		Tier.CASUAL:     return "Casual"
		Tier.APPRENTICE: return "Apprentice"
		Tier.JOURNEYMAN: return "Journeyman"
		Tier.SPECIALIST: return "Specialist"
		Tier.VETERAN:    return "Veteran"
	return "—"


static func archetype_label(a: int) -> String:
	match a:
		Archetype.GRINDER:     return "The Grinder"
		Archetype.PRODIGY:     return "The Prodigy"
		Archetype.TECHNICIAN:  return "The Technician"
		Archetype.FIREFIGHTER: return "The Firefighter"
		Archetype.OLD_HAND:    return "The Old Hand"
		Archetype.HOST:        return "The Host"
		Archetype.HERMIT:      return "The Hermit"
		Archetype.CLIMBER:     return "The Climber"
	return "—"


# ─── Serialisation ───────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	return {
		"id": id, "employee_name": employee_name, "tier": tier,
		"archetype": archetype, "role": role, "daily_wage": daily_wage,
		"hired_on_day": hired_on_day,
		"talent": talent.duplicate(), "aptitude": aptitude.duplicate(),
		"drive": drive, "ego": ego, "rigor": rigor,
		"sociability": sociability, "ambition": ambition,
		"reliability": reliability,
		"can_clean_lines": can_clean_lines,
		"fulfillment": fulfillment, "energy": energy,
		"team_id": team_id, "assigned_stations": assigned_stations.duplicate(),
		"station_days": station_days.duplicate(),
		"last_skill_gain_day": last_skill_gain_day,
		"skills_at_hire": skills_at_hire.duplicate(),
		"taught_by_player": taught_by_player.duplicate(),
		"notice_given_on_day": notice_given_on_day,
		"leave_reason": leave_reason,
		"fulfil_parts": _fulfil_parts.duplicate(),
	}


static func from_dict(d: Dictionary) -> Employee:
	var e := Employee.new()
	e.id                  = str(d.get("id", ""))
	e.employee_name       = str(d.get("employee_name", "Unknown"))
	e.tier                = int(d.get("tier", Tier.JOURNEYMAN))
	e.archetype           = int(d.get("archetype", Archetype.GRINDER))
	e.role                = int(d.get("role", Role.BREWER))
	e.daily_wage          = float(d.get("daily_wage", 80.0))
	e.hired_on_day        = int(d.get("hired_on_day", 0))
	e.talent              = (d.get("talent", {}) as Dictionary).duplicate()
	e.aptitude            = (d.get("aptitude", {}) as Dictionary).duplicate()
	e.drive               = float(d.get("drive", 50.0))
	e.ego                 = float(d.get("ego", 50.0))
	e.rigor               = float(d.get("rigor", 50.0))
	e.sociability         = float(d.get("sociability", 50.0))
	e.ambition            = float(d.get("ambition", 50.0))
	e.reliability         = float(d.get("reliability", 60.0))
	e.can_clean_lines = bool(d.get("can_clean_lines", false))
	e.fulfillment         = float(d.get("fulfillment", 100.0))
	e.energy              = float(d.get("energy", 100.0))
	e.team_id             = str(d.get("team_id", ""))
	e.assigned_stations   = (d.get("assigned_stations", []) as Array).duplicate()
	e.station_days        = (d.get("station_days", {}) as Dictionary).duplicate()
	e.last_skill_gain_day = int(d.get("last_skill_gain_day", -1))
	e.skills_at_hire      = (d.get("skills_at_hire", {}) as Dictionary).duplicate()
	e.taught_by_player    = (d.get("taught_by_player", []) as Array).duplicate()
	e.notice_given_on_day = int(d.get("notice_given_on_day", -1))
	e.leave_reason        = str(d.get("leave_reason", ""))
	e._fulfil_parts       = (d.get("fulfil_parts", {}) as Dictionary).duplicate()
	return e
