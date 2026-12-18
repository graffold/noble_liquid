# learning_system.gd — Autoload "LearningSystem".
#
# The OWNER-AGNOSTIC skill store. The player and every employee run through
# identical code — `owner_id` is "player" for the player, or an Employee.id.
# Building it owner-agnostic from day one is deliberate: retrofitting a
# player-only skill system to also carry 15 employees is a rewrite.
#
# THE CEILING RULE (the spine of the whole learning design):
#     practice alone caps a skill at 60
#     research raises the ceiling to  80
#     a mentor raises the ceiling to 100
# So grinding gets you competent, study gets you good, and only a person can
# make you a master.
#
# MISCONCEPTIONS are the cost of learning from free sources. They are not
# noise — they are SYSTEMATIC bias, always in the same direction, and they
# corrupt what the UI shows you (see StaffLens). Clearing one requires a paid
# course or a mentor.
#
# DISCOVERY FLAGS are facts about the PLAYER'S AWARENESS, not about the world
# ("I have learned that stagnation makes people quit"). They gate UI fields.
extends Node

signal skill_changed(owner_id: String, skill_id: String, new_value: float)
signal ceiling_raised(owner_id: String, skill_id: String, new_ceiling: float)
signal tier_reached(owner_id: String, skill_id: String, tier: int)
signal misconception_gained(owner_id: String, key: String)
signal misconception_cleared(owner_id: String, key: String)
signal discovered(flag: String)

const PLAYER := "player"

const MAX := 100.0
const PRACTICE_CEILING := 60.0
const RESEARCH_CEILING := 80.0
const MENTOR_CEILING   := 100.0

## Named tiers, matching the YeastKnowledge label convention so skill readouts
## are consistent across the game.
enum Tier { UNKNOWN, NOVICE, BASIC, FAMILIAR, EXPERIENCED, EXPERT, MASTER }

const TIER_FLOOR := {
	Tier.NOVICE: 1.0, Tier.BASIC: 25.0, Tier.FAMILIAR: 40.0,
	Tier.EXPERIENCED: 55.0, Tier.EXPERT: 70.0, Tier.MASTER: 90.0,
}

# ─── Skill registry ──────────────────────────────────────────────────────────
# skill_id -> { track, display, mentor_only }
# `mentor_only` skills are CAPABILITIES, not numbers: locked at 0 until a
# person teaches you. You can see the building; you just can't do the verb.
const SKILLS := {
	# Brewhouse craft
	"mash_chemistry":   {"track": "brewing",  "display": "Water & Mash Chemistry", "mentor_only": false},
	"lautering":        {"track": "brewing",  "display": "Lautering",              "mentor_only": false},
	"hop_utilization":  {"track": "brewing",  "display": "Hop Utilization",        "mentor_only": false},
	"heat_exchange":    {"track": "brewing",  "display": "Heat Exchange & KO",     "mentor_only": false},
	"sanitation":       {"track": "brewing",  "display": "Sanitation & CIP",       "mentor_only": false},
	# Cellar
	"fermentation":     {"track": "cellar",   "display": "Fermentation Mgmt",      "mentor_only": false},
	"yeast_handling":   {"track": "cellar",   "display": "Yeast Handling",         "mentor_only": true},
	"wild_fermentation":{"track": "cellar",   "display": "Wild Fermentation",      "mentor_only": true},
	"filtration":       {"track": "filter",   "display": "Filtration",             "mentor_only": true},
	# Packaging
	"packaging_do":     {"track": "packaging","display": "Packaging & DO Control", "mentor_only": false},
	"kegging":          {"track": "packaging","display": "Kegging & Cold Chain",   "mentor_only": false},
	# Agriculture
	"agronomy":         {"track": "farm",     "display": "Agronomy",               "mentor_only": false},
	"hop_growing":      {"track": "farm",     "display": "Hop Growing",            "mentor_only": false},
	"plant_breeding":   {"track": "farm",     "display": "Plant Breeding",         "mentor_only": true},
	"malting":          {"track": "farm",     "display": "Malting & Kilning",      "mentor_only": true},
	"water_management": {"track": "farm",     "display": "Water Management",       "mentor_only": false},
	# Trades
	"woodworking":      {"track": "trades",   "display": "Woodworking",            "mentor_only": false},
	"metalworking":     {"track": "trades",   "display": "Metalworking",           "mentor_only": true},
	"glassblowing":     {"track": "trades",   "display": "Glassblowing",           "mentor_only": true},
	"mining":           {"track": "trades",   "display": "Mining & Geology",       "mentor_only": false},
	"foraging":         {"track": "trades",   "display": "Foraging",               "mentor_only": false},
	"foresting":        {"track": "trades",   "display": "Foresting",              "mentor_only": false},
	# Front of house & business
	"draft_service":    {"track": "front",    "display": "Draft Service",          "mentor_only": false},
	# Palate is PRACTICABLE (user 12-07): every tasting trains it to 60, the
	# off-flavor kit / sensory study to 80, Wren (the palate mentor) to 100.
	"palate":           {"track": "front",    "display": "Palate & Sensory",       "mentor_only": false},
	"business":         {"track": "front",    "display": "Business & Marketing",   "mentor_only": false},
	"management":       {"track": "front",    "display": "Management",             "mentor_only": false},
}

const TRACKS := ["brewing", "cellar", "filter", "packaging", "farm", "trades", "front"]

# ─── Management XP sources ───────────────────────────────────────────────────
# Failure teaches MORE when you're bad and less when you're good; success is
# the reverse. That single asymmetry moves the player from "learning by getting
# burned" to "learning by getting it right" with no explicit stage machine.
const MGMT_XP := {
	"quiet_day":            0.04,   # per employee-day with no fulfilment decline
	"taught_a_skill":       1.5,
	"retained_at_notice":   6.0,
	"lead_held_cohesion":   8.0,
	"clean_team_split":     8.0,
	"unsupervised_crosstrain": 10.0,
	# Failure — capped ONCE PER CAUSE so churning staff can't be farmed.
	"lost_to_stagnation":   14.0,
	"lost_to_conflict":     14.0,
	"lost_to_underuse":     14.0,
	"lost_to_pay":          8.0,
	"team_broke_up":        18.0,
}

const FAILURE_CAUSES := ["lost_to_stagnation", "lost_to_conflict",
	"lost_to_underuse", "lost_to_pay", "team_broke_up"]

# ─── State ───────────────────────────────────────────────────────────────────
# owner_id -> { skill_id -> float }
var _skills: Dictionary = {}
# owner_id -> { skill_id -> float }   (absent = PRACTICE_CEILING)
var _ceilings: Dictionary = {}
# owner_id -> { skill_id -> true }    (mentor_only skills that have been taught)
var _unlocked: Dictionary = {}
# owner_id -> { misconception_key -> true }
var _misconceptions: Dictionary = {}
# flag -> true   (player awareness only — gates StaffLens fields)
var _discovered: Dictionary = {}
# cause -> true  (one-time management lessons already banked)
var _mgmt_causes_banked: Dictionary = {}


# ─── Reading ─────────────────────────────────────────────────────────────────

func skill(skill_id: String, owner_id: String = PLAYER) -> float:
	var owned: Dictionary = _skills.get(owner_id, {})
	return float(owned.get(skill_id, 0.0))


func ceiling(skill_id: String, owner_id: String = PLAYER) -> float:
	var owned: Dictionary = _ceilings.get(owner_id, {})
	return float(owned.get(skill_id, PRACTICE_CEILING))


## True once a mentor-only capability has actually been taught. Non-gated
## skills are always "unlocked".
func is_unlocked(skill_id: String, owner_id: String = PLAYER) -> bool:
	var info: Dictionary = SKILLS.get(skill_id, {})
	if not bool(info.get("mentor_only", false)):
		return true
	var owned: Dictionary = _unlocked.get(owner_id, {})
	return bool(owned.get(skill_id, false))


## A skill-scaled random roll for OFF-SCREEN work (an employee's automated
## brew day, filter run, etc.) — standing in for the score a real minigame
## attempt would have produced, without a minigame to produce it. The MEAN
## rises with skill (a novice averages mediocre, a master averages strong)
## and the SPREAD narrows with skill (a novice might nail it or botch it; a
## master is dependably good, not dependably perfect). Returns 0..1, the
## same shape as every existing minigame accuracy/quality score in this game.
func skill_roll(skill_id: String, owner_id: String = PLAYER) -> float:
	var sk: float = clampf(skill(skill_id, owner_id), 0.0, 100.0) / 100.0
	var mean: float = lerpf(0.35, 0.90, sk)
	var stddev: float = lerpf(0.22, 0.05, sk)
	return clampf(randfn(mean, stddev), 0.0, 1.0)


func tier(skill_id: String, owner_id: String = PLAYER) -> int:
	var v := skill(skill_id, owner_id)
	var best := Tier.UNKNOWN
	for t in TIER_FLOOR:
		if v >= float(TIER_FLOOR[t]):
			best = maxi(best, int(t))
	return best


func tier_label(skill_id: String, owner_id: String = PLAYER) -> String:
	match tier(skill_id, owner_id):
		Tier.NOVICE:      return "Novice"
		Tier.BASIC:       return "Basic"
		Tier.FAMILIAR:    return "Familiar"
		Tier.EXPERIENCED: return "Experienced"
		Tier.EXPERT:      return "Expert"
		Tier.MASTER:      return "Master"
	return "Unknown"


static func display_name(skill_id: String) -> String:
	var info: Dictionary = SKILLS.get(skill_id, {})
	return str(info.get("display", skill_id))


static func track_of(skill_id: String) -> String:
	var info: Dictionary = SKILLS.get(skill_id, {})
	return str(info.get("track", ""))


static func skills_in_track(track: String) -> Array:
	var out := []
	for sid in SKILLS:
		if str((SKILLS[sid] as Dictionary).get("track", "")) == track:
			out.append(sid)
	return out


# ─── Earning ─────────────────────────────────────────────────────────────────

## Practice XP from doing the thing. Clamped to the owner's ceiling for this
## skill — grinding a station forever will NOT carry you past 60 unless you
## have studied or been taught.
## `quality` (0..1) weights the gain: a 92%-accuracy mash-in teaches more than
## a 40% one. Outcome-weighted, not attempt-weighted.
func add_practice(skill_id: String, amount: float, owner_id: String = PLAYER,
		quality: float = 1.0) -> float:
	if not SKILLS.has(skill_id) or amount <= 0.0:
		return 0.0
	if not is_unlocked(skill_id, owner_id):
		return 0.0
	var cap := ceiling(skill_id, owner_id)
	var cur := skill(skill_id, owner_id)
	if cur >= cap:
		return 0.0
	var gain: float = amount * clampf(0.35 + quality * 0.65, 0.0, 1.0)
	var new_value: float = minf(cap, cur + gain)
	_set_skill(owner_id, skill_id, new_value)
	return new_value - cur


## Raise the ceiling. `source` is "research" (80) or "mentor" (100). A mentor
## also UNLOCKS a mentor_only capability — that is what makes it a capability
## rather than a number.
func raise_ceiling(skill_id: String, source: String, owner_id: String = PLAYER) -> void:
	if not SKILLS.has(skill_id):
		return
	var target := RESEARCH_CEILING if source == "research" else MENTOR_CEILING
	if source == "mentor":
		var un: Dictionary = _unlocked.get(owner_id, {})
		if not bool(un.get(skill_id, false)):
			un[skill_id] = true
			_unlocked[owner_id] = un
	var owned: Dictionary = _ceilings.get(owner_id, {})
	if float(owned.get(skill_id, PRACTICE_CEILING)) >= target:
		return
	owned[skill_id] = target
	_ceilings[owner_id] = owned
	ceiling_raised.emit(owner_id, skill_id, target)


## Unlock a mentor_only capability WITHOUT raising its ceiling — an NPC's first
## lesson teaches the basics; mastery (ceiling 100) still needs a real mentor.
func unlock_capability(skill_id: String, owner_id: String = PLAYER) -> void:
	if not SKILLS.has(skill_id):
		return
	var un: Dictionary = _unlocked.get(owner_id, {})
	if bool(un.get(skill_id, false)):
		return
	un[skill_id] = true
	_unlocked[owner_id] = un
	skill_changed.emit(owner_id, skill_id, skill(skill_id, owner_id))


## Direct grant — used by research (quiz score x weight) and mentor lessons,
## which hand over understanding rather than reps.
func grant(skill_id: String, amount: float, owner_id: String = PLAYER) -> void:
	if not SKILLS.has(skill_id) or amount <= 0.0:
		return
	var cap := ceiling(skill_id, owner_id)
	_set_skill(owner_id, skill_id, minf(cap, skill(skill_id, owner_id) + amount))


## One person teaching another directly — an experienced employee mentoring
## the player, a lead mentoring their crew, etc. "You cannot out-learn your
## teacher": the learner is never raised past the teacher's OWN current
## skill value. If the teacher is themselves past the practice ceiling (60),
## they can pull the learner's ceiling up too — a near-Master (90+) unlocks
## the full mentor ceiling (100); anyone else past 60 unlocks the research
## ceiling (80). Two people both under 60 can still swap knowledge — it just
## won't raise either of their ceilings, since neither has broken it yet.
## Returns {ok, reason} or {ok, gain, new_value}.
func mentor(skill_id: String, teacher_id: String, learner_id: String = PLAYER) -> Dictionary:
	if not SKILLS.has(skill_id):
		return {"ok": false, "reason": "Not a real skill."}
	var teacher_skill := skill(skill_id, teacher_id)
	var learner_skill := skill(skill_id, learner_id)
	if teacher_skill <= learner_skill + 1.0:
		return {"ok": false, "reason": "They don't know more about this than you do yet."}
	if teacher_skill >= MENTOR_CEILING - 5.0:
		raise_ceiling(skill_id, "mentor", learner_id)
	elif teacher_skill > PRACTICE_CEILING:
		raise_ceiling(skill_id, "research", learner_id)
	var target := minf(teacher_skill, ceiling(skill_id, learner_id))
	var gain := maxf(0.0, target - learner_skill)
	if gain > 0.0:
		grant(skill_id, gain, learner_id)
	return {"ok": true, "gain": gain, "new_value": skill(skill_id, learner_id)}


func _set_skill(owner_id: String, skill_id: String, value: float) -> void:
	var owned: Dictionary = _skills.get(owner_id, {})
	var old_tier := tier(skill_id, owner_id)
	owned[skill_id] = clampf(value, 0.0, MAX)
	_skills[owner_id] = owned
	skill_changed.emit(owner_id, skill_id, owned[skill_id])
	var new_tier := tier(skill_id, owner_id)
	if new_tier > old_tier:
		tier_reached.emit(owner_id, skill_id, new_tier)


# ─── BBL practice (Brewing / Cellar / Filter) ────────────────────────────────
# A second, TRACK-level earning path alongside add_practice()'s per-skill reps.
# Real beer volume (bbl) processed through a pipeline stage drives every skill
# in that track toward a shared, curve-implied target — quality-weighted the
# same way add_practice() already is (a sloppy brew day teaches less per bbl
# than a clean one). Packaging doesn't use this: canning_run.gd/beer_keg.gd
# already grant packaging_do/kegging practice directly, per-unit.
#
# The 11-rung flavor "Level" ladder is a separate, simple bbl milestone
# tracker — always accurate, never quality-weighted — meant to sit alongside
# the real (and sometimes lagging) skill score/Tier in the UI. Its anchors
# line up with TIER_FLOOR on purpose: 50 bbl -> Basic, 250 -> Familiar,
# 1,000 -> Experienced (the "average US brewery/year" milestone), 5,000 ->
# Expert, 20,000 -> Master. Levels past Master (40k, 80k) are bragging
# rights only — the skill score itself is already capped.
const BBL_LEVELS := [
	{"bbl": 0.0,     "name": "Homebrewer"},
	{"bbl": 50.0,    "name": "Faking It Till You Make It"},
	{"bbl": 100.0,   "name": "Getting the Hang of It"},
	{"bbl": 250.0,   "name": "Not Just a Hobby Anymore"},
	{"bbl": 500.0,   "name": "Actually Kind of Good at This"},
	{"bbl": 1000.0,  "name": "Making a Living at This"},
	{"bbl": 5000.0,  "name": "Running With the Big Dogs"},
	{"bbl": 10000.0, "name": "Made It"},
	{"bbl": 20000.0, "name": "Local Legend"},
	{"bbl": 40000.0, "name": "They Know My Name Downtown"},
	{"bbl": 80000.0, "name": "Brewing Royalty"},
]

# Anchor points for the bbl -> raw-skill curve, interpolated in log10(bbl)
# space between rungs so a Level milestone and its Tier floor land on the
# same cumulative bbl total.
const BBL_SKILL_ANCHORS := [
	[0.0, 0.0], [1.0, 1.0], [50.0, 25.0], [250.0, 40.0],
	[1000.0, 55.0], [5000.0, 70.0], [20000.0, 90.0], [80000.0, 100.0],
]

# owner_id -> { track -> cumulative bbl float }
var _bbl: Dictionary = {}


## Cumulative bbl this owner has processed through `track` (brewing/cellar/filter).
func bbl(track: String, owner_id: String = PLAYER) -> float:
	var owned: Dictionary = _bbl.get(owner_id, {})
	return float(owned.get(track, 0.0))


## Raw 0..100 skill value a given cumulative bbl total implies, ignoring any
## ceiling — add_bbl_practice() below applies the ceiling per-skill via the
## normal add_practice() path.
static func skill_from_bbl(cumulative_bbl: float) -> float:
	if cumulative_bbl <= 0.0:
		return 0.0
	var n := BBL_SKILL_ANCHORS.size()
	for i in range(n - 1):
		var hi: Array = BBL_SKILL_ANCHORS[i + 1]
		var is_last: bool = (i == n - 2)
		if cumulative_bbl <= hi[0] or is_last:
			var lo: Array = BBL_SKILL_ANCHORS[i]
			if lo[0] <= 0.0:
				return lerpf(lo[1], hi[1], clampf(cumulative_bbl / hi[0], 0.0, 1.0))
			var t: float = clampf((log(cumulative_bbl) - log(lo[0])) / (log(hi[0]) - log(lo[0])), 0.0, 1.0)
			return lerpf(lo[1], hi[1], t)
	return 100.0


## Which flavor-name rung (1-based) a cumulative bbl total has reached.
static func level_from_bbl(cumulative_bbl: float) -> int:
	var lvl := 1
	for i in range(BBL_LEVELS.size()):
		if cumulative_bbl >= float(BBL_LEVELS[i]["bbl"]):
			lvl = i + 1
	return lvl


## { level, name, bbl, next_bbl (-1.0 if maxed), bbl_to_next } for UI display.
func level_info(track: String, owner_id: String = PLAYER) -> Dictionary:
	var total: float = bbl(track, owner_id)
	var idx: int = level_from_bbl(total) - 1
	var out := {
		"level": idx + 1,
		"name":  String(BBL_LEVELS[idx]["name"]),
		"bbl":   total,
		"next_bbl": -1.0,
		"bbl_to_next": 0.0,
	}
	if idx + 1 < BBL_LEVELS.size():
		var next_bbl: float = float(BBL_LEVELS[idx + 1]["bbl"])
		out["next_bbl"] = next_bbl
		out["bbl_to_next"] = maxf(0.0, next_bbl - total)
	return out


## Real beer volume (bbl) processed through `track` — running a brew day,
## finishing a fermentation, completing a filter run. Every skill in the
## track is nudged toward the curve's target for the new cumulative total,
## quality-weighted through add_practice() exactly like a direct rep. Returns
## the total skill points actually gained across the track (post-ceiling).
func add_bbl_practice(track: String, bbl_amount: float, owner_id: String = PLAYER,
		quality: float = 1.0) -> float:
	if bbl_amount <= 0.0 or not TRACKS.has(track):
		return 0.0
	var new_total: float = record_bbl(track, bbl_amount, owner_id)
	var target: float = skill_from_bbl(new_total)
	var total_gain := 0.0
	for sid in skills_in_track(track):
		var delta: float = target - skill(sid, owner_id)
		if delta > 0.0:
			total_gain += add_practice(sid, delta, owner_id, quality)
	return total_gain


## Accumulate bbl into the Level ladder ONLY, with no skill-score effect.
## Packaging uses this alongside its own direct add_practice() calls
## (canning_run.gd / beer_keg.gd already grant packaging_do/kegging per-unit,
## flat, from earlier work) so its Level display stays populated without a
## second, competing curve fighting that grant. add_bbl_practice() above
## calls this too, for Brewing/Cellar/Filter, before doing its curve grant.
## Returns the new cumulative bbl total for `track`.
func record_bbl(track: String, bbl_amount: float, owner_id: String = PLAYER) -> float:
	if bbl_amount <= 0.0 or not TRACKS.has(track):
		return bbl(track, owner_id)
	var owned: Dictionary = _bbl.get(owner_id, {})
	var new_total: float = float(owned.get(track, 0.0)) + bbl_amount
	owned[track] = new_total
	_bbl[owner_id] = owned
	return new_total


# ─── Management XP ───────────────────────────────────────────────────────────

## Bank a management lesson. Failure causes are one-time (you learn the
## stagnation lesson ONCE — churning staff to farm XP gets you nothing after
## the first of each kind).
func note_management_event(cause: String, owner_id: String = PLAYER) -> float:
	if not MGMT_XP.has(cause):
		return 0.0
	var is_failure := cause in FAILURE_CAUSES
	if is_failure and bool(_mgmt_causes_banked.get(cause, false)):
		return 0.0

	var base: float = float(MGMT_XP[cause])
	var cur := skill("management", owner_id)
	var t: float = clampf(cur / MAX, 0.0, 1.0)
	# Failure scales DOWN with skill, success scales UP.
	var scaled: float = base * (lerpf(1.0, 0.25, t) if is_failure else lerpf(0.5, 1.5, t))

	if is_failure:
		_mgmt_causes_banked[cause] = true
		# A failure you actually LIVED THROUGH also teaches you to see the
		# thing that caused it — this is how the diagnosis fields unlock.
		match cause:
			"lost_to_stagnation": discover("learned:growth")
			"lost_to_underuse":   discover("learned:utilization")
			"lost_to_conflict":   discover("learned:chemistry")
			"team_broke_up":      discover("learned:variety")

	var cap := ceiling("management", owner_id)
	_set_skill(owner_id, "management", minf(cap, cur + scaled))
	return scaled


# ─── Beliefs ─────────────────────────────────────────────────────────────────
# THREE states, not two. The third one is what makes the deep dive worth doing:
#
#   HELD      — you believe the false claim. It bends what the UI shows you and
#               what you do, and you have no idea.
#   DISPUTED  — something has made you doubt it (a judge's note, a contradictory
#               result). You know it's wrong-ish; you don't know the truth.
#   DEFERRED  — you deep-dived, saw the sources disagree, couldn't adjudicate,
#               and chose to form NO belief. No penalty, no benefit, and an open
#               question in your notebook. Knowing that you don't know is a
#               legitimate and valuable state.

enum Belief { NONE, HELD, DISPUTED, DEFERRED }

## key -> day the belief was formed. Powers the retro-diff on the reveal
## screen ("for 47 days you added it at mash-in").
var _belief_since: Dictionary = {}
## key -> the source that planted it ("BrewNerd420's Brewing Blog").
var _belief_source: Dictionary = {}


func belief_state(key: String, owner_id: String = PLAYER) -> int:
	var owned: Dictionary = _misconceptions.get(owner_id, {})
	return int(owned.get(key, Belief.NONE))


## Only a HELD belief actually bends the game. Disputed and deferred do not —
## once you doubt it, you stop acting on it.
func has_misconception(key: String, owner_id: String = PLAYER) -> bool:
	return belief_state(key, owner_id) == Belief.HELD


func is_deferred(key: String, owner_id: String = PLAYER) -> bool:
	return belief_state(key, owner_id) == Belief.DEFERRED


func is_disputed(key: String, owner_id: String = PLAYER) -> bool:
	return belief_state(key, owner_id) == Belief.DISPUTED


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0


func _set_belief(key: String, state: int, owner_id: String, source: String = "") -> void:
	var owned: Dictionary = _misconceptions.get(owner_id, {})
	if state == Belief.NONE:
		owned.erase(key)
	else:
		owned[key] = state
	_misconceptions[owner_id] = owned
	if owner_id == PLAYER:
		if state == Belief.HELD and not _belief_since.has(key):
			_belief_since[key] = _today()
			if source != "":
				_belief_source[key] = source
		elif state == Belief.NONE:
			_belief_since.erase(key)
			_belief_source.erase(key)


func add_misconception(key: String, owner_id: String = PLAYER, source: String = "") -> void:
	if belief_state(key, owner_id) == Belief.HELD:
		return
	_set_belief(key, Belief.HELD, owner_id, source)
	misconception_gained.emit(owner_id, key)


## Plant doubt without resolving it — a judge's note, a contradictory result,
## an NPC's remark. The player stops acting on it but still doesn't know the
## truth, which is what sends them looking.
func dispute_misconception(key: String, owner_id: String = PLAYER) -> bool:
	if belief_state(key, owner_id) != Belief.HELD:
		return false
	_set_belief(key, Belief.DISPUTED, owner_id)
	return true


## Deep-dived, sources disagree, couldn't call it — form no belief.
func defer_claim(key: String, owner_id: String = PLAYER) -> void:
	if belief_state(key, owner_id) == Belief.HELD:
		return   # already believed; deferring is a decision made BEFORE adopting
	_set_belief(key, Belief.DEFERRED, owner_id)


func clear_misconception(key: String, owner_id: String = PLAYER) -> bool:
	if belief_state(key, owner_id) == Belief.NONE:
		return false
	_set_belief(key, Belief.NONE, owner_id)
	misconception_cleared.emit(owner_id, key)
	return true


## Days the player has acted on a false belief, for the reveal screen. -1 if
## they never held it.
func belief_age_days(key: String) -> int:
	if not _belief_since.has(key):
		return -1
	return maxi(0, _today() - int(_belief_since[key]))


func belief_source(key: String) -> String:
	return str(_belief_source.get(key, ""))


func all_misconceptions(owner_id: String = PLAYER) -> Array:
	var out := []
	var owned: Dictionary = _misconceptions.get(owner_id, {})
	for k in owned:
		if int(owned[k]) == Belief.HELD:
			out.append(k)
	return out


func all_beliefs(owner_id: String = PLAYER) -> Dictionary:
	return (_misconceptions.get(owner_id, {}) as Dictionary).duplicate()


# ─── Discovery flags (player awareness) ──────────────────────────────────────

func knows(flag: String) -> bool:
	return bool(_discovered.get(flag, false))


func discover(flag: String) -> bool:
	if bool(_discovered.get(flag, false)):
		return false
	_discovered[flag] = true
	discovered.emit(flag)
	return true


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"skills":        _skills.duplicate(true),
		"ceilings":      _ceilings.duplicate(true),
		"unlocked":      _unlocked.duplicate(true),
		"misconceptions":_misconceptions.duplicate(true),
		"belief_since":  _belief_since.duplicate(),
		"belief_source": _belief_source.duplicate(),
		"discovered":    _discovered.duplicate(),
		"mgmt_causes":   _mgmt_causes_banked.duplicate(),
		"bbl":           _bbl.duplicate(true),
	}


func load_save_data(data: Dictionary) -> void:
	_skills             = (data.get("skills", {}) as Dictionary).duplicate(true)
	_ceilings           = (data.get("ceilings", {}) as Dictionary).duplicate(true)
	_unlocked           = (data.get("unlocked", {}) as Dictionary).duplicate(true)
	_misconceptions     = (data.get("misconceptions", {}) as Dictionary).duplicate(true)
	_belief_since       = (data.get("belief_since", {}) as Dictionary).duplicate()
	_belief_source      = (data.get("belief_source", {}) as Dictionary).duplicate()
	_discovered         = (data.get("discovered", {}) as Dictionary).duplicate()
	_mgmt_causes_banked = (data.get("mgmt_causes", {}) as Dictionary).duplicate()
	_bbl                 = (data.get("bbl", {}) as Dictionary).duplicate(true)
	# Migrate old bool-valued beliefs to the three-state enum.
	for owner in _misconceptions:
		var owned: Dictionary = _misconceptions[owner]
		for k in owned.keys():
			if typeof(owned[k]) == TYPE_BOOL:
				owned[k] = Belief.HELD if owned[k] else Belief.NONE
				if int(owned[k]) == Belief.NONE:
					owned.erase(k)


## Drop everything a departed employee knew. Their skills leave with them —
## but the ALUMNI system snapshots them first (StaffRoster._spawn_alumnus).
func forget_owner(owner_id: String) -> void:
	_skills.erase(owner_id)
	_ceilings.erase(owner_id)
	_unlocked.erase(owner_id)
	_misconceptions.erase(owner_id)


## Everything an owner knows, as a plain dict — used for the alumni snapshot.
func snapshot(owner_id: String) -> Dictionary:
	return {
		"skills":   (_skills.get(owner_id, {}) as Dictionary).duplicate(),
		"ceilings": (_ceilings.get(owner_id, {}) as Dictionary).duplicate(),
		"unlocked": (_unlocked.get(owner_id, {}) as Dictionary).duplicate(),
	}
