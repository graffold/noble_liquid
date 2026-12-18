# glass_match.gd — static helper from the LB Glassware doc.
# Maps a served beer's FAMILY to the ideal / acceptable glassware and scores how
# well the glass the player used fits. Result (0..1) feeds ServeScore.glass_match.
#
#   1.0 = ideal glass for the family    → full glass bonus (+satisfaction/patience/tip)
#   0.5 = acceptable / starter glass    → neutral (no bonus, no penalty)
#   0.0 = wrong glass for the family    → penalty
#
# Borough strictness (Crystal Oasis/The Heights pickier, Clonewood/Maple Meadows
# forgiving early) is applied on top by the serve loop, not here.
class_name GlassMatch

# Ideal pairing per family (Family Glass + Specialty tiers).
const IDEAL := {
	"hoppy":     ["ipa_glass", "teku"],
	"crisp":     ["pilsner_glass", "weizen_glass", "stange", "stein"],
	"dark":      ["snifter", "stout_glass", "mug", "dimple_mug"],
	"strong":    ["snifter", "goblet", "teku", "thistle"],
	"farmhouse": ["tulip", "tulip_glass", "cobalt_tulip"],
	"sour":      ["tulip", "tulip_glass", "stemmed_sour", "lambic_tumbler", "flute"],
}

# Workhorse glasses that are acceptable for a family (no bonus, no penalty).
const ACCEPTABLE := {
	"hoppy":     ["nonic_pint"],
	"crisp":     [],
	"dark":      ["nonic_pint"],
	"strong":    ["nonic_pint"],
	"farmhouse": ["nonic_pint"],
	"sour":      ["nonic_pint"],
}

# Universal starters — acceptable for everything (doc: Shaker covers ~70%, all
# boroughs ok at early game; Taster is for flights).
const UNIVERSAL := ["shaker_pint", "taster"]

# Hand-blown glasses are stored under "blown:<var>" — match them like their
# base type (a blown shaker fits a style exactly like a shaker does).
static func _base(glass_id: String) -> String:
	return glass_id.trim_prefix("blown:") if glass_id.begins_with("blown:") else glass_id

## How well `glass_id` fits a pour of `served_style`. 1.0 / 0.5 / 0.0.
static func quality(glass_id_raw: String, served_style: String) -> float:
	var glass_id := _base(glass_id_raw)
	var fam := StyleSimilarity.family_of(served_style)
	if glass_id in IDEAL.get(fam, []):
		return 1.0
	if glass_id in ACCEPTABLE.get(fam, []):
		return 0.5
	if glass_id in UNIVERSAL:
		return 0.5
	return 0.0   # a real mismatch (e.g. a Pilsner glass for a Stout)

## True if this glass is the ideal pairing (used for the +tip / +patience bonuses).
static func is_ideal(glass_id: String, served_style: String) -> bool:
	return _base(glass_id) in IDEAL.get(StyleSimilarity.family_of(served_style), [])

# Wrong-glass penalty multiplier per borough (CustomerBase.Borough order).
# From the doc's Glass × Borough matrix: Crystal Oasis is harshest (~−20% vs the
# −10% base), Vista Point cares about tradition, Clonewood/Maple are forgiving.
const BOROUGH_STRICTNESS := {
	0: 0.6,   # Maple Meadows — forgiving early (wants Tulip once available)
	1: 1.2,   # The Heights — craft-savvy, notices glassware
	2: 0.7,   # Clonewood — happy with a pint
	3: 1.3,   # Vista Point — English tradition, wrong glass stings
	4: 2.0,   # Crystal Oasis — wealthy, highest expectations (~−20%)
}

## How harshly a borough judges a wrong glass (1.0 = base). Serve loop multiplies
## the negative part of the glass adjustment by this.
static func borough_strictness(borough: int) -> float:
	return float(BOROUGH_STRICTNESS.get(borough, 1.0))
