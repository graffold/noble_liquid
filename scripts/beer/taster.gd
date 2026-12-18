# taster.gd
# ─────────────────────────────────────────────────────────────────────────────
# ONE model of how a drinker perceives a beer — the player, a customer, a judge,
# a rival brewer, a staffer. Quality is the same for everyone; what a taster
# PERCEIVES depends on who they are. (Design: taster-judging-system, 12-07.)
#
#   TONGUE — bitter / sweet / tart / body. Everyone tastes these at any skill.
#   NOSE   — every other note (hops, esters, malt, roast, funk…). These compete
#            for a few SLOTS: even trained experts can only pick out 3–4
#            components of a mixture (Laing & Francis). Rank sets how many
#            slots, how faint a note can be and still be caught, and how
#            finely the taster can put it into words.
#   FAULTS — diacetyl / acetaldehyde / DMS jump the queue once they are above
#            the taster's fault threshold, so they push good notes out.
#
# WORD LADDER (the three rings of the beer flavor wheel):
#   SPOKE  "fruity"  →  FAMILY "tropical"  →  NOTE "mango"
# A taster can name a note exactly only if it's in their NOTE LIBRARY (the
# player builds theirs by confirming notes against a reference); otherwise they
# fall back to the family (Recognized+) or the spoke.
#
# The player never guesses words — the CHARACTER reads the beer. A faint note
# comes back FUZZY ("Mango… or pineapple?"); the player can confirm it against
# a reference (TastingReferences) to learn it for good.
class_name Taster
extends RefCounted

enum Rank { CASUAL, ENTHUSIAST, RECOGNIZED, CERTIFIED, MASTER }
enum Ring { SPOKE, FAMILY, NOTE }

const RANK_NAME := ["Casual", "Enthusiast", "Recognized", "Certified", "Master"]
## Nose notes a rank can name at once (real cap ≈ 4, even for experts).
const SLOTS := [2, 2, 3, 3, 4]
## Faintest note intensity a rank catches at all (FlavorProfile scale).
const THRESHOLD := [0.40, 0.30, 0.22, 0.18, 0.12]
## A note weaker than this share of the strongest note is MASKED by it.
const MASK_RATIO := [0.45, 0.38, 0.30, 0.25, 0.18]
## A caught note under THRESHOLD × CLEAR_MULT reads FUZZY.
const CLEAR_MULT := 1.75
## Fault level (0–1, as on the tank) a rank notices.
const FAULT_THRESHOLD := [0.50, 0.40, 0.25, 0.18, 0.10]
## Words for notes outside the note library.
const RING_FOR_RANK := [Ring.SPOKE, Ring.SPOKE, Ring.FAMILY, Ring.FAMILY, Ring.FAMILY]

## Palate skill (0–100) → rank. Mirrors the ceiling rule: practice tops out
## at 60 (Recognized), research at 80 (Certified), a mentor at 100 (Master).
const RANK_FLOOR := [0.0, 20.0, 40.0, 60.0, 80.0]

## Notes the TONGUE handles (or that are an absence, not a smell) — never take
## a nose slot.
const TONGUE_ONLY := ["tart", "creamy", "crisp", "neutral"]

## Spoke → the plain word a casual drinker uses.
const SPOKE_WORD := {
	"hop_aroma": "hoppy", "fruity": "fruity", "spice": "spicy", "tart": "sour",
	"roast": "roasty", "malt": "malty", "body": "creamy", "sweet": "sweet", "bitter": "bitter",
}

## Note → family (the wheel's middle ring). Hop families match the 7-family
## hop wheel; malt, ester, sour and funk families round it out.
const FAMILY := {
	"citrus": "citrus", "orange": "citrus", "lemon": "citrus", "lime": "citrus",
	"tropical": "tropical", "mango": "tropical", "pineapple": "tropical", "melon": "tropical", "coconut": "tropical",
	"berry": "stone fruit & berry", "stonefruit": "stone fruit & berry", "strawberry": "stone fruit & berry",
	"fruit": "stone fruit & berry", "funky_peach": "stone fruit & berry",
	"floral": "floral", "white_wine": "floral",
	"spicy": "herbal & spice", "herbal": "herbal & spice", "mint": "herbal & spice",
	"clove": "herbal & spice", "smoked_clove": "herbal & spice",
	"pine": "pine & resin", "resin": "pine & resin", "wood": "pine & resin",
	"dank": "dank & earthy", "earthy": "dank & earthy", "moss": "dank & earthy", "onion": "dank & earthy",
	"banana": "fruity esters", "marzipan": "fruity esters",
	"dark_fruit": "dark fruit", "raisin": "dark fruit", "red_wine": "dark fruit",
	"caramel": "caramel", "toffee": "caramel", "honey": "caramel",
	"biscuit": "bready", "toast": "bready", "malty": "bready", "nutty": "bready", "corn": "bready",
	"roast": "roasted", "coffee": "roasted", "chocolate": "roasted", "burnt_sugar": "roasted",
	"green_apple": "bright sour", "yogurt": "bright sour", "white_grape": "bright sour",
	"mineral": "bright sour", "saline": "bright sour", "vinegar": "bright sour",
	"barnyard": "funk", "wet_hay": "funk", "leather": "funk", "blue_cheese": "funk",
}

## Off-flavors, read from the batch's fault levels (0–1).
##   casual  = what anyone says     plain = a named taste
##   tech    = the compound         cause = what a master blames
const FAULTS := {
	"diacetyl": {"plain": "Butter", "tech": "diacetyl",
		"cause": "a short diacetyl rest, or the beer came off the yeast too early"},
	"acetaldehyde": {"plain": "Green apple", "tech": "acetaldehyde",
		"cause": "a young beer — the yeast hasn't cleaned up yet"},
	"dms": {"plain": "Cooked corn", "tech": "DMS",
		"cause": "a weak or covered boil, or a slow whirlpool"},
}

# ── Who this taster is ──────────────────────────────────────────────────────
var rank: int = Rank.CASUAL
## Genetic bitterness sensitivity: ~0.7 low, 1.0 normal, ~1.4 supertaster.
var bitter_sense: float = 1.0
## One note this taster can't sense at all ("" = none). Player has none.
var blind_spot: String = ""
## Notes this taster can name exactly. null-equivalent: `knows_all` (NPCs).
var library: Dictionary = {}
var knows_all: bool = false


static func rank_for_skill(palate: float) -> int:
	var r := Rank.CASUAL
	for i in range(RANK_FLOOR.size()):
		if palate >= float(RANK_FLOOR[i]):
			r = i
	return r


static func rank_name(r: int) -> String:
	return str(RANK_NAME[clampi(r, 0, RANK_NAME.size() - 1)])


## The player's taster: rank from the Palate skill, library from
## FlavorKnowledge (confirmed notes + notes they've brewed with enough).
static func for_player() -> Taster:
	var t := Taster.new()
	var root := _root()
	if root:
		var ls = root.get_node_or_null("/root/LearningSystem")
		if ls and ls.has_method("skill"):
			t.rank = rank_for_skill(float(ls.skill("palate")))
		var fk = root.get_node_or_null("/root/FlavorKnowledge")
		if fk and fk.has_method("library"):
			t.library = fk.library()
	return t


## An NPC taster of a given rank with rolled genetics: 25% supertasters,
## 25% low bitter sense, and a 1-in-4 chance of one blind-spot note.
static func random_npc(r: int, rng: RandomNumberGenerator) -> Taster:
	var t := Taster.new()
	t.rank = clampi(r, Rank.CASUAL, Rank.MASTER)
	t.knows_all = t.rank >= Rank.CERTIFIED
	var roll := rng.randf()
	t.bitter_sense = 1.4 if roll < 0.25 else (0.7 if roll < 0.50 else 1.0)
	if rng.randf() < 0.25:
		var keys: Array = FAMILY.keys()
		t.blind_spot = str(keys[rng.randi() % keys.size()])
	return t


func knows_note(note_key: String) -> bool:
	return knows_all or library.has(note_key)


# ─────────────────────────────────────────────────────────────────────────────
# READING A BEER
# ─────────────────────────────────────────────────────────────────────────────

## One perceived item on the read.
class NoteRead:
	extends RefCounted
	var key: String = ""          # note key, or fault key for faults
	var is_fault: bool = false
	var intensity: float = 0.0
	var fuzzy: bool = false
	var ring: int = Ring.SPOKE    # how finely it's worded
	var text: String = ""         # what the card says
	var decoy: String = ""        # fuzzy NOTE-ring reads: the other candidate
	var detail: String = ""       # extra line (master's cause for faults)


class TasteRead:
	extends RefCounted
	var rank: int = 0
	var tongue: Dictionary = {}   # bitter/sweet/tart/body → 0–10
	var dry_full: float = 30.0    # 0 dry & light … 100 sweet & big
	var bitter_sweet: float = 50.0
	var notes: Array = []         # NoteRead, faults first, then by strength
	var missed: int = 0           # how many real notes slipped past (not shown)
	var mouthfeel_text: String = ""

	func fuzzy_count() -> int:
		var n := 0
		for r in notes:
			if r.fuzzy:
				n += 1
		return n


## Read a beer. ctx (all optional):
##   ibu, body_score      — for the tongue spokes (as FlavorRadar takes them)
##   faults               — {"diacetyl": 0–1, "acetaldehyde": 0–1, "dms": 0–1}
##   seed_key             — stable per sample, so fuzzy pairs don't reshuffle
func read(profile: FlavorProfile, ctx: Dictionary = {}) -> TasteRead:
	var out := TasteRead.new()
	out.rank = rank
	if profile == null:
		profile = FlavorProfile.new()
	var ibu: float = float(ctx.get("ibu", -1.0))
	var body: float = float(ctx.get("body_score", -1.0))
	var radar: FlavorRadar.RadarData = FlavorRadar.from_profile(profile, ibu, body)

	# ── Tongue: everyone ──
	out.tongue = {
		"bitter": clampf(radar.spoke("bitter") * bitter_sense, 0.0, 10.0),
		"sweet": radar.spoke("sweet"),
		"tart": radar.spoke("tart"),
		"body": radar.spoke("body"),
	}
	out.dry_full = radar.dry_full
	out.bitter_sweet = radar.bitter_sweet
	out.mouthfeel_text = _mouthfeel_words(radar.dry_full)

	var seed_key: String = str(ctx.get("seed_key", ""))
	var slots: int = int(SLOTS[rank])

	# ── Faults jump the queue ──
	var faults: Dictionary = ctx.get("faults", {})
	var fault_rows: Array = []
	for fk in FAULTS.keys():
		var lvl: float = float(faults.get(fk, 0.0))
		if lvl >= float(FAULT_THRESHOLD[rank]):
			fault_rows.append(_fault_read(fk, lvl))
	fault_rows.sort_custom(func(a, b): return a.intensity > b.intensity)
	for fr in fault_rows:
		if out.notes.size() < slots:
			out.notes.append(fr)

	# ── Nose notes, strongest first ──
	var cand: Array = []
	for k in profile.intensities.keys():
		var key := str(k)
		if key in TONGUE_ONLY or key == blind_spot:
			continue
		if not FlavorDatabase.has_note(key):
			continue
		var v: float = float(profile.intensities[k])
		if v <= 0.0:
			continue
		cand.append({"key": key, "v": v})
	cand.sort_custom(func(a, b): return float(a.v) > float(b.v))
	var top: float = float(cand[0].v) if not cand.is_empty() else 0.0
	var thr: float = float(THRESHOLD[rank])
	var mask_floor: float = top * float(MASK_RATIO[rank])
	# Notes the taster can only word coarsely MERGE when they share a word: a
	# casual drinker gets one "hoppy" impression, not "hoppy" twice — and the
	# freed slot can catch something else.
	var coarse_used: Dictionary = {}
	for c in cand:
		var v: float = float(c.v)
		var key := str(c.key)
		var real := v >= FlavorProfile.PERCEPTION_THRESHOLD
		if v < thr or v < mask_floor or out.notes.size() >= slots:
			if real:
				out.missed += 1
			continue
		var nr := _note_read(key, v, seed_key)
		if nr.ring != Ring.NOTE:
			var coarse: String = family_of(key) if nr.ring == Ring.FAMILY else spoke_word(key)
			if coarse_used.has(coarse):
				if real:
					out.missed += 1
				continue
			coarse_used[coarse] = true
		out.notes.append(nr)
	return out


func _note_read(key: String, v: float, seed_key: String) -> NoteRead:
	var r := NoteRead.new()
	r.key = key
	r.intensity = v
	r.fuzzy = v < float(THRESHOLD[rank]) * CLEAR_MULT
	if knows_note(key):
		r.ring = Ring.NOTE
	else:
		r.ring = int(RING_FOR_RANK[rank])
	match r.ring:
		Ring.NOTE:
			var word := note_word(key)
			if r.fuzzy:
				r.decoy = _decoy_for(key)
				if r.decoy != "":
					# Stable per sample: which candidate is said first.
					var first_true := (hash(seed_key + key) & 1) == 0
					var a := word if first_true else note_word(r.decoy)
					var b := note_word(r.decoy) if first_true else word
					r.text = "%s… or %s?" % [a, b.to_lower()]
				else:
					r.text = "%s?" % word
			else:
				r.text = word
		Ring.FAMILY:
			var phrase: String = family_phrase(key)
			r.text = (phrase + "?") if r.fuzzy else phrase
		_:
			var sp: String = spoke_word(key)
			r.text = ("A little %s?" % sp) if r.fuzzy else sp.capitalize()
	return r


func _fault_read(fk: String, lvl: float) -> NoteRead:
	var r := NoteRead.new()
	r.key = fk
	r.is_fault = true
	r.intensity = lvl
	var f: Dictionary = FAULTS[fk]
	# Faint (near this taster's threshold) faults read unsure.
	r.fuzzy = lvl < float(FAULT_THRESHOLD[rank]) * 1.6
	match rank:
		Rank.CASUAL:
			r.ring = Ring.SPOKE
			r.text = "Something tastes off" + ("?" if r.fuzzy else "")
		Rank.ENTHUSIAST:
			r.ring = Ring.FAMILY
			r.text = ("A little %s?" % str(f.plain).to_lower()) if r.fuzzy else ("Tastes like %s" % str(f.plain).to_lower())
		_:
			r.ring = Ring.NOTE
			r.text = "%s — %s%s" % [str(f.plain), str(f.tech), "?" if r.fuzzy else ""]
			if rank >= Rank.MASTER:
				r.detail = "Likely " + str(f.cause) + "."
	return r


## Closest other note in the same family (else the same spoke) on the flavor
## map — the plausible mix-up for a fuzzy read.
func _decoy_for(key: String) -> String:
	var fam: String = family_of(key)
	var sp: String = str(FlavorRadar.BUCKET.get(key, ""))
	var best := ""
	var best_d := INF
	for pass_i in range(2):
		for k in FlavorRadar.BUCKET.keys():
			var other := str(k)
			if other == key or other in TONGUE_ONLY:
				continue
			var same: bool = (family_of(other) == fam) if pass_i == 0 else (str(FlavorRadar.BUCKET[k]) == sp)
			if not same:
				continue
			var d := FlavorDatabase.distance(key, other)
			if d < best_d:
				best_d = d
				best = other
		if best != "":
			break
	return best


# ── Words ────────────────────────────────────────────────────────────────────

static func note_word(key: String) -> String:
	var n := FlavorDatabase.get_note(key)
	return n.display if n != null else key.capitalize()


static func family_of(key: String) -> String:
	return str(FAMILY.get(key, spoke_word(key)))


## How a taster says a family out loud ("Something citrusy").
const FAMILY_PHRASE := {
	"citrus": "Something citrusy", "tropical": "Something tropical",
	"stone fruit & berry": "Some stone fruit or berry", "floral": "Something floral",
	"herbal & spice": "Something herbal, spicy", "pine & resin": "Something piney, resinous",
	"dank & earthy": "Something dank, earthy", "fruity esters": "Fruity esters",
	"dark fruit": "Dark fruit", "caramel": "Caramel-like sweetness", "bready": "Bready, toasty malt",
	"roasted": "Something roasty", "bright sour": "A bright sourness", "funk": "Funk",
}

static func family_phrase(key: String) -> String:
	var fam := family_of(key)
	return str(FAMILY_PHRASE.get(fam, "Something " + fam))


static func spoke_word(key: String) -> String:
	var sp := str(FlavorRadar.BUCKET.get(key, ""))
	return str(SPOKE_WORD.get(sp, "beery"))


## The one headline mouthfeel scale: Dry & light ↔ Sweet & big.
static func _mouthfeel_words(dry_full: float) -> String:
	if dry_full < 20.0:
		return "Bone dry, light"
	if dry_full < 40.0:
		return "Dry, light-bodied"
	if dry_full < 60.0:
		return "Medium body"
	if dry_full < 80.0:
		return "Full, a little sweet"
	return "Big and sweet"


static func _root() -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root
	return null
