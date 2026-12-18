# candidate.gd
# One applicant. Wraps an Employee (already rolled by StaffRoster) with
# everything that only exists BEFORE they're hired: what they claim, what
# you've actually learned about them, and how long they'll wait.
#
# ── What they lie about ──────────────────────────────────────────────────────
# Personality answers are honest — people know how they like to work and will
# tell you. EXPERIENCE is where they oversell, scaled by ego and ambition: a
# deferential Grinder reports their track record accurately, a Climber adds
# twenty points to it. The L3 experience question is a skills test rather than
# a question, which is the only thing in an interview that catches it (the
# recruiter checks claims for you, which is what you're paying for).
class_name Candidate

## Inflation a maximally self-promoting candidate applies to their own record.
const MAX_INFLATION: float = 25.0

var person: Employee = null
## track -> what they SAY they can do. Diverges from person.talent upward.
var claimed_talent: Dictionary = {}
## trait id -> { value: float, band: float, verified: bool }
## `band` is the half-width of the read: an L1 answer gives you ±22, an L3 ±3.
var known: Dictionary = {}
var interviewed: bool = false
var slots_used: int = 0
## Probes already asked — you can't learn the same thing twice.
var asked: Dictionary = {}      # probe:int -> highest level asked
var from_posting: String = ""
var from_site: String = ""
## Day this candidate leaves the bank. 6 months = 168 days on the 28-day,
## 13-month calendar.
var on_file_until: int = -1
var applied_on_day: int = 0

## Hours they've already spent sitting in your taproom waiting for you.
var waited_hours: float = 0.0
var walked_out: bool = false


## How long they'll wait before leaving.
##
## The tension this creates is the point: DEPENDABLE people wait, and people
## with OPTIONS don't. A Grinder will sit there for most of a morning; a
## Climber gives you about half an hour. So booking an interview carelessly
## doesn't cost you a random candidate — it costs you exactly the one you
## most wanted, and leaves you the one who had nowhere else to be.
func patience_hours() -> float:
	if person == null:
		return 1.0
	var h: float = 1.0
	h += (person.reliability / 100.0) * 1.5    # dependable people turn up and wait
	h -= (person.ego / 100.0) * 1.0            # headstrong people don't queue
	h -= (person.ambition / 100.0) * 0.8       # nor do people with other offers
	match person.tier:
		Employee.Tier.CASUAL:     h += 0.8
		Employee.Tier.APPRENTICE: h += 0.4
		Employee.Tier.SPECIALIST: h -= 0.3
		Employee.Tier.VETERAN:    h -= 0.5     # they know what they're worth
	return clampf(h, 0.25, 3.0)


## How close they are to walking, 0..1. Drives the waiting-room readout.
func patience_spent() -> float:
	var p := patience_hours()
	return clampf(waited_hours / p, 0.0, 1.0) if p > 0.0 else 1.0


func is_out_of_patience() -> bool:
	return waited_hours >= patience_hours()


static func create(person_in: Employee, posting_id: String, site_id: String,
		day: int, claims_verified: bool = false) -> Candidate:
	var c := Candidate.new()
	c.person = person_in
	c.from_posting = posting_id
	c.from_site = site_id
	c.applied_on_day = day
	c._roll_claims(claims_verified)
	return c


## Build the CV. Self-promotion scales with ego and ambition — the people most
## likely to oversell are exactly the ones most likely to be a handful.
func _roll_claims(verified: bool) -> void:
	claimed_talent.clear()
	if person == null:
		return
	var puff: float = 0.0
	if not verified:
		puff = ((person.ego / 100.0) * 0.5 + (person.ambition / 100.0) * 0.5) \
			* MAX_INFLATION
	for track in person.talent:
		claimed_talent[track] = minf(100.0, float(person.talent[track]) + puff)


## How far this candidate's CV overstates a track. 0 for a recruiter's
## pre-checked candidate, or for someone honest.
func inflation_on(track: String) -> float:
	if person == null:
		return 0.0
	return maxf(0.0, float(claimed_talent.get(track, 0.0))
		- float(person.talent.get(track, 0.0)))


## Their strongest CLAIMED track — what the CV leads with.
func headline_track() -> String:
	var best := ""
	var best_v := -1.0
	for track in claimed_talent:
		if float(claimed_talent[track]) > best_v:
			best_v = float(claimed_talent[track])
			best = str(track)
	return best


# ─── What you've learned ─────────────────────────────────────────────────────

func has_read(trait_id: String) -> bool:
	return known.has(trait_id)


func read_value(trait_id: String) -> float:
	var r: Dictionary = known.get(trait_id, {})
	return float(r.get("value", 0.0))


func read_band(trait_id: String) -> float:
	var r: Dictionary = known.get(trait_id, {})
	return float(r.get("band", 100.0))


## Record a read. A better (narrower) read always replaces a worse one, so
## re-asking at a higher level upgrades what you know.
func record_read(trait_id: String, value: float, band: float, verified: bool = false) -> void:
	if known.has(trait_id) and read_band(trait_id) <= band:
		return
	known[trait_id] = {"value": value, "band": band, "verified": verified}


## Display form of a read — the band IS the error bar, so show a range rather
## than a precise number the player would over-trust.
func read_text(trait_id: String) -> String:
	if not has_read(trait_id):
		return "—"
	var v: float = read_value(trait_id)
	var b: float = read_band(trait_id)
	if b <= 4.0:
		return "%d" % int(round(v))
	return "%d–%d" % [int(maxf(0.0, v - b)), int(minf(100.0, v + b))]


func highest_level_asked(probe: int) -> int:
	return int(asked.get(probe, 0))


func expired(today: int) -> bool:
	return on_file_until >= 0 and today > on_file_until


func days_left_on_file(today: int) -> int:
	if on_file_until < 0:
		return -1
	return maxi(0, on_file_until - today)


# ─── Serialisation ───────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	return {
		"person": person.to_dict() if person else {},
		"claimed_talent": claimed_talent.duplicate(),
		"known": known.duplicate(true),
		"interviewed": interviewed,
		"slots_used": slots_used,
		"asked": asked.duplicate(),
		"from_posting": from_posting,
		"from_site": from_site,
		"on_file_until": on_file_until,
		"applied_on_day": applied_on_day,
		"waited_hours": waited_hours,
		"walked_out": walked_out,
	}


static func from_dict(d: Dictionary) -> Candidate:
	var c := Candidate.new()
	c.person         = Employee.from_dict(d.get("person", {}))
	c.claimed_talent = (d.get("claimed_talent", {}) as Dictionary).duplicate()
	c.known          = (d.get("known", {}) as Dictionary).duplicate(true)
	c.interviewed    = bool(d.get("interviewed", false))
	c.slots_used     = int(d.get("slots_used", 0))
	c.asked          = (d.get("asked", {}) as Dictionary).duplicate()
	c.from_posting   = str(d.get("from_posting", ""))
	c.from_site      = str(d.get("from_site", ""))
	c.on_file_until  = int(d.get("on_file_until", -1))
	c.applied_on_day = int(d.get("applied_on_day", 0))
	c.waited_hours   = float(d.get("waited_hours", 0.0))
	c.walked_out     = bool(d.get("walked_out", false))
	return c
