# flavor_database.gd
# ─────────────────────────────────────────────────────────────────────────────
# Master registry of every FLAVOR NOTE in Liquid Bliss. A "note" is a single
# perceivable flavor (caramel, citrus, roast, dank…) and is the same thing
# whether it comes from a malt or a hop — "honey" from a crystal malt and
# "honey" from a hop land on the exact same point.
#
# Each note carries:
#   key         — lowercase id used everywhere in code/save data
#   display     — shown to the player
#   x, y        — position on the 2D flavor map (0–100 each)
#                   X: bright (0) ───────────► dark / roasted (100)
#                   Y: sweet / round (0) ────► sharp / pungent (100)
#                 DISTANCE between two notes = how well they harmonize.
#   love        — % of the general public who actively like a beer dominated
#                 by this single note
#   hate        — % who actively dislike it (remainder = indifferent)
#   judge_class — how a competition judge reacts vs the public (see JudgeClass)
#
# This is design data only — see flavor_appeal_calculator.gd for the math that
# turns a beer's set of notes into an appeal score.
class_name FlavorDatabase

## How a beer judge reacts to a note relative to the general public.
enum JudgeClass {
	CROWD_PLEASER,   # pleasant but "one-dimensional" — judges aren't wowed
	CHARACTERFUL,    # bold, well-made character — judges reward it
	BORING,          # lack of character is a demerit to a judge
	FAULT,           # recognized off-flavor — judges harsher than the public
}

## Per-class judge modifier applied to the public love/hate of a note.
## [love_delta, hate_delta]. Applied then clamped 0–100.
const JUDGE_MOD := {
	JudgeClass.CROWD_PLEASER: [-10.0,  5.0],
	JudgeClass.CHARACTERFUL:  [ 18.0, -18.0],
	JudgeClass.BORING:        [ -8.0, 25.0],
	JudgeClass.FAULT:         [ -3.0, 20.0],
}

class Note:
	var key: String = ""
	var display: String = ""
	var x: float = 50.0
	var y: float = 50.0
	var love: float = 40.0
	var hate: float = 25.0
	var judge_class: int = JudgeClass.CROWD_PLEASER

	## Indifferent % = whatever isn't love or hate.
	func indifferent() -> float:
		return maxf(0.0, 100.0 - love - hate)

	## Public appeal as a single signed lean (−1 disliked … +1 loved).
	func public_lean() -> float:
		return (love - hate) / 100.0

	## Judge-adjusted [love, hate] for this note.
	func judge_love_hate() -> Array:
		var m: Array = JUDGE_MOD.get(judge_class, [0.0, 0.0])
		return [clampf(love + m[0], 0.0, 100.0), clampf(hate + m[1], 0.0, 100.0)]

static var _notes: Dictionary = {}   # key → Note

static func _make(
	key: String, display: String,
	x: float, y: float,
	love: float, hate: float,
	judge_class: int
) -> void:
	var n := Note.new()
	n.key = key
	n.display = display
	n.x = x
	n.y = y
	n.love = love
	n.hate = hate
	n.judge_class = judge_class
	_notes[key] = n

static func _build() -> void:
	var CP := JudgeClass.CROWD_PLEASER
	var CH := JudgeClass.CHARACTERFUL
	var BO := JudgeClass.BORING
	var FA := JudgeClass.FAULT

	# ── Fruity / citrus (mostly hop-derived) ───────────────────────────────
	_make("citrus",     "Citrus",     20, 40, 72,  6, CP)
	_make("tropical",   "Tropical",   28, 34, 70,  8, CP)
	_make("mango",      "Mango",      30, 32, 64,  9, CP)
	_make("berry",      "Berry",      40, 40, 62, 11, CP)
	_make("orange",     "Orange",     24, 38, 60,  9, CP)
	_make("stonefruit", "Stonefruit", 44, 38, 58, 12, CP)
	_make("pineapple",  "Pineapple",  26, 36, 56, 12, CP)
	_make("lemon",      "Lemon",      16, 52, 53, 14, CP)
	_make("strawberry", "Strawberry", 36, 40, 50, 17, CP)
	_make("melon",      "Melon",      34, 44, 47, 15, CP)
	_make("lime",       "Lime",       14, 58, 44, 19, CP)
	_make("fruit",      "Fruit",      32, 38, 52, 12, CP)
	_make("coconut",    "Coconut",    40, 30, 38, 34, CH)

	# ── Sweet / malt (mostly malt-derived) ─────────────────────────────────
	_make("caramel",    "Caramel",    32, 18, 70,  7, CP)
	_make("chocolate",  "Chocolate",  66, 30, 68,  8, CP)
	_make("honey",      "Honey",      25, 14, 64,  9, CP)
	_make("toffee",     "Toffee",     38, 20, 60,  9, CP)
	_make("biscuit",    "Biscuit",    44, 30, 58,  8, CP)
	_make("creamy",     "Creamy",     28, 22, 56,  8, CP)
	_make("nutty",      "Nutty",      54, 34, 52, 12, CP)
	_make("toast",      "Toast",      50, 32, 50, 11, CP)
	_make("malty",      "Malty",      46, 26, 48, 12, CP)

	# ── Dark / roasty (characterful end of malt) ───────────────────────────
	_make("dark_fruit",  "Dark fruit",  60, 30, 40, 21, CH)
	_make("raisin",      "Raisin",      58, 30, 42, 20, CH)
	_make("burnt_sugar", "Burnt sugar", 72, 40, 33, 30, CH)
	_make("coffee",      "Coffee",      80, 46, 47, 22, CH)
	_make("roast",       "Roast",       86, 50, 32, 34, CH)

	# ── Herbal / floral / resinous (characterful end of hops) ──────────────
	_make("floral",     "Floral",     46, 52, 42, 28, CH)
	_make("white_wine", "White wine", 40, 60, 36, 31, CH)
	_make("spicy",      "Spicy",      56, 60, 39, 25, CH)
	_make("herbal",     "Herbal",     60, 64, 31, 37, CH)
	_make("earthy",     "Earthy",     62, 54, 27, 41, CH)
	_make("wood",       "Wood",       60, 50, 26, 36, CH)
	_make("mint",       "Mint",       54, 68, 25, 39, CH)
	_make("pine",       "Pine",       70, 64, 35, 33, CH)
	_make("resin",      "Resin",      78, 68, 34, 35, CH)
	_make("dank",       "Dank",       80, 66, 33, 36, CH)

	# ── Yeast-derived (esters / phenols) ───────────────────────────────────
	# Fermentation character, not an ingredient note. Banana sits in the sweet,
	# bright fruit cluster (near honey / marzipan); clove is a pungent phenol
	# next to spicy / herbal. Both are the signature of a hefeweizen yeast.
	_make("banana", "Banana", 30, 22, 50, 22, CP)
	_make("clove",  "Clove",  58, 58, 36, 30, CH)

	# ── Light / clean / off ────────────────────────────────────────────────
	_make("crisp",   "Crisp",   22, 44, 38, 14, BO)
	_make("tart",    "Tart",    14, 74, 28, 33, CH)
	_make("corn",    "Corn",    18, 50, 22, 38, BO)
	_make("neutral", "Neutral", 50, 46, 15, 19, BO)
	_make("onion",   "Onion",   74, 86,  8, 68, FA)

	# ── Wild / sour (cave-derived — Wild Yeast Caverns) ─────────────────────
	# Clean, predictable sours — Tier 1 cavern pool.
	_make("green_apple", "Green Apple", 16, 68, 48, 22, CP)
	_make("yogurt",       "Yogurt",       12, 72, 42, 26, CP)
	_make("white_grape",  "White Grape",  22, 48, 50, 18, CP)
	_make("mineral",      "Wet Stone",    18, 42, 40, 20, CP)
	# Heavy funk / wood-mimicking — Tier 2 cavern pool.
	_make("barnyard",  "Barnyard",  64, 70, 38, 32, CH)
	_make("red_wine",  "Red Wine",  52, 64, 36, 30, CH)
	_make("moss",      "Moss",      60, 56, 34, 30, CH)
	_make("saline",    "Salt",      20, 52, 46, 18, CP)
	_make("wet_hay",   "Wet Hay",   56, 60, 34, 32, CH)
	_make("leather",   "Leather",   70, 64, 30, 38, CH)
	# Hyper-specific, high-value — Tier 3 cavern pool.
	_make("funky_peach",  "Funky Peach",  38, 54, 44, 24, CH)
	_make("blue_cheese",  "Blue Grotto",  68, 78, 32, 42, CH)
	_make("marzipan",     "Marzipan",     30, 20, 52, 16, CP)
	_make("smoked_clove", "Smoked Clove", 66, 70, 28, 40, CH)
	# Double-edged: a real off-flavor if it dominates — judges penalize it
	# same as real BJCP scoring, so over-exposing a beer to this is a genuine
	# risk, not just flavor variety.
	_make("vinegar", "Vinegar", 18, 88, 22, 48, FA)

# ─── Public accessors ────────────────────────────────────────────────────────

static func all_notes() -> Dictionary:
	if _notes.is_empty():
		_build()
	return _notes

static func get_note(key: String) -> Note:
	return all_notes().get(key, null)

static func has_note(key: String) -> bool:
	return all_notes().has(key)

## Euclidean distance between two notes on the flavor map (0 ≈ identical,
## ~141 = opposite corners). Used for harmony / muddle math.
static func distance(key_a: String, key_b: String) -> float:
	var a := get_note(key_a)
	var b := get_note(key_b)
	if a == null or b == null:
		return 0.0
	return sqrt(pow(a.x - b.x, 2.0) + pow(a.y - b.y, 2.0))

## ── Harmony bridges ──────────────────────────────────────────────────────
## Some note pairs are sat far apart on the map yet are classic, harmonious
## companions in real beer — the resinous hop notes love a clean malt backbone
## (a dank, biscuity West-Coast IPA is a great beer, not a muddle). Bridged
## pairs get their effective distance pulled in so they read as coherent.
const BRIDGE_CAP := 30.0   # bridged pairs connect as if this close (< any GOOD_GAP)

## Each resinous hop note bridges to each clean/backbone malt note.
const _BRIDGE_PAIRS := [
	["dank", "crisp"], ["dank", "biscuit"], ["dank", "malty"],
	["resin", "crisp"], ["resin", "biscuit"], ["resin", "malty"],
	["pine", "crisp"], ["pine", "biscuit"], ["pine", "malty"],
]
static var _bridges: Dictionary = {}

static func _bridge_key(a: String, b: String) -> String:
	return (a + "|" + b) if a < b else (b + "|" + a)

static func _ensure_bridges() -> void:
	if not _bridges.is_empty():
		return
	for p in _BRIDGE_PAIRS:
		_bridges[_bridge_key(p[0], p[1])] = true

## True if the two notes are a designed harmonious pairing despite map distance.
static func is_bridged(key_a: String, key_b: String) -> bool:
	_ensure_bridges()
	return _bridges.has(_bridge_key(key_a, key_b))

## Stable pair key for player-unlocked / external bridge lookups.
static func pair_key(key_a: String, key_b: String) -> String:
	return _bridge_key(key_a, key_b)

## Distance used by harmony/muddle math — raw map distance, but pulled in to
## BRIDGE_CAP for designed companion pairs OR any extra (e.g. player-mastered)
## bridges supplied in `extra_bridges` (a Dictionary of pair_key → true).
static func effective_distance(key_a: String, key_b: String, extra_bridges: Dictionary = {}) -> float:
	var d := distance(key_a, key_b)
	if is_bridged(key_a, key_b) or extra_bridges.has(_bridge_key(key_a, key_b)):
		return minf(d, BRIDGE_CAP)
	return d

## Normalize a free-text flavor token (from hop categories / malt notes) to a
## known note key. Returns "" if it can't be resolved.
static func resolve_token(token: String) -> String:
	var t := token.strip_edges().to_lower()
	if t == "":
		return ""
	# Aliases for tokens that don't match a key 1:1.
	var alias := {
		"spice": "spicy",
		"bittering": "neutral",
		"neutral/bittering": "neutral",
		"cocoa": "chocolate",
		"resinous": "resin",
		"pineapple": "pineapple",
		"white wine": "white_wine",
		"dark fruit": "dark_fruit",
		"burnt sugar": "burnt_sugar",
		"stonefruit": "stonefruit",
		"stone fruit": "stonefruit",
	}
	if alias.has(t):
		return alias[t]
	var k := t.replace(" ", "_")
	return k if has_note(k) else ""
