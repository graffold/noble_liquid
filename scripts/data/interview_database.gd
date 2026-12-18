# interview_database.gd
# The INTERVIEW QUESTION LIBRARY — seven probes, three levels each.
#
# ── The level rule ───────────────────────────────────────────────────────────
#   L1  open-ended. Often returns nothing, and when it lands the read is a wide
#       band. Always available.
#   L2  targeted. One clean read on the probe's trait.       Management 30+
#   L3  situational. The target trait AND an adjacent one.   Management 60+
#
# Levels are gated by MANAGEMENT, not by interview length. If they weren't, L3
# (two reads per slot) would be strictly better than L2 and nobody would ever
# ask anything else. Gating this way means a novice with a 9-slot interview
# still learns less than an expert with a 3-slot one — the same skill that
# opens the staff screen opens your interview repertoire.
#
# ── What candidates lie about ────────────────────────────────────────────────
# PERSONALITY answers are honest. People know how they like to work and will
# tell you. EXPERIENCE is where they oversell — and the L3 experience question
# is a skills test rather than a question, which is what catches it.
class_name InterviewDatabase

## What a question reads. These map 1:1 onto Employee fields.
enum Probe { PACE, DIRECTION, METHOD, TEAM, AMBITION, ETHIC, EXPERIENCE }

const MGMT_FOR_L2: float = 30.0
const MGMT_FOR_L3: float = 60.0

## Chance an L1 question returns anything useful at all.
const L1_HIT_CHANCE: float = 0.5
## Half-width of the band an L1 read gives you, in trait points.
const L1_BAND: float = 22.0
const L2_BAND: float = 6.0
const L3_BAND: float = 3.0

class Question:
	var probe: int = Probe.PACE
	var level: int = 1
	var text: String = ""
	## Employee field(s) this returns. L3 returns two.
	var reads: Array = []
	## Flavour shown when the answer lands.
	var note: String = ""

static var _questions: Array = []


static func _q(probe: int, level: int, text: String, reads: Array,
		note: String = "") -> Question:
	var q = Question.new()
	q.probe = probe
	q.level = level
	q.text  = text
	q.reads = reads
	q.note  = note
	return q


static func _build() -> void:
	_questions = [

	# ═══ PACE → drive ════════════════════════════════════════════════════════
	_q(Probe.PACE, 1, "Tell me about a normal shift for you.",
		["drive"], "They ramble a bit. You get a rough sense of their tempo."),
	_q(Probe.PACE, 2, "Would you rather finish early, or finish certain?",
		["drive"], "Straight answer, straight read."),
	_q(Probe.PACE, 3, "The kettle's ready and the mash tun still isn't drained. What do you actually do?",
		["drive", "rigor"],
		"How they answer tells you as much about their standards as their speed."),

	# ═══ DIRECTION → ego ═════════════════════════════════════════════════════
	_q(Probe.DIRECTION, 1, "How did you get on with your last manager?",
		["ego"],
		"Vague — though a headstrong one badmouthing them IS the answer."),
	_q(Probe.DIRECTION, 2, "Would you rather be told what to do, or decide it yourself?",
		["ego"], "Nobody lies about this one. They just tell you."),
	_q(Probe.DIRECTION, 3, "You're certain the lead's call is wrong. Walk me through what you do.",
		["ego", "sociability"],
		"Whether they go around the lead or to them is the whole answer."),

	# ═══ METHOD → rigor ══════════════════════════════════════════════════════
	_q(Probe.METHOD, 1, "What part of the work do you actually enjoy?",
		["rigor"], "Pleasant, and only half an answer."),
	_q(Probe.METHOD, 2, "Recipe says 152°F. You're sitting at 154. What now?",
		["rigor"], "Either it bothers them or it doesn't."),
	_q(Probe.METHOD, 3, "Tell me about a time something went wrong mid-brew.",
		["rigor", "drive"],
		"This is how you spot someone who comes alive in a crisis — and is bored the rest of the time."),

	# ═══ TEAM → sociability ══════════════════════════════════════════════════
	_q(Probe.TEAM, 1, "What was the crew like at your last place?",
		["sociability"], "Mostly small talk. Sometimes something slips out."),
	_q(Probe.TEAM, 2, "Do you work better on your own, or with someone alongside you?",
		["sociability"], "Clear answer."),
	_q(Probe.TEAM, 3, "Someone on your shift isn't pulling their weight. What happens?",
		["sociability", "ego"],
		"Predicts how they'll sit in a team before you've put them in one."),

	# ═══ AMBITION → ambition ═════════════════════════════════════════════════
	_q(Probe.AMBITION, 1, "Why this job?",
		["ambition"], "You get the rehearsed answer."),
	_q(Probe.AMBITION, 2, "Where do you want to be in three years?",
		["ambition"], "Straight read on how much room they'll need."),
	_q(Probe.AMBITION, 3, "If you were doing this exact job in three years — how would you feel about that?",
		["ambition", "ego"],
		"The single most useful question you can ask. Watch their face."),

	# ═══ ETHIC → reliability ═════════════════════════════════════════════════
	_q(Probe.ETHIC, 1, "What are you looking for in a job?",
		["reliability"], "Broad. You might get something."),
	_q(Probe.ETHIC, 2, "How do you feel about a 5am start on a brew day?",
		["reliability"], "Their face answers before they do."),
	_q(Probe.ETHIC, 3, "Tell me about the worst shift you've worked, and what you did about it.",
		["reliability", "drive"],
		"Whether they stayed or went home is the part that matters."),

	# ═══ EXPERIENCE → talent (the one they'll oversell) ══════════════════════
	_q(Probe.EXPERIENCE, 1, "Have you worked in a brewery before?",
		["experience_claim"], "You get a yes and a job title."),
	_q(Probe.EXPERIENCE, 2, "What did you actually do, day to day?",
		["experience_claim"], "A fuller account. Still their account."),
	_q(Probe.EXPERIENCE, 3, "Take me through a lauter, start to finish.",
		["experience_real"],
		"Not a question — a test. What they KNOW, not what they say."),
	]


static func all_questions() -> Array:
	if _questions.is_empty():
		_build()
	return _questions


static func questions_for(probe: int) -> Array:
	var out := []
	for q in all_questions():
		if q.probe == probe:
			out.append(q)
	return out


static func get_question(probe: int, level: int) -> Question:
	for q in all_questions():
		if q.probe == probe and q.level == level:
			return q
	return null


static func probe_label(p: int) -> String:
	match p:
		Probe.PACE:       return "Pace"
		Probe.DIRECTION:  return "Direction"
		Probe.METHOD:     return "Method"
		Probe.TEAM:       return "Team"
		Probe.AMBITION:   return "Ambition"
		Probe.ETHIC:      return "Work ethic"
		Probe.EXPERIENCE: return "Experience"
	return "—"


static func probe_blurb(p: int) -> String:
	match p:
		Probe.PACE:       return "How fast they run, and whether they'll fit the tempo you keep."
		Probe.DIRECTION:  return "Whether they take direction or want to give it."
		Probe.METHOD:     return "Exacting or improvising."
		Probe.TEAM:       return "How they'll sit alongside the people you already have."
		Probe.AMBITION:   return "How much room they'll need before they get restless."
		Probe.ETHIC:      return "Whether they turn up and do it properly every time."
		Probe.EXPERIENCE: return "What they've actually done — and whether that's true."
	return ""


static func all_probes() -> Array:
	return [Probe.PACE, Probe.DIRECTION, Probe.METHOD, Probe.TEAM,
			Probe.AMBITION, Probe.ETHIC, Probe.EXPERIENCE]


## Highest question level the player's Management skill unlocks.
static func max_level_for(management: float) -> int:
	if management >= MGMT_FOR_L3: return 3
	if management >= MGMT_FOR_L2: return 2
	return 1


static func level_locked_reason(level: int) -> String:
	match level:
		2: return "Needs Management %d" % int(MGMT_FOR_L2)
		3: return "Needs Management %d" % int(MGMT_FOR_L3)
	return ""


## Read precision for a level, as a half-width band in trait points.
static func band_for(level: int) -> float:
	match level:
		2: return L2_BAND
		3: return L3_BAND
	return L1_BAND
