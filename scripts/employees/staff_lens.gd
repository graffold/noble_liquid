# staff_lens.gd — Autoload "StaffLens".
#
# THE PERCEPTION LAYER. The staff screen NEVER reads Employee or Team directly —
# every field goes through StaffLens.read(). That rule has to hold from the
# first line of UI, because retrofitting it later means auditing every label in
# a 1,500-line file.
#
# The framing that makes progressive disclosure diegetic rather than a tutorial
# gate: this is not a database view, it is YOUR CHARACTER'S READ ON THEIR
# PEOPLE. At low Management it doesn't hide things — it shows you what you'd
# actually notice, which can be wrong.
#
# Three independent stages stack:
#   GATE       — is this field drawn at all? (Management threshold)
#   DISCOVERY  — has this specific fact been observed? (per-pair, per-person)
#   DISTORTION — given it's drawn, how wrong is it?
#
# ── Two rules that matter more than they look ────────────────────────────────
# 1. SEED ON (subject, field, day). Re-rolling per frame makes the readout
#    shimmer and the player instantly reads it as noise. Stable within a day.
# 2. BIAS THE SLIP OPTIMISTIC. A novice manager's error is always toward
#    "fine", never toward "worse than it is" — which produces exactly one
#    failure mode: being blindsided. A bad manager is never pleasantly
#    surprised.
extends Node

class Reading:
	var visible: bool = false
	var value = null            # what the player sees (distorted)
	var truth = null            # ground truth — postmortems and debug only
	var confidence: int = 0     # 0..3, drives hedging language
	var text: String = ""       # pre-formatted for display
	var accurate: bool = true   # false when distortion actually changed it

	func _init(p_visible: bool = false) -> void:
		visible = p_visible


enum Distort { NONE, BAND_BLUR, NUMERIC_NOISE, MISLABEL, SIGN_FLIP }

## field_id -> { gate, discovery, distort }
const FIELDS := {
	"name":            {"gate":  0, "discovery": "",                   "distort": Distort.NONE},
	"wage":            {"gate":  0, "discovery": "",                   "distort": Distort.NONE},
	"assignment":      {"gate":  0, "discovery": "",                   "distort": Distort.NONE},
	"mood_word":       {"gate":  0, "discovery": "first_mood_event",   "distort": Distort.BAND_BLUR},
	"fulfil_growth":   {"gate": 25, "discovery": "learned:growth",     "distort": Distort.BAND_BLUR},
	"fulfil_utilization":{"gate":25,"discovery": "learned:utilization","distort": Distort.BAND_BLUR},
	"fulfil_variety":  {"gate": 40, "discovery": "learned:variety",    "distort": Distort.BAND_BLUR},
	"fulfil_chemistry":{"gate": 40, "discovery": "learned:chemistry",  "distort": Distort.BAND_BLUR},
	"wants_line":      {"gate": 60, "discovery": "",                   "distort": Distort.NONE},
	"archetype":       {"gate": 30, "discovery": "",                   "distort": Distort.MISLABEL},
	"personality":     {"gate": 55, "discovery": "",                   "distort": Distort.NUMERIC_NOISE},
	"skill_current":   {"gate": 20, "discovery": "",                   "distort": Distort.NUMERIC_NOISE},
	"talent_cap":      {"gate": 70, "discovery": "",                   "distort": Distort.NUMERIC_NOISE},
	"chemistry_edge":  {"gate": 40, "discovery": "pair_observed",      "distort": Distort.SIGN_FLIP},
	"team_cohesion":   {"gate": 45, "discovery": "",                   "distort": Distort.BAND_BLUR},
	"handoff_friction":{"gate": 65, "discovery": "",                   "distort": Distort.NONE},
	"quality_band":    {"gate": 50, "discovery": "",                   "distort": Distort.NUMERIC_NOISE},
	"preview":         {"gate": 75, "discovery": "",                   "distort": Distort.NONE},
	"lead_effect":     {"gate": 35, "discovery": "",                   "distort": Distort.NONE},
}

## Shifts a pair must share before their chemistry can be read at all.
const PAIR_OBSERVE_SHIFTS: int = 6

## Archetype confusion — plausible NEIGHBOURS only. Misreading a Climber as an
## Old Hand is the mistake a real manager makes (both confident and competent,
## but one wants a promotion and one wants respect). Mistaking a Climber for a
## Hermit would just read as broken.
const CONFUSION := {
	Employee.Archetype.CLIMBER:     [Employee.Archetype.PRODIGY, Employee.Archetype.OLD_HAND],
	Employee.Archetype.PRODIGY:     [Employee.Archetype.CLIMBER, Employee.Archetype.FIREFIGHTER],
	Employee.Archetype.TECHNICIAN:  [Employee.Archetype.GRINDER, Employee.Archetype.HERMIT],
	Employee.Archetype.GRINDER:     [Employee.Archetype.TECHNICIAN],
	Employee.Archetype.HOST:        [Employee.Archetype.FIREFIGHTER],
	Employee.Archetype.FIREFIGHTER: [Employee.Archetype.HOST, Employee.Archetype.PRODIGY],
	Employee.Archetype.HERMIT:      [Employee.Archetype.TECHNICIAN],
	Employee.Archetype.OLD_HAND:    [Employee.Archetype.TECHNICIAN, Employee.Archetype.CLIMBER],
}

## Systematic bias, always in the same direction — this is what makes a
## misconception feel different from simply being unskilled.
const MISCONCEPTIONS := {
	"money_solves_morale":      "Raise projections inflated",
	"competition_is_healthy":   "Conflict reads as healthy rivalry",
	"a_players_self_teach":     "Talented staff read as growing when they aren't",
	"loyalty_is_earned_by_tenure": "Long-serving staff read as content",
}

const MOOD_BANDS := ["GIVING NOTICE", "slipping", "asking", "restless", "content"]
const COHESION_BANDS := ["BREAKING", "FRACTURING", "STRAINED", "STEADY", "TIGHT"]
const CHECK_BANDS := ["✖", "⚠", "✓"]


# ─── Plumbing ────────────────────────────────────────────────────────────────

func _roster():
	return get_node_or_null("/root/StaffRoster")


func _learning():
	return get_node_or_null("/root/LearningSystem")


func _mgmt() -> float:
	var ls = _learning()
	return ls.skill("management") if ls else 0.0


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0


func _knows(flag: String) -> bool:
	if flag == "":
		return true
	var ls = _learning()
	return ls.knows(flag) if ls else false


func _has_misconception(key: String) -> bool:
	var ls = _learning()
	return ls.has_misconception(key) if ls else false


## Deterministic per (subject, field, day). See the header — this is why the
## readout doesn't shimmer.
func _rng_for(subject_id: String, field_id: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s|%d" % [subject_id, field_id, _today()])
	return rng


## How many bands a reading may slip, and how precise numbers are.
func _slip_max() -> int:
	var m := _mgmt()
	if m >= 70.0: return 0
	if m >= 55.0: return 1
	if m >= 25.0: return 1
	return 2


func _confidence() -> int:
	var m := _mgmt()
	if m >= 70.0: return 3
	if m >= 55.0: return 2
	if m >= 25.0: return 1
	return 0


## Hedging language. The player learns to distrust "Seems" without ever being
## told to.
func hedge(phrase: String, confidence: int) -> String:
	match confidence:
		0: return "Seems %s." % phrase
		1: return "Looks like %s." % phrase
		_: return phrase


func _gate_ok(field_id: String) -> bool:
	var f: Dictionary = FIELDS.get(field_id, {})
	if f.is_empty():
		return false
	return _mgmt() >= float(f.get("gate", 0))


# ─── Distortion primitives ───────────────────────────────────────────────────

## Slip an index within a band array, biased toward the OPTIMISTIC end
## (higher index = better in every band array here).
func _band_blur(index: int, band_count: int, rng: RandomNumberGenerator) -> int:
	var slip := _slip_max()
	if slip <= 0:
		return index
	if rng.randf() > 0.55:
		return index
	var amount: int = rng.randi_range(1, slip)
	# 80% of the time the error is optimistic.
	if rng.randf() < 0.8:
		return clampi(index + amount, 0, band_count - 1)
	return clampi(index - amount, 0, band_count - 1)


## Don't show a precise lie — show a RANGE whose width IS the error bar.
func _numeric_range(value: float, rng: RandomNumberGenerator) -> Array:
	var m := _mgmt()
	var width: float
	if m >= 70.0:   width = 0.0
	elif m >= 45.0: width = 5.0
	elif m >= 20.0: width = 15.0
	else:           width = 25.0
	if width <= 0.0:
		return [value, value]
	var centre_off: float = rng.randf_range(-width * 0.35, width * 0.35)
	var lo: float = maxf(0.0, value + centre_off - width)
	var hi: float = minf(100.0, value + centre_off + width)
	return [lo, hi]


# ─── The single entry point ──────────────────────────────────────────────────

## `subject` is an employee id, a team id, or "" for global fields.
## `ctx` carries whatever a field needs (e.g. {"other": other_employee_id}).
func read(field_id: String, subject: String = "", ctx: Dictionary = {}) -> Reading:
	var f: Dictionary = FIELDS.get(field_id, {})
	if f.is_empty():
		return Reading.new(false)

	# ── Interview first, BEFORE the Management gate ──────────────────────────
	# A trait the candidate told you at the table bypasses both the gate and
	# the discovery requirement. You don't need Management 55 to have heard
	# someone say "I'd rather be told what to do" — and if the gate applied
	# here, a nine-slot interview would buy a novice manager nothing, when a
	# novice manager is exactly who most needs one. The interview is how weak
	# management compensates; that has to actually work.
	if _interview_established(field_id, subject, ctx):
		return _read_from_interview(field_id, subject, ctx)

	if not _gate_ok(field_id):
		return Reading.new(false)

	var disc := str(f.get("discovery", ""))
	if disc == "pair_observed":
		if not _pair_observed(subject, str(ctx.get("other", ""))):
			return Reading.new(false)
	elif not _knows(disc):
		return Reading.new(false)

	match field_id:
		"name", "wage", "assignment": return _read_plain(field_id, subject)
		"mood_word":                  return _read_mood(subject)
		"fulfil_growth", "fulfil_utilization", "fulfil_variety", "fulfil_chemistry":
			return _read_fulfil_part(field_id, subject)
		"wants_line":                 return _read_wants(subject)
		"archetype":                  return _read_archetype(subject)
		"personality":                return _read_personality(subject, str(ctx.get("axis", "drive")))
		"skill_current":              return _read_skill(subject, str(ctx.get("skill", "")), false)
		"talent_cap":                 return _read_skill(subject, str(ctx.get("skill", "")), true)
		"chemistry_edge":             return _read_chemistry(subject, str(ctx.get("other", "")))
		"team_cohesion":              return _read_cohesion(subject)
		"handoff_friction":           return _read_handoff(subject, str(ctx.get("other", "")))
		"quality_band":               return _read_quality_band(subject)
		"lead_effect":                return _read_lead_effect(subject)
		"preview":                    return Reading.new(true)
	return Reading.new(false)


func _hiring():
	return get_node_or_null("/root/HiringState")


## Which lens fields an interview can establish, and the trait each maps to.
const INTERVIEW_FIELDS := {
	"personality":   "",              # resolved from ctx.axis
	"archetype":     "archetype",
	"skill_current": "",              # resolved from ctx.skill → talent_<track>
	"talent_cap":    "",
}


## True when the player learned this specific thing at the interview table.
func _interview_established(field_id: String, subject: String, ctx: Dictionary) -> bool:
	var hs = _hiring()
	if hs == null or not INTERVIEW_FIELDS.has(field_id):
		return false
	var trait_id := _interview_trait_for(field_id, ctx)
	return trait_id != "" and hs.knows_from_interview(subject, trait_id)


func _interview_trait_for(field_id: String, ctx: Dictionary) -> String:
	match field_id:
		"personality":
			return str(ctx.get("axis", ""))
		"archetype":
			return "archetype"
		"skill_current", "talent_cap":
			var ls = _learning()
			var skill_id := str(ctx.get("skill", ""))
			if ls == null or skill_id == "":
				return ""
			return "talent_" + str(ls.track_of(skill_id))
	return ""


## Serve a reading straight from the interview record. The recorded BAND is the
## error bar — an L1 answer stays vague forever, an L3 read is precise.
func _read_from_interview(field_id: String, subject: String, ctx: Dictionary) -> Reading:
	var hs = _hiring()
	var trait_id := _interview_trait_for(field_id, ctx)
	var rec: Dictionary = hs.interview_record(subject)
	var entry: Dictionary = rec.get(trait_id, {})
	if entry.is_empty():
		return Reading.new(false)

	var value: float = float(entry.get("value", 0.0))
	var band: float = float(entry.get("band", 20.0))
	var out := Reading.new(true)
	out.value = value
	out.truth = value
	out.accurate = bool(entry.get("verified", false))
	out.confidence = 3 if band <= 4.0 else (2 if band <= 8.0 else 1)

	if field_id == "personality":
		var poles: Array = AXIS_POLES.get(trait_id, ["", ""])
		out.text = "%s ←→ %s" % [poles[0], poles[1]]
	elif band <= 4.0:
		out.text = "%d" % int(round(value))
	else:
		out.text = "%d–%d" % [int(maxf(0.0, value - band)), int(minf(100.0, value + band))]
	return out


func _emp(eid: String) -> Employee:
	var r = _roster()
	return r.get_employee(eid) if r else null


func _team(tid: String) -> Team:
	var r = _roster()
	return r.get_team(tid) if r else null


# ─── Field readers ───────────────────────────────────────────────────────────

func _read_plain(field_id: String, eid: String) -> Reading:
	var e := _emp(eid)
	if e == null:
		return Reading.new(false)
	var out := Reading.new(true)
	out.confidence = 3
	match field_id:
		"name":
			out.value = e.employee_name
			out.text = e.employee_name
		"wage":
			out.value = e.daily_wage
			out.text = "$%d/day" % int(e.daily_wage)
		"assignment":
			var names := []
			for sid in e.assigned_stations:
				names.append(StationDatabase.display_name_for(sid))
			out.value = names
			out.text = ", ".join(names) if not names.is_empty() else "unassigned"
	out.truth = out.value
	return out


func _read_mood(eid: String) -> Reading:
	var e := _emp(eid)
	if e == null:
		return Reading.new(false)
	var out := Reading.new(true)
	# Map Stage → band index (higher = better).
	var true_index: int = clampi(4 - e.stage(), 0, MOOD_BANDS.size() - 1)
	out.truth = MOOD_BANDS[true_index]

	# NOTICE is never softened — by then it's a person standing in front of you.
	var shown_index := true_index
	if e.stage() != Employee.Stage.NOTICE:
		shown_index = _band_blur(true_index, MOOD_BANDS.size(), _rng_for(eid, "mood_word"))
		if _has_misconception("loyalty_is_earned_by_tenure") \
				and e.days_employed(_today()) > 120:
			shown_index = MOOD_BANDS.size() - 1

	out.value = MOOD_BANDS[shown_index]
	out.confidence = _confidence()
	out.accurate = shown_index == true_index
	out.text = hedge(str(out.value), out.confidence)
	return out


func _read_fulfil_part(field_id: String, eid: String) -> Reading:
	var e := _emp(eid)
	if e == null:
		return Reading.new(false)
	var key := field_id.replace("fulfil_", "")
	var v: float = e.fulfil_part(key)
	var true_index: int = 0 if v < 0.4 else (1 if v < 0.7 else 2)
	var shown := true_index

	# Misconception: talented people are assumed to teach themselves.
	if key == "growth" and _has_misconception("a_players_self_teach") \
			and e.best_talent() > 75.0:
		shown = 2
	else:
		shown = _band_blur(true_index, CHECK_BANDS.size(), _rng_for(eid, field_id))

	var out := Reading.new(true)
	out.truth = CHECK_BANDS[true_index]
	out.value = CHECK_BANDS[shown]
	out.confidence = _confidence()
	out.accurate = shown == true_index
	out.text = "%s  %s" % [out.value, _fulfil_sentence(e, key, shown)]
	return out


func _fulfil_sentence(e: Employee, key: String, band: int) -> String:
	match key:
		"growth":
			if band == 2: return "Still learning."
			if band == 1: return "Growth has slowed."
			return "Capped — nothing left to learn here."
		"utilization":
			if band == 2: return "Working near their best."
			if band == 1: return "Underused."
			return "Wasted on this work."
		"variety":
			if band == 2: return "Good spread of work."
			if band == 1: return "Narrow rotation."
			return "Same tasks for weeks."
		"chemistry":
			if band == 2: return "Gets on with the team."
			if band == 1: return "Some friction."
			return "In conflict."
	return ""


func _read_wants(eid: String) -> Reading:
	var r = _roster()
	var e := _emp(eid)
	if r == null or e == null:
		return Reading.new(false)
	var want: Dictionary = r.primary_want(e)
	var out := Reading.new(true)
	out.truth = want
	out.value = want
	out.confidence = _confidence()
	out.text = str(want.get("text", ""))
	return out


func _read_archetype(eid: String) -> Reading:
	var e := _emp(eid)
	var r = _roster()
	if e == null or r == null:
		return Reading.new(false)
	# You need to have worked with someone before you can characterise them.
	var shifts := 0
	for v in e.station_days.values():
		shifts += int(v)
	if shifts < 10:
		return Reading.new(false)

	var shown: int = e.archetype
	var rng := _rng_for(eid, "archetype")
	if _mgmt() < 60.0 and rng.randf() < lerpf(0.5, 0.0, _mgmt() / 60.0):
		var options: Array = CONFUSION.get(e.archetype, [])
		if not options.is_empty():
			shown = int(options[rng.randi() % options.size()])

	var out := Reading.new(true)
	out.truth = Employee.archetype_label(e.archetype)
	out.value = Employee.archetype_label(shown)
	out.accurate = shown == e.archetype
	out.confidence = _confidence()
	out.text = str(out.value)
	return out


const AXIS_POLES := {
	"drive":       ["Steady", "Intense"],
	"ego":         ["Takes direction", "Headstrong"],
	"rigor":       ["Improvises", "Exacting"],
	"sociability": ["Solitary", "Sociable"],
	"reliability": ["Unreliable", "Dependable"],
	## Ambition is never shown on the staff screen's axis list — post-hire you
	## infer it from how fast someone sours. It IS readable at interview, which
	## is one of the few things the table tells you that the floor won't.
	"ambition":    ["Settled", "Driven"],
}


func _read_personality(eid: String, axis: String) -> Reading:
	var e := _emp(eid)
	if e == null or not AXIS_POLES.has(axis):
		return Reading.new(false)
	var truth: float = float(e.get(axis))
	var rng := _rng_for(eid, "personality_" + axis)
	var rng_range := _numeric_range(truth, rng)
	var shown: float = (float(rng_range[0]) + float(rng_range[1])) * 0.5

	var out := Reading.new(true)
	out.truth = truth
	out.value = shown
	out.confidence = _confidence()
	var poles: Array = AXIS_POLES[axis]
	out.text = "%s ←→ %s" % [poles[0], poles[1]]
	out.accurate = absf(shown - truth) < 6.0
	return out


func _read_skill(eid: String, skill_id: String, want_cap: bool) -> Reading:
	var e := _emp(eid)
	var ls = _learning()
	if e == null or ls == null or skill_id == "":
		return Reading.new(false)
	var truth: float = e.talent_cap(skill_id) if want_cap else ls.skill(skill_id, e.id)
	var rng := _rng_for(eid, ("talent_" if want_cap else "skill_") + skill_id)
	var band := _numeric_range(truth, rng)

	var out := Reading.new(true)
	out.truth = truth
	out.value = band
	out.confidence = _confidence()
	if absf(float(band[1]) - float(band[0])) < 0.5:
		out.text = "%d" % int(round(truth))
		out.accurate = true
	else:
		out.text = "%d–%d" % [int(band[0]), int(band[1])]
		out.accurate = false
	return out


func _pair_observed(a: String, b: String) -> bool:
	var r = _roster()
	if r == null or a == "" or b == "":
		return false
	var rel = r.relationship(a, b)
	if rel == null:
		return false
	return rel.discovered or rel.shifts_together >= PAIR_OBSERVE_SHIFTS


func _read_chemistry(a: String, b: String) -> Reading:
	var r = _roster()
	if r == null:
		return Reading.new(false)
	var rel = r.relationship(a, b)
	if rel == null:
		return Reading.new(false)

	var truth: float = rel.value
	var shown: float = truth

	# Open conflict is NEVER hidden or flipped — failing to notice a screaming
	# match would just be unfair.
	if not rel.is_open_conflict():
		var rng := _rng_for(a + b, "chemistry_edge")
		var flip_chance: float = clampf(lerpf(0.45, 0.0, _mgmt() / 70.0), 0.0, 1.0)
		if rng.randf() < flip_chance:
			shown = -truth * rng.randf_range(0.4, 0.9)
	# Misconception: friction reads as healthy rivalry.
	if _has_misconception("competition_is_healthy") and truth < 0.0:
		shown = absf(truth)

	var out := Reading.new(true)
	out.truth = truth
	out.value = shown
	out.confidence = _confidence()
	out.accurate = signf(shown) == signf(truth)
	if shown <= StaffRelationship.OPEN_CONFLICT:
		out.text = "open conflict"
	elif shown < -StaffRelationship.NOTABLE:
		out.text = "grates on"
	elif shown > StaffRelationship.NOTABLE:
		out.text = "works well with"
	else:
		out.text = "neutral"
	return out


func _read_cohesion(tid: String) -> Reading:
	var t := _team(tid)
	if t == null:
		return Reading.new(false)
	var true_index: int = clampi(4 - t.cohesion_state(), 0, COHESION_BANDS.size() - 1)
	var shown := true_index
	if t.cohesion_state() < Team.Cohesion.BREAKING:
		shown = _band_blur(true_index, COHESION_BANDS.size(), _rng_for(tid, "team_cohesion"))

	var out := Reading.new(true)
	out.truth = COHESION_BANDS[true_index]
	out.value = COHESION_BANDS[shown]
	out.confidence = _confidence()
	out.accurate = shown == true_index
	out.text = str(out.value)
	return out


func _read_handoff(a_tid: String, b_tid: String) -> Reading:
	var r = _roster()
	if r == null:
		return Reading.new(false)
	var f: float = r.handoff_friction(_team(a_tid), _team(b_tid))
	var out := Reading.new(true)
	out.truth = f
	out.value = f
	out.confidence = 3
	if f <= 0.05:
		out.text = ""
	else:
		out.text = "Handoff strained — work arrives late and disputed."
	return out


func _read_quality_band(tid: String) -> Reading:
	var r = _roster()
	var t := _team(tid)
	if r == null or t == null:
		return Reading.new(false)
	var band: Array = r.team_quality_band(t)
	var rng := _rng_for(tid, "quality_band")
	var lo := _numeric_range(float(band[0]), rng)
	var hi := _numeric_range(float(band[1]), rng)
	var out := Reading.new(true)
	out.truth = band
	out.value = [float(lo[0]), float(hi[1])]
	out.confidence = _confidence()
	out.text = "%d–%d" % [int(float(lo[0])), int(float(hi[1]))]
	return out


## Plain-language consequences of who is leading, not raw personality numbers.
## "Runs slow. Runs tight." beats "Drive 22, Rigor 88".
func _read_lead_effect(tid: String) -> Reading:
	var r = _roster()
	var t := _team(tid)
	if r == null or t == null or t.lead_id == "":
		return Reading.new(false)
	var lead = r.get_employee(t.lead_id)
	if lead == null:
		return Reading.new(false)

	var lines := []
	if lead.drive >= 65.0:
		lines.append("Runs FAST — pushes the tempo. Work moves; corners get cut. " + \
				"Crew get through more practice each day.")
	elif lead.drive <= 35.0:
		lines.append("Runs SLOW — nothing moves until they're certain. " + \
				"Crew get through less practice each day.")
	if lead.rigor >= 65.0:
		lines.append("Runs TIGHT — crew work to their tolerances. Consistent, but nobody " + \
				"is trusted to judge. What practice they do get sinks in better.")
	elif lead.rigor <= 35.0:
		lines.append("Runs LOOSE — improvises freely. Good in a crisis, erratic on routine. " + \
				"What practice they do get sinks in worse.")

	# Name the worst-fitting station they own — the concrete cost.
	var worst: String = r.worst_station_for_lead(lead, t)
	if worst != "":
		var st = StationDatabase.get_station(worst)
		if st:
			var rigor_dev: float = absf(lead.rigor - st.rigor_weight * 100.0)
			var drive_dev: float = absf(lead.drive - st.drive_weight * 100.0)
			if maxf(rigor_dev, drive_dev) > 40.0:
				lines.append("⚠ Badly matched to %s." % st.display_name)

	var out := Reading.new(true)
	out.value = lines
	out.truth = lines
	out.confidence = _confidence()
	out.text = "\n".join(lines)
	return out


# ─── Preview (the capstone) ──────────────────────────────────────────────────

## Nothing commits without showing the consequence first — but ONLY once the
## player has earned it. Early game you promote someone and find out over the
## next three weeks. That transition from "deciding blind" to "seeing three
## moves ahead" is a better representation of expertise than any stat bar.
func can_preview() -> bool:
	return _gate_ok("preview")


## Forecast a promotion without committing it.
func preview_promotion(tid: String, eid: String) -> Array:
	if not can_preview():
		return []
	var r = _roster()
	var t := _team(tid)
	var e := _emp(eid)
	if r == null or t == null or e == null:
		return []

	var lines := []
	var old_lead = r.get_employee(t.lead_id)

	lines.append({"good": true, "text": "%s: %s" % [e.employee_name,
		"conflict resolved, growth unblocked" if e.ego > 60.0 else "steps up"]})

	if old_lead != null and old_lead.id != eid:
		var risk: String = "likely to give notice" if old_lead.ego > 60.0 \
			else "will take it hard"
		lines.append({"good": false, "text": "%s: DEMOTED. %s, %s." %
			[old_lead.employee_name, Employee.tier_label(old_lead.tier), risk]})
		# Anyone loyal to the outgoing lead takes collateral damage.
		for cid in t.crew_ids:
			if cid == eid:
				continue
			var rel = r.relationship(old_lead.id, cid)
			if rel and rel.value > StaffRelationship.NOTABLE:
				var loyal = r.get_employee(cid)
				if loyal:
					lines.append({"good": false, "text":
						"%s was loyal to %s — expect fallout." %
						[loyal.employee_name, old_lead.employee_name]})

	var before: Array = r.team_quality_band(t)
	var fit: float = r._lead_fit(e, t)
	lines.append({"good": fit >= 0.6, "text": "Lead fit for this team: %d%%" % int(fit * 100.0)})
	lines.append({"good": true, "text": "Quality floor now: %d" % int(float(before[0]))})
	return lines


## Forecast moving someone to another team.
func preview_transfer(eid: String, to_tid: String) -> Array:
	if not can_preview():
		return []
	var r = _roster()
	var e := _emp(eid)
	if r == null or e == null:
		return []
	var lines := []
	# plain `=`: inference through an untyped get_node_or_null var fails here.
	var from_t = r.team_of(eid)
	var to_t := _team(to_tid)

	if from_t != null:
		lines.append({"good": true, "text": "%s cohesion: %s → likely improves" %
			[from_t.team_name, Team.cohesion_label(from_t.cohesion_state())]})
	if to_t != null:
		if not to_t.is_formed() and to_t.crew_ids.size() + 1 >= Team.MIN_CREW:
			lines.append({"good": true, "text": "%s becomes a real team." % to_t.team_name})
		for cid in to_t.member_ids():
			var rel = r.relationship(eid, cid)
			if rel and rel.is_notable():
				var other = r.get_employee(cid)
				if other:
					lines.append({"good": rel.value > 0.0, "text": "%s %s %s" %
						[e.employee_name,
						 "works well with" if rel.value > 0.0 else "clashes with",
						 other.employee_name]})
		if to_t.lead_id == "":
			lines.append({"good": false, "text":
				"No lead — quality floor stays low until you promote someone."})

	# Would the move fix what they actually want?
	var want: Dictionary = r.primary_want(e)
	if str(want.get("cause", "")) == "utilization":
		lines.append({"good": true, "text": "May address: %s" % str(want.get("text", ""))})
	return lines
