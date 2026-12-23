# research_article.gd
# Builds one ARTICLE (and its three questions) for a research topic.
#
# ── The three questions ──────────────────────────────────────────────────────
#   SIMPLE — did you read it at all          } these two are your 0/1/2 score
#   HARD   — did you understand it           }
#   TRAP   — did you absorb the article's LIE  ← SILENT. Never scored, never
#            shown. You get "2/2 — good work" and walk away wrong.
#
# ── Generated vs authored ────────────────────────────────────────────────────
# Hops, malts, styles and yeasts generate their questions from the SAME fields
# the simulation reads, so a quiz can never drift out of sync with the game.
# Distractors are drawn from sibling rows, which makes them plausible for free
# (Citra's wrong answers are other real hops' real numbers).
#
# Process, family and adjunct topics carry hand-written questions — those are
# conceptual, not numeric, and are where the good traps live.
class_name ResearchArticle

## Preloaded SCRIPT, not the autoload. A class_name script is compiled before
## autoloads register, so referencing `LearningSystem` by singleton name here
## fails to resolve — the static helpers have to come off the script itself.
const LearningScript = preload("res://scripts/progression/learning_system.gd")

enum Source { FREE_WEB, INSTITUTE }
enum Slot { SIMPLE, HARD, TRAP }

class Question:
	var slot: int = Slot.SIMPLE
	var prompt: String = ""
	var options: Array = []       # Array[String]
	var correct_index: int = 0
	## TRAP only: the index that matches the article's LIE. Choosing it is what
	## plants the misconception.
	var trap_index: int = -1
	var explain: String = ""

class Article:
	var topic_id: String = ""
	var title: String = ""
	var source: int = Source.FREE_WEB
	var source_name: String = ""
	## 0..1. Shown as a badge, never as a number.
	var reliability: float = 0.7
	## Body paragraphs. For a free article, ONE of these is the lie — and it
	## reads exactly as confidently as the true ones.
	var claims: Array = []        # Array[String]
	## Index into `claims` that is false. -1 for institute articles.
	var false_claim_index: int = -1
	var misconception_id: String = ""
	var questions: Array = []     # Array[Question]

	func question(slot: int) -> Question:
		for q in questions:
			if (q as Question).slot == slot:
				return q
		return null

	func has_trap() -> bool:
		return false_claim_index >= 0 and misconception_id != ""


const FREE_SOURCES := [
	"BrewNerd420's Brewing Blog",
	"r/homebrewing — highly upvoted",
	"The Fermentation Forum, 2019 thread",
	"CraftBeerTruths.net",
	"Barrel & Bine (personal blog)",
	"Ask A Brewer — archived Q&A",
]
const INSTITUTE_NAME := "Meridian Institute of Brewing"


# ─── Entry point ─────────────────────────────────────────────────────────────

## Build the article for a topic. `rng_seed` keeps a given topic's article
## stable across a session so re-opening it doesn't reshuffle the questions.
static func build(topic_id: String, source: int, rng_seed: int = -1) -> Article:
	var topic = ResearchDatabase.get_topic(topic_id)
	if topic == null:
		return null

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(topic_id) if rng_seed < 0 else rng_seed

	var a := Article.new()
	a.topic_id = topic_id
	a.title    = _headline(topic, source, rng)
	a.source   = source

	if source == Source.INSTITUTE:
		a.source_name = INSTITUTE_NAME
		a.reliability = 1.0
	else:
		a.source_name = FREE_SOURCES[rng.randi() % FREE_SOURCES.size()]
		a.reliability = rng.randf_range(0.55, 0.9)

	# Two straight questions from the topic's own data (or authored set).
	var straight: Array = _straight_questions(topic, rng)
	a.claims = straight[0]
	a.questions.append(straight[1])
	a.questions.append(straight[2])

	# The trap — free sources only. An institute course can never plant a
	# misconception, which is what makes paying for it worth something.
	if source == Source.FREE_WEB:
		var traps: Array = _pick_traps(topic_id)
		if not traps.is_empty():
			var m = traps[rng.randi() % traps.size()]
			a.misconception_id = m.id
			a.claims.append(m.claim)
			a.false_claim_index = a.claims.size() - 1
			a.questions.append(_trap_question(m, rng))
	else:
		var traps: Array = _pick_traps(topic_id)
		if not traps.is_empty():
			# The institute states the TRUTH on the same point, and asks a
			# straight question about it.
			var m = traps[rng.randi() % traps.size()]
			a.claims.append(m.truth)
			a.questions.append(_corrected_question(m, rng))

	return a


## Prefer traps whose consequence is wired to code that EXISTS. A trap with no
## mechanic behind it plants a false belief that does nothing — the player is
## quietly wrong and never pays for it, which is the worst of both worlds:
## no teeth, and no chance to learn. Non-live traps are only used when a topic
## has nothing else, so they still read as content until their mechanic lands.
static func _pick_traps(topic_id: String) -> Array:
	var all: Array = ResearchDatabase.traps_for(topic_id)
	var live: Array = []
	for m in all:
		if m.status == MisconceptionDatabase.Status.LIVE:
			live.append(m)
	return live if not live.is_empty() else all


static func _headline(topic, source: int, rng: RandomNumberGenerator) -> String:
	if source == Source.INSTITUTE:
		return "%s — Course Module" % topic.title
	var patterns := [
		"%s — What Actually Works",
		"Everything You Know About %s Is Wrong",
		"%s: A Practical Guide",
		"The Truth About %s",
		"%s — Reader Questions Answered",
	]
	return (patterns[rng.randi() % patterns.size()]) % topic.title


# ─── Trap questions ──────────────────────────────────────────────────────────

static func _trap_question(m, rng: RandomNumberGenerator) -> Question:
	var q := Question.new()
	q.slot = Slot.TRAP
	q.prompt = "Based on this article: %s" % _trap_prompt(m)
	# Two options: the article's claim, and the truth. Order randomised.
	var claim_first: bool = rng.randf() < 0.5
	q.options = [_shorten(m.claim), _shorten(m.truth)] if claim_first \
		else [_shorten(m.truth), _shorten(m.claim)]
	q.correct_index = 1 if claim_first else 0    # the TRUTH is always "correct"
	q.trap_index    = 0 if claim_first else 1    # the article's lie
	q.explain = m.truth
	return q


## The institute asks the same question, but its article stated the truth, so
## there is no trap index — the player cannot pick up a false belief here.
static func _corrected_question(m, rng: RandomNumberGenerator) -> Question:
	var q := _trap_question(m, rng)
	q.slot = Slot.TRAP
	q.trap_index = -1
	return q


static func _trap_prompt(m) -> String:
	return "which of these is right?"


static func _shorten(s: String) -> String:
	if s.length() <= 110:
		return s
	return s.substr(0, 107) + "…"


# ─── Straight questions ──────────────────────────────────────────────────────
# Returns [claims: Array[String], simple: Question, hard: Question]

static func _straight_questions(topic, rng: RandomNumberGenerator) -> Array:
	match topic.category:
		ResearchDatabase.Category.HOP:   return _hop_questions(topic, rng)
		ResearchDatabase.Category.MALT:  return _malt_questions(topic, rng)
		ResearchDatabase.Category.STYLE: return _style_questions(topic, rng)
		ResearchDatabase.Category.YEAST: return _yeast_questions(topic, rng)
	return _authored_questions(topic, rng)


static func _q(slot: int, prompt: String, correct: String, wrong: Array,
		rng: RandomNumberGenerator, explain: String = "") -> Question:
	var q := Question.new()
	q.slot = slot
	q.prompt = prompt
	var opts: Array = [correct]
	for w in wrong:
		if str(w) != correct and not (str(w) in opts):
			opts.append(str(w))
	# Shuffle deterministically off the supplied rng.
	for i in range(opts.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp = opts[i]; opts[i] = opts[j]; opts[j] = tmp
	q.options = opts
	q.correct_index = opts.find(correct)
	q.explain = explain
	return q


# ── Hops ─────────────────────────────────────────────────────────────────────

static func _hop_questions(topic, rng: RandomNumberGenerator) -> Array:
	var h = HopDatabase.get_hop_by_display(topic.subject_key)
	if h == null:
		return _authored_questions(topic, rng)

	var aa := "%.1f–%.1f%%" % [h.aa_min, h.aa_max]
	var wrong_aa := []
	for other in HopDatabase.all_hops():
		if other.display_name != h.display_name and absf(other.aa_min - h.aa_min) > 1.5:
			wrong_aa.append("%.1f–%.1f%%" % [other.aa_min, other.aa_max])
		if wrong_aa.size() >= 6:
			break

	var use := "Late additions and dry hop — it's an aroma hop" if h.aroma >= 70.0 \
		else ("Bittering — add it early in the boil" if h.aroma <= 40.0 \
		else "Dual purpose — it works early or late")
	var wrong_use := ["Late additions and dry hop — it's an aroma hop",
		"Bittering — add it early in the boil", "Dual purpose — it works early or late"]
	wrong_use.erase(use)

	var season := HopDatabase.season_name(h.ideal_season)
	var wrong_season := ["Winter", "Spring", "Summer", "Fall"]
	wrong_season.erase(season)

	var claims := [
		"%s runs %s alpha acid, putting it in the %s bracket." %
			[h.display_name, aa, "high" if h.aa_max > 12.0 else
			 ("low" if h.aa_max < 6.0 else "moderate")],
		"Its aroma intensity sits around %d, so it's best used %s. Harvested at its ideal season (%s) it reaches full potential." %
			[int(h.aroma), use.to_lower(), season],
	]

	# Pick the harder question by which field is most distinctive.
	var hard: Question
	if h.aroma >= 75.0 or h.aroma <= 35.0:
		hard = _q(Slot.HARD, "Where does %s do its best work?" % h.display_name,
			use, wrong_use, rng,
			"Aroma intensity %d — %s." % [int(h.aroma), use.to_lower()])
	else:
		hard = _q(Slot.HARD, "Which season does %s harvest at full potential?" % h.display_name,
			season, wrong_season, rng,
			"Off-season growing costs it star quality and yield.")

	var simple := _q(Slot.SIMPLE, "What is %s's alpha acid range?" % h.display_name,
		aa, wrong_aa, rng, "Alpha acids drive bitterness in the boil.")
	return [claims, simple, hard]


# ── Malts ────────────────────────────────────────────────────────────────────

static func _malt_questions(topic, rng: RandomNumberGenerator) -> Array:
	var g = GrainDatabase.get_grain_by_display(topic.subject_key)
	if g == null:
		return _authored_questions(topic, rng)

	var cat := _grain_category_name(g.category)
	var wrong_cat := ["Base malt", "Crystal malt", "Roasted malt", "Specialty malt"]
	wrong_cat.erase(cat)

	var lov := "%.0f °L" % g.lovibond
	var wrong_lov := []
	for other in GrainDatabase.all_grains():
		if other.display_name != g.display_name and absf(other.lovibond - g.lovibond) > 8.0:
			wrong_lov.append("%.0f °L" % other.lovibond)
		if wrong_lov.size() >= 6:
			break

	var ppg := "%.0f" % g.ppg
	var wrong_ppg := ["%.0f" % (g.ppg - 6.0), "%.0f" % (g.ppg + 5.0), "%.0f" % (g.ppg - 12.0)]

	var claims := [
		"%s is a %s at %s, contributing %s." %
			[g.display_name, cat.to_lower(), lov, g.notes.to_lower()],
		"It yields around %s PPG, and its %s protein / %s beta-glucan load affects how hard the beer is to run off and to filter." %
			[ppg, _lohi(g.protein_level), _lohi(g.beta_glucan)],
	]

	var simple := _q(Slot.SIMPLE, "What kind of malt is %s?" % g.display_name,
		cat, wrong_cat, rng, g.notes)
	var hard: Question
	if g.beta_glucan >= 0.5 or g.protein_level >= 0.6:
		hard = _q(Slot.HARD,
			"What should you expect when brewing with a lot of %s?" % g.display_name,
			"A slower, stickier runoff and a hazier beer",
			["A faster runoff than usual", "No effect on lautering at all",
			 "Brighter, clearer beer with less work"], rng,
			"High protein and beta-glucan make for a gummy bed and stubborn haze.")
	else:
		hard = _q(Slot.HARD, "Roughly what gravity potential does %s carry (PPG)?" % g.display_name,
			ppg, wrong_ppg, rng, "PPG sets how much sugar the malt can give you.")
	return [claims, simple, hard]


static func _grain_category_name(c: int) -> String:
	match c:
		GrainDatabase.Category.BASE:      return "Base malt"
		GrainDatabase.Category.CRYSTAL:   return "Crystal malt"
		GrainDatabase.Category.ROASTED:   return "Roasted malt"
		GrainDatabase.Category.SPECIALTY: return "Specialty malt"
	return "Malt"


static func _lohi(v: float) -> String:
	if v >= 0.6: return "high"
	if v <= 0.25: return "low"
	return "moderate"


# ── Styles ───────────────────────────────────────────────────────────────────

static func _style_questions(topic, rng: RandomNumberGenerator) -> Array:
	var s = BeerStyleDatabase.get_style(topic.subject_key)
	if s == null:
		return _authored_questions(topic, rng)

	var abv := "%.1f–%.1f%%" % [s.abv_min, s.abv_max]
	var wrong_abv := ["%.1f–%.1f%%" % [s.abv_min + 2.0, s.abv_max + 2.5],
		"%.1f–%.1f%%" % [maxf(0.5, s.abv_min - 2.0), maxf(1.5, s.abv_max - 2.0)],
		"%.1f–%.1f%%" % [s.abv_min + 4.0, s.abv_max + 4.0]]

	var wrong_fam := []
	for f in range(7):
		if f != s.yeast:
			wrong_fam.append(YeastDatabase.family_name(f))

	# plain typed decl: inference through an untyped db-lookup var fails here.
	var hazy: bool = s.turbidity_max >= 0.5
	var claims := [
		"%s runs %s ABV and %d–%d IBU, at %d–%d SRM. %s" %
			[s.style_name, abv, s.ibu_min, s.ibu_max, s.srm_min, s.srm_max, s.flavor_notes],
		"It's built on %s yeast, and wants to be served %s." %
			[YeastDatabase.family_name(s.yeast),
			 "hazy — filtering it bright is a fault" if hazy else "bright and clear"],
	]

	var simple := _q(Slot.SIMPLE, "What ABV range does %s sit in?" % s.style_name,
		abv, wrong_abv, rng, s.flavor_notes)
	var hard: Question
	if hazy:
		hard = _q(Slot.HARD, "How clear should a %s be?" % s.style_name,
			"Hazy — filtering it bright loses the style",
			["Crystal clear, always", "As clear as you can get it without filtering",
			 "Clarity is irrelevant to this style"], rng,
			"Turbidity target %.2f–%.2f." % [s.turbidity_min, s.turbidity_max])
	else:
		hard = _q(Slot.HARD, "Which yeast family does %s call for?" % s.style_name,
			YeastDatabase.family_name(s.yeast), wrong_fam, rng,
			"Substituting costs you a style-match penalty.")
	return [claims, simple, hard]


# ── Yeast ────────────────────────────────────────────────────────────────────

static func _yeast_questions(topic, rng: RandomNumberGenerator) -> Array:
	var y = YeastDatabase.get_yeast_by_display(topic.subject_key)
	if y == null:
		return _authored_questions(topic, rng)

	var att := "%d%%" % int(y.attenuation * 100.0)
	var wrong_att := ["%d%%" % int(y.attenuation * 100.0 - 9),
		"%d%%" % int(y.attenuation * 100.0 + 8),
		"%d%%" % int(y.attenuation * 100.0 - 16)]

	var temp := "%.0f°F" % y.pitch_temp_f
	var wrong_temp := ["%.0f°F" % (y.pitch_temp_f + 10.0),
		"%.0f°F" % (y.pitch_temp_f - 8.0), "%.0f°F" % (y.pitch_temp_f + 18.0)]

	var claims := [
		"%s attenuates to about %s and pitches at %s." % [y.display_name, att, temp],
		"It %s, and %s" % [
			"drops bright" if y.haze_contribution < 0.3 else "stays in suspension",
			"is temperature-sensitive — push it warm and it expresses far more character." \
				if y.temp_sensitivity >= 1.0 else \
				"holds its profile across a fairly wide temperature range."],
	]

	var simple := _q(Slot.SIMPLE, "What temperature does %s pitch at?" % y.display_name,
		temp, wrong_temp, rng, "Pitch temperature sets the ester profile from hour one.")
	var hard := _q(Slot.HARD, "Roughly how far does %s attenuate?" % y.display_name,
		att, wrong_att, rng, "Attenuation decides how dry the beer finishes.")
	return [claims, simple, hard]


# ── Authored (process / family / adjunct) ───────────────────────────────────

## Hand-written sets, keyed by topic id. Anything without an entry falls back
## to a generic pair so the topic is still studyable — the trap still attaches.
const AUTHORED := {
"process_mashing": {
	"claims": [
		"Mash temperature decides the balance of fermentable sugar to unfermentable dextrin. Cooler mashes favour beta-amylase and finish dry; hotter mashes leave body and sweetness.",
		"Mash thickness sets how forgiving the lauter will be. A thin mash tolerates a wide range of runoff rates; a thick one channels if you push it.",
	],
	"simple": ["What does a COOLER mash temperature produce?",
		"A drier, more fermentable wort",
		["A sweeter, fuller wort", "A darker wort", "No measurable difference"],
		"Cooler favours beta-amylase, which makes simple fermentable sugars."],
	"hard": ["You want a full-bodied, sweeter beer. Where do you mash?",
		"Around 156–158°F",
		["Around 146–148°F", "Around 152°F exactly", "Temperature doesn't affect body"],
		"Hotter mashing leaves unfermentable dextrins behind."],
},
"process_water_chemistry": {
	"claims": [
		"Gypsum adds sulphate, which makes bitterness crisp and dry. Calcium chloride adds chloride, which makes a beer soft and round.",
		"Dark malt is acidic and pulls the mash pH down. Hard water or a little sodium bicarbonate (baking soda) brings it back up, which is why stouts suit it and pale beers don't.",
	],
	"simple": ["Which salt suits a crisp West Coast IPA?",
		"Gypsum",
		["Calcium chloride", "Sodium bicarbonate", "Table salt"],
		"Sulphate sharpens hop bitterness."],
	"hard": ["Why add sodium bicarbonate to a stout's mash?",
		"Roasted malt makes the mash too acidic",
		["It adds carbonation", "It makes the hops taste stronger", "It darkens the beer"],
		"Bicarbonate raises the mash pH back into the good range."],
},
"process_lautering": {
	"claims": [
		"Runoff rate and sparge rate have to stay in balance. The grain bed sits between them and acts as the filter.",
		"Push the runoff too hard and the bed compacts, cutting channels that let sparge water bypass the grain entirely.",
	],
	"simple": ["What happens if you run off too fast?",
		"The grain bed compacts and channels",
		["The wort gets clearer", "Efficiency improves", "Nothing — flow rate is cosmetic"],
		"A channelled bed loses both extraction and clarity."],
	"hard": ["Your mash was thick. What does that change about lautering?",
		"The safe runoff window is narrower",
		["The safe runoff window is wider", "It has no effect on runoff",
		 "You can skip sparging entirely"],
		"Thickness directly sets how forgiving the bed is."],
},
"process_fermentation": {
	"claims": [
		"Fermentation isn't finished when gravity stops moving. The yeast then reabsorbs the diacetyl and acetaldehyde it produced on the way — the cleanup phase.",
		"A diacetyl rest is a small temperature rise at the end of fermentation to speed that cleanup up.",
	],
	"simple": ["When is a fermentation actually finished?",
		"After the yeast has cleaned up its own by-products",
		["As soon as gravity stops falling", "After exactly 7 days",
		 "When the airlock stops bubbling"],
		"Terminal gravity is the start of cleanup, not the end of fermentation."],
	"hard": ["What happens if you crash before the cleanup phase completes?",
		"Diacetyl stays in the beer permanently",
		["The beer clears faster with no downside", "Attenuation improves",
		 "The yeast finishes cleanup in the bright tank"],
		"Drop the yeast out and nothing is left to reabsorb the butter."],
},
"process_filtering": {
	"claims": [
		"Filtration trades clarity against loss. Every pass leaves beer in the filter and strips some body and aroma along with the haze.",
		"Some styles are defined by their haze. Filtering those below their turbidity target is a fault, not an improvement.",
	],
	"simple": ["What does filtering always cost you?",
		"Some beer, body and aroma",
		["Nothing — it's purely additive", "Only time", "Alcohol content"],
		"There's always yield and character left in the filter."],
	"hard": ["When should you NOT filter a beer?",
		"When the style is defined by its haze",
		["When the beer is very dark", "When the beer is high ABV",
		 "You should always filter"],
		"Filter a NEIPA bright and you've removed the thing it was built to be."],
},
"process_sanitation": {
	"claims": [
		"CIP is a chemical process, not a rinsing one. Caustic lifts organic soil, acid handles mineral scale, and sanitiser only works on an already-clean surface.",
		"Infections usually establish in gaskets, valves and dead legs — the places a rinse never reaches.",
	],
	"simple": ["What does sanitiser need to work?",
		"An already-clean surface",
		["Hot water only", "A long contact time on dirty surfaces",
		 "Nothing — it works on anything"],
		"Sanitiser cannot penetrate organic soil."],
	"hard": ["Where do brewery infections usually take hold?",
		"Gaskets, valves and dead legs",
		["The middle of the tank wall", "The manway door",
		 "In the wort during the boil"],
		"Anywhere flow doesn't reach and a rinse can't clean."],
},
"family_adjuncts": {
	"claims": [
		"Adjunct character divides sharply into volatile and non-volatile. Anything aromatic — vanilla, spice, citrus peel, honey — loses most of its character to heat.",
		"Non-volatile adjuncts like lactose are unaffected by the boil, so they go in where it's safest: hot side.",
	],
	"simple": ["What happens to volatile aromatics in the boil?",
		"Most of the aroma is driven off",
		["They concentrate and intensify", "They're unaffected",
		 "They convert to fermentable sugar"],
		"Heat is the enemy of aromatics — that's the whole rule."],
	"hard": ["Where should an aromatic adjunct like vanilla go?",
		"Cold, after fermentation",
		["In the mash", "At the start of the boil", "In the whirlpool at 200°F"],
		"Cold side preserves what heat would otherwise remove."],
},
}


static func _authored_questions(topic, rng: RandomNumberGenerator) -> Array:
	var entry: Dictionary = AUTHORED.get(topic.id, {})
	if entry.is_empty():
		# Generic fallback so every topic is studyable. The trap still attaches,
		# which is what actually matters for these.
		var claims := [topic.blurb if topic.blurb != "" else
			"%s is a core part of the process." % topic.title]
		var simple := _q(Slot.SIMPLE, "What does %s most directly affect?" % topic.title,
			LearningScript.display_name(topic.skill),
			["Packaging throughput", "Taproom seating", "Payroll"], rng)
		var hard := _q(Slot.HARD, "Does %s reward attention to detail?" % topic.title,
			"Yes — small deviations show up in the finished beer",
			["No — it's fully automated", "Only on batches over 15 BBL",
			 "Only for lagers"], rng)
		return [claims, simple, hard]

	var s_def: Array = entry["simple"]
	var h_def: Array = entry["hard"]
	return [
		(entry["claims"] as Array).duplicate(),
		_q(Slot.SIMPLE, str(s_def[0]), str(s_def[1]), s_def[2] as Array, rng,
			str(s_def[3]) if s_def.size() > 3 else ""),
		_q(Slot.HARD, str(h_def[0]), str(h_def[1]), h_def[2] as Array, rng,
			str(h_def[3]) if h_def.size() > 3 else ""),
	]
