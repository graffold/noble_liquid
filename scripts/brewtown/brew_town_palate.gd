# brew_town_palate.gd — static helper. Knowledge-gates what the player can READ
# when scouting/tasting a beer in a given competition category.
#
# Your read is only as good as what you actually know about the style. Confidence
# is built from three real sources:
#   1. LEARNED       — LearnedStyles.is_learned() (you know the style exists / its shape)
#   2. PALATE SKILL  — LearningSystem.skill("palate") (how trained your senses are;
#                      the skill's ceiling encodes HOW you learned: practice 60 /
#                      research 80 / mentor 100)
#   3. HANDS-ON      — BrewLog batches of the style with feedback (the only source
#                      that VERIFIES your read against a real result)
#
# Low confidence hides the to-style axis (you taste it's good, can't say if it's
# correct); high confidence reveals the precise number + specific flaws.
class_name BrewTownPalate

const T_UNFAMILIAR := 0.30
const T_PASSING    := 0.60
const T_VERSED     := 0.85
## Flaws an UNRELIABLE palate imagines that aren't real — "expose" one and you're
## bluffing without knowing it (and may get debunked).
const PHANTOM_FLAWS := ["seems a touch off-style to you", "reads thin to your unsure palate", "you think the balance's off"]


static func _al(n: String):
	var loop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null(n)
	return null


## Completed BrewLog batches of a style that carry a quality score (verified feedback).
static func style_batches(game_style: String) -> int:
	var log = _al("BrewLog")
	if log == null or not log.has_method("get_completed"):
		return 0
	var n := 0
	for b in log.get_completed():
		if str(b.get("style", "")) == game_style and float(b.get("beer_quality", 0.0)) > 0.0:
			n += 1
	return n


static func palate01() -> float:
	var ls = _al("LearningSystem")
	if ls == null or not ls.has_method("skill"):
		return 0.0
	return clampf(float(ls.skill("palate")) / 100.0, 0.0, 1.0)


static func is_learned(game_style: String) -> bool:
	var lst = _al("LearnedStyles")
	return lst != null and lst.has_method("is_learned") and lst.is_learned(game_style)


## 0..1 read-confidence for a competition category (mapped to its game style).
static func confidence(category: String) -> float:
	var gs := BrewTownTasting.style_for_category(category)
	var c := 0.0
	if is_learned(gs):
		c += 0.15
	c += palate01() * 0.45
	var b := style_batches(gs)
	c += clampf(float(min(b, 3)) / 3.0, 0.0, 1.0) * 0.40
	return clampf(c, 0.0, 1.0)


## Gate a true read (to_style/taste/diagnostics) through the player's knowledge.
## Returns { confidence, tier, known(bool), to_style_est, band, low, high, taste,
##           diagnostics(revealed subset), verified(bool), batches, source }.
static func read(category: String, to_style: float, taste: float, diagnostics: Array, seed_key: String = "") -> Dictionary:
	var c := confidence(category)
	var gs := BrewTownTasting.style_for_category(category)
	var batches := style_batches(gs)
	var verified := batches > 0
	var band := int(round((1.0 - c) * 40.0))
	if c >= T_VERSED:
		band = min(band, 3)
	# Unverified knowledge isn't just fuzzy — it's CONFIDENTLY WRONG. Apply a stable
	# per-beer bias (deterministic, so it doesn't flicker on refresh) that shifts your
	# best-guess CENTER off the truth, so face-off calls made on it can be flat wrong.
	# It shrinks as you learn and vanishes once you've brewed the style (ground truth).
	var est := to_style
	var biased := false
	if not verified and c < T_VERSED:
		var key: String = seed_key if seed_key != "" else (category + str(int(round(to_style))))
		var dir := 1.0 if (absi(hash(key)) % 2 == 0) else -1.0
		var mag := (1.0 - c) * 18.0
		if mag >= 2.0:
			est = clampf(to_style + dir * mag, 0.0, 100.0)
			biased = true
	var diag_shown: Array = []
	if c >= T_PASSING:
		diag_shown = diagnostics.duplicate()        # sharp: all specific flaws
	elif c >= T_UNFAMILIAR and not diagnostics.is_empty():
		diag_shown = [diagnostics[0]]               # passing: one vague hint
	elif c >= T_UNFAMILIAR and not verified and diagnostics.is_empty():
		# a shaky palate may imagine a flaw where there is none — the "get fooled" trap
		if absi(hash(seed_key + "|phantom")) % 100 < int((1.0 - c) * 45.0):
			diag_shown = [PHANTOM_FLAWS[absi(hash(seed_key)) % PHANTOM_FLAWS.size()]]
	return {
		"confidence": c,
		"tier": tier_label(c),
		"known": c >= T_UNFAMILIAR,
		"to_style_est": est,
		"true_to_style": to_style,
		"band": band,
		"low": clampf(est - band, 0.0, 100.0),
		"high": clampf(est + band, 0.0, 100.0),
		"taste": taste,
		"diagnostics": diag_shown,
		"verified": verified,
		"biased": biased,
		"batches": batches,
		"source": _source(c, batches, is_learned(gs)),
	}


## Short display of the to-style read, gated. e.g. "≈78 (±12)", "88 ✓", or "?".
static func to_style_text(r: Dictionary) -> String:
	if not bool(r.get("known", false)):
		return "?"
	var band: int = int(r.get("band", 0))
	if band <= 3:
		return "%d%s" % [int(round(r.get("to_style_est", 0.0))), " ✓" if bool(r.get("verified", false)) else ""]
	return "≈%d (±%d)" % [int(round(r.get("to_style_est", 0.0))), band]


static func tier_label(c: float) -> String:
	if c < T_UNFAMILIAR: return "Unfamiliar"
	if c < T_PASSING:    return "Passing knowledge"
	if c < T_VERSED:     return "Well-versed"
	return "Expert palate"


static func _source(c: float, batches: int, learned: bool) -> String:
	if batches > 0:
		return "brewed it %dx — confirmed" % batches
	if learned:
		return "studied, never brewed it"
	if c >= T_UNFAMILIAR:
		return "you sense it's off, not why"
	return "you barely know this style"
