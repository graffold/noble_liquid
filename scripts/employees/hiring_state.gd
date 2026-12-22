# hiring_state.gd — Autoload "HiringState".
#
# Postings, applicants, interviews and the candidate bank.
#
# ── The shape of a hire ──────────────────────────────────────────────────────
#   post a job (title + site, costs money)
#     → wait out the site's lead time
#       → applicants arrive, rolled to fit the TITLE
#         → schedule an interview: which day, and how long
#           → on the day, spend slots on questions (1 hour each)
#             → hire, or keep on file for 6 months, or pass
#
# ── Where the cost is ────────────────────────────────────────────────────────
# Time, mostly. A 9-slot interview is most of a working day you cannot brew on,
# which is why the day you schedule it matters. That's the same currency the
# research system spends, deliberately — both learning systems trade hours.
extends Node

signal posting_created(posting_id: String)
signal applicants_arrived(posting_id: String, count: int)
signal interview_scheduled(posting_id: String, day: int)
signal candidate_hired(employee_id: String)
signal candidate_filed(name: String)
signal candidate_walked_out(posting_id: String, name: String)

## 6 months on the 28-day / 13-month calendar.
const FILE_DAYS: int = 168
## Interview lengths, in question slots.
const LENGTH_SHORT: int = 3
const LENGTH_MEDIUM: int = 6
const LENGTH_LONG: int = 9
## Real hours each slot burns off the scheduled day.
const HOURS_PER_SLOT: float = 1.0

class Posting:
	var id: String = ""
	var title_id: String = ""
	var site_id: String = ""
	var posted_day: int = 0
	var ready_day: int = 0
	var applicants: Array = []       # Array[Candidate]
	var interview_day: int = -1
	## Hour of the day the candidates turn up. This is the decision that
	## collides with the brew day.
	var interview_hour: int = 9
	var interview_slots: int = 0
	var closed: bool = false
	## True once they've arrived and are sitting in your taproom.
	var arrived: bool = false

	func is_ready(today: int) -> bool:
		return today >= ready_day

	func to_dict() -> Dictionary:
		var apps := []
		for c in applicants:
			apps.append((c as Candidate).to_dict())
		return {"id": id, "title_id": title_id, "site_id": site_id,
			"posted_day": posted_day, "ready_day": ready_day,
			"applicants": apps, "interview_day": interview_day,
			"interview_hour": interview_hour,
			"interview_slots": interview_slots, "closed": closed,
			"arrived": arrived}

	static func from_dict(d: Dictionary) -> Posting:
		var p = Posting.new()
		p.id = str(d.get("id", ""))
		p.title_id = str(d.get("title_id", ""))
		p.site_id = str(d.get("site_id", ""))
		p.posted_day = int(d.get("posted_day", 0))
		p.ready_day = int(d.get("ready_day", 0))
		p.interview_day = int(d.get("interview_day", -1))
		p.interview_hour = int(d.get("interview_hour", 9))
		p.interview_slots = int(d.get("interview_slots", 0))
		p.closed = bool(d.get("closed", false))
		p.arrived = bool(d.get("arrived", false))
		for cd in (d.get("applicants", []) as Array):
			p.applicants.append(Candidate.from_dict(cd))
		return p

var postings: Array = []          # Array[Posting]
## People you liked but had no opening for. They wait 6 months.
var on_file: Array = []           # Array[Candidate]
var _next_id: int = 1


func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("hour_changed"):
		tm.hour_changed.connect(_on_hour_changed)


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0


func _roster():
	return get_node_or_null("/root/StaffRoster")


func _management() -> float:
	var ls = get_node_or_null("/root/LearningSystem")
	return ls.skill("management") if ls else 0.0


# ─── Posting ─────────────────────────────────────────────────────────────────

func post_job(title_id: String, site_id: String) -> Dictionary:
	var title = JobBoardDatabase.get_title(title_id)
	var site = JobBoardDatabase.get_site(site_id)
	if title == null or site == null:
		return {"ok": false, "reason": "Unknown posting."}

	var em = get_node_or_null("/root/EconomyManager")
	if site.cost > 0.0 and em and em.has_method("spend_money"):
		if not em.spend_money(site.cost):
			return {"ok": false, "reason": "Not enough money."}

	var p := Posting.new()
	p.id = "post_%d" % _next_id
	_next_id += 1
	p.title_id = title_id
	p.site_id = site_id
	p.posted_day = _today()
	p.ready_day = p.posted_day + site.lead_days
	postings.append(p)
	posting_created.emit(p.id)
	return {"ok": true, "posting_id": p.id, "ready_day": p.ready_day}


func get_posting(pid: String) -> Posting:
	for p in postings:
		if (p as Posting).id == pid:
			return p
	return null


func open_postings() -> Array:
	var out := []
	for p in postings:
		if not (p as Posting).closed:
			out.append(p)
	return out


func close_posting(pid: String) -> void:
	var p := get_posting(pid)
	if p:
		p.closed = true


# ─── Daily tick ──────────────────────────────────────────────────────────────

func tick_day() -> void:
	var today := _today()
	for p in postings:
		var post: Posting = p
		if post.closed or not post.applicants.is_empty():
			continue
		if post.is_ready(today):
			_generate_applicants(post)
	# Candidates on file don't wait forever, and a rival can take them first.
	var kept := []
	for c in on_file:
		if not (c as Candidate).expired(today):
			kept.append(c)
	on_file = kept


func _generate_applicants(p: Posting) -> void:
	var roster = _roster()
	var title = JobBoardDatabase.get_title(p.title_id)
	var site = JobBoardDatabase.get_site(p.site_id)
	if roster == null or title == null or site == null:
		return

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var count: int = rng.randi_range(site.pool_min, site.pool_max)
	var allowed_tiers: Array = JobBoardDatabase.tiers_for_seniority(title.seniority)

	for i in count:
		# Archetype: the TITLE decides who's interested; the SITE decides how
		# experienced the room is. Neither makes people better — they filter.
		var arch: int = -1
		if not title.archetypes.is_empty() and rng.randf() < 0.75:
			arch = int(title.archetypes[rng.randi() % title.archetypes.size()])

		var person: Employee = roster.generate_candidate(arch, -1, title.tracks)
		if title.id == "bartender":
			person.role = Employee.Role.BARTENDER

		# Re-roll tier toward the site's readership, within what the title allows.
		if not site.tier_bias.is_empty():
			var want: int = int(site.tier_bias[rng.randi() % site.tier_bias.size()])
			if want in allowed_tiers:
				person.tier = want
		if not (person.tier in allowed_tiers):
			person.tier = int(allowed_tiers[rng.randi() % allowed_tiers.size()])

		var c := Candidate.create(person, p.id, p.site_id, _today(),
			site.verifies_claims)
		# The recruiter's product: claims arrive already checked.
		if site.verifies_claims:
			for track in person.talent:
				c.record_read("talent_" + str(track),
					float(person.talent[track]), 5.0, true)
		p.applicants.append(c)

	applicants_arrived.emit(p.id, p.applicants.size())


# ─── Interviews ──────────────────────────────────────────────────────────────

func schedule_interview(pid: String, day: int, hour: int, slots: int) -> Dictionary:
	var p := get_posting(pid)
	if p == null:
		return {"ok": false, "reason": "No such posting."}
	if p.applicants.is_empty():
		return {"ok": false, "reason": "Nobody has applied yet."}
	if day < _today():
		return {"ok": false, "reason": "That day has passed."}
	p.interview_day = day
	p.interview_hour = clampi(hour, 0, 23)
	p.interview_slots = clampi(slots, LENGTH_SHORT, LENGTH_LONG)
	p.arrived = false
	interview_scheduled.emit(pid, day)
	return {"ok": true}


## They've turned up and are waiting. Not the same as you being able to see
## them — see interview_blocked().
func can_interview_today(pid: String) -> bool:
	var p := get_posting(pid)
	if p == null or p.interview_day < 0:
		return false
	var tm = get_node_or_null("/root/TimeManager")
	var hour: int = int(tm.hour) if tm else 12
	if _today() > p.interview_day:
		return true
	return _today() == p.interview_day and hour >= p.interview_hour


## Why you can't start right now — "", or the reason they're still waiting.
## LOCKED work blocks; TETHERED work does not (you can talk to someone through
## a boil), it just costs you attention.
func interview_blocked(pid: String) -> String:
	var avail: Dictionary = PlayerAvailability.current(get_tree())
	if int(avail.get("state", 0)) == PlayerAvailability.State.LOCKED:
		return str(avail.get("reason", "You're busy."))
	return ""


## How much your attention is worth right now. Half-listening through a boil
## gives you a vaguer read than sitting down properly.
func attention_penalty() -> float:
	var avail: Dictionary = PlayerAvailability.current(get_tree())
	if int(avail.get("state", 0)) == PlayerAvailability.State.TETHERED:
		return 1.5
	return 1.0


# ─── The waiting room ────────────────────────────────────────────────────────

## Hooked to TimeManager.hour_changed. Candidates who turned up while your
## hands were full sit and wait — and the impatient ones stop waiting.
func _on_hour_changed(_hour: int) -> void:
	var today := _today()
	var tm = get_node_or_null("/root/TimeManager")
	var hour: int = int(tm.hour) if tm else 12

	for p in postings:
		var post: Posting = p
		if post.closed or post.interview_day < 0 or post.applicants.is_empty():
			continue
		if today != post.interview_day or hour < post.interview_hour:
			continue
		post.arrived = true

		# Only LOCKED work makes them wait. During a boil you can step out.
		var avail: Dictionary = PlayerAvailability.current(get_tree())
		if int(avail.get("state", 0)) != PlayerAvailability.State.LOCKED:
			continue

		var still_here := []
		for c in post.applicants:
			var cand: Candidate = c
			cand.waited_hours += 1.0
			if cand.is_out_of_patience():
				cand.walked_out = true
				candidate_walked_out.emit(post.id, cand.person.employee_name)
			else:
				still_here.append(cand)
		post.applicants = still_here


## Everyone currently sitting in the taproom waiting on you, across all
## postings — what the HUD would show.
func waiting_now() -> Array:
	var out := []
	var today := _today()
	var tm = get_node_or_null("/root/TimeManager")
	var hour: int = int(tm.hour) if tm else 12
	for p in postings:
		var post: Posting = p
		if post.closed or post.interview_day != today or hour < post.interview_hour:
			continue
		for c in post.applicants:
			out.append({"posting_id": post.id, "candidate": c})
	return out


## Ask one question. Costs a slot and an hour of the day.
##
## Returns { ok, reads: Array[{trait, text, note}], whiffed: bool }.
func ask(pid: String, candidate_index: int, probe: int, level: int) -> Dictionary:
	var p := get_posting(pid)
	if p == null or candidate_index < 0 or candidate_index >= p.applicants.size():
		return {"ok": false, "reason": "No such candidate."}
	var c: Candidate = p.applicants[candidate_index]

	var blocked := interview_blocked(pid)
	if blocked != "":
		return {"ok": false, "reason": blocked + " They're still waiting."}
	if c.slots_used >= p.interview_slots:
		return {"ok": false, "reason": "You're out of time with them."}
	if level > InterviewDatabase.max_level_for(_management()):
		return {"ok": false, "reason": InterviewDatabase.level_locked_reason(level)}
	if c.highest_level_asked(probe) >= level:
		return {"ok": false, "reason": "You've already covered that ground."}

	var q = InterviewDatabase.get_question(probe, level)
	if q == null:
		return {"ok": false, "reason": "No such question."}

	c.slots_used += 1
	c.asked[probe] = level
	c.interviewed = true
	_advance_clock(HOURS_PER_SLOT)

	var rng := RandomNumberGenerator.new()
	rng.randomize()

	# An open-ended question often gets you nothing. That's the point of it.
	if level == 1 and rng.randf() > InterviewDatabase.L1_HIT_CHANCE:
		return {"ok": true, "reads": [], "whiffed": true,
			"question": q.text, "note": "They talk around it. You learn nothing."}

	# Talking to someone through a boil works — you're just half-listening,
	# so every read comes out vaguer than it would across a quiet table.
	var band: float = InterviewDatabase.band_for(level) * attention_penalty()
	var reads := []
	for trait_id in q.reads:
		var r: Dictionary = _resolve_read(c, str(trait_id), band, rng)
		if not r.is_empty():
			reads.append(r)

	var distracted: bool = attention_penalty() > 1.0
	return {"ok": true, "reads": reads, "whiffed": false,
		"question": q.text, "note": q.note, "distracted": distracted}


## Turn one question's `reads` entry into a recorded fact about the candidate.
func _resolve_read(c: Candidate, trait_id: String, band: float,
		rng: RandomNumberGenerator) -> Dictionary:
	# ── Experience: what they SAY. May be inflated.
	if trait_id == "experience_claim":
		var track: String = c.headline_track()
		var claimed: float = float(c.claimed_talent.get(track, 0.0))
		c.record_read("talent_" + track, claimed, band, false)
		return {"trait": "talent_" + track,
			"text": "Claims %s work at about %d." % [track, int(claimed)],
			"verified": false}

	# ── Experience: what they can actually DO. A test, not a question — the
	# only thing in an interview that catches an inflated CV.
	if trait_id == "experience_real":
		var track: String = c.headline_track()
		var real: float = float(c.person.talent.get(track, 0.0))
		c.record_read("talent_" + track, real, 3.0, true)
		var gap: float = c.inflation_on(track)
		var text := "Walks it through cleanly. Real %s ability: %d." % [track, int(real)]
		if gap >= 12.0:
			text = "They fumble it. Real %s ability: %d — well short of the CV." % \
				[track, int(real)]
		elif gap >= 5.0:
			text = "Mostly solid, a few gaps. Real %s ability: %d." % [track, int(real)]
		return {"trait": "talent_" + track, "text": text, "verified": true}

	# ── Personality: honest answers. The read's PRECISION is what varies.
	if not (trait_id in ["drive", "ego", "rigor", "sociability", "ambition", "reliability"]):
		return {}
	var truth: float = float(c.person.get(trait_id))
	# Honest answer, imprecise hearing: the recorded value sits within the band.
	var heard: float = clampf(truth + rng.randf_range(-band * 0.5, band * 0.5), 0.0, 100.0)
	c.record_read(trait_id, heard, band, band <= InterviewDatabase.L3_BAND)
	return {"trait": trait_id,
		"text": "%s: %s" % [_trait_label(trait_id), c.read_text(trait_id)],
		"verified": false}


static func _trait_label(trait_id: String) -> String:
	match trait_id:
		"drive":       return "Pace"
		"ego":         return "Direction"
		"rigor":       return "Method"
		"sociability": return "Team"
		"ambition":    return "Ambition"
		"reliability": return "Work ethic"
	return trait_id


func _advance_clock(hours: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	if "minute_of_day" in tm:
		tm.minute_of_day = minf(tm.minute_of_day + hours * 60.0, 24.0 * 60.0 - 1.0)
	if "hour" in tm:
		tm.hour = clampi(tm.hour + int(hours), 0, 23)


# ─── Outcomes ────────────────────────────────────────────────────────────────

## Hire them. Everything the interview established travels with them — see
## StaffLens._interview_known(), which is what stops a well-run interview being
## forgotten the moment they walk through the door.
func hire(pid: String, candidate_index: int) -> Dictionary:
	var p := get_posting(pid)
	var roster = _roster()
	if p == null or roster == null or candidate_index >= p.applicants.size():
		return {"ok": false, "reason": "No such candidate."}
	var c: Candidate = p.applicants[candidate_index]
	if not roster.hire(c.person):
		return {"ok": false, "reason": "You're at your staff limit."}
	_interview_records[c.person.id] = c.known.duplicate(true)
	p.applicants.remove_at(candidate_index)
	candidate_hired.emit(c.person.id)
	return {"ok": true, "employee_id": c.person.id}


func hire_from_file(file_index: int) -> Dictionary:
	var roster = _roster()
	if roster == null or file_index < 0 or file_index >= on_file.size():
		return {"ok": false, "reason": "No such candidate."}
	var c: Candidate = on_file[file_index]
	if not roster.hire(c.person):
		return {"ok": false, "reason": "You're at your staff limit."}
	_interview_records[c.person.id] = c.known.duplicate(true)
	on_file.remove_at(file_index)
	candidate_hired.emit(c.person.id)
	return {"ok": true, "employee_id": c.person.id}


## Keep them for later. Everything you learned is kept too, so a filed
## candidate you interviewed properly is worth more than a fresh applicant.
func keep_on_file(pid: String, candidate_index: int) -> bool:
	var p := get_posting(pid)
	if p == null or candidate_index >= p.applicants.size():
		return false
	var c: Candidate = p.applicants[candidate_index]
	c.on_file_until = _today() + FILE_DAYS
	on_file.append(c)
	p.applicants.remove_at(candidate_index)
	candidate_filed.emit(c.person.employee_name)
	return true


func pass_on(pid: String, candidate_index: int) -> void:
	var p := get_posting(pid)
	if p and candidate_index < p.applicants.size():
		p.applicants.remove_at(candidate_index)


# ─── Interview records (read by StaffLens after hire) ────────────────────────

var _interview_records: Dictionary = {}   # employee_id -> known dict


func interview_record(employee_id: String) -> Dictionary:
	return (_interview_records.get(employee_id, {}) as Dictionary)


func knows_from_interview(employee_id: String, trait_id: String) -> bool:
	return interview_record(employee_id).has(trait_id)


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	var posts := []
	for p in postings:
		posts.append((p as Posting).to_dict())
	var filed := []
	for c in on_file:
		filed.append((c as Candidate).to_dict())
	return {"postings": posts, "on_file": filed, "next_id": _next_id,
		"interview_records": _interview_records.duplicate(true)}


func load_save_data(data: Dictionary) -> void:
	postings.clear()
	on_file.clear()
	for pd in (data.get("postings", []) as Array):
		postings.append(Posting.from_dict(pd))
	for cd in (data.get("on_file", []) as Array):
		on_file.append(Candidate.from_dict(cd))
	_next_id = int(data.get("next_id", 1))
	_interview_records = (data.get("interview_records", {}) as Dictionary).duplicate(true)
