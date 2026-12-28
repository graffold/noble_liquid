# style_similarity.gd — static helper (no autoload needed; use StyleSimilarity.xxx)
#
# Groups beer styles into FAMILIES and measures how "far apart" two styles are,
# so a customer can accept a substitute when their exact style isn't on tap —
# happier the closer the substitute is.
#
# Penalty scale (FORGIVING, per design):
#   exact style on tap ........  0
#   same family (diff style) .. -10
#   1 family step away ........ -25
#   2 family steps ............ -40
#   3 family steps (far) ...... -50   (customer still accepts grudgingly)
class_name StyleSimilarity

# ── Style → family ────────────────────────────────────────────────────────────
const FAMILY := {
	# Hoppy
	"ipa": "hoppy", "dipa": "hoppy", "hazy_ipa": "hoppy", "neipa": "hoppy",
	"session_ipa": "hoppy", "pale_ale": "hoppy", "apa": "hoppy",
	# Crisp / light
	"pilsner": "crisp", "lager": "crisp", "kolsch": "crisp", "wheat": "crisp",
	"hefeweizen": "crisp", "blonde": "crisp", "cream_ale": "crisp", "helles": "crisp",
	"witbier": "crisp",   # matches "Belgian Witbier" below
	"hard_seltzer": "crisp",
	# Malty / dark
	"stout": "dark", "porter": "dark", "brown_ale": "dark",
	"imperial_stout": "dark", "schwarzbier": "dark", "rauchbier": "dark",
	# Big / strong
	"barleywine": "strong", "belgian_quad": "strong", "tripel": "strong",
	"dubbel": "strong", "wee_heavy": "strong", "old_ale": "strong", "doppelbock": "strong",
	# Farmhouse
	"farmhouse": "farmhouse", "saison": "farmhouse", "belgian_pale": "farmhouse",
	"biere_de_garde": "farmhouse",
	# Sour / funky
	"sour": "sour", "gose": "sour", "kettle_sour": "sour", "wild_ale": "sour",
	"berliner": "sour", "lambic": "sour", "fruited_sour": "sour",
}

# ── Display names → family ────────────────────────────────────────────────────
# Beers on tap carry BeerStyleDatabase DISPLAY names ("American Pale Ale") while
# customers order SHORT keys ("ipa"). family_of() accepts both, so a served
# display-name beer lands in the right family instead of "other" (which used to
# score every pint as the most-wrong style and starve family reputation).
const DISPLAY_FAMILY := {
	# Hoppy
	"American Pale Ale": "hoppy", "American IPA": "hoppy", "Double IPA": "hoppy",
	"New England IPA": "hoppy", "Milkshake IPA": "hoppy", "English IPA": "hoppy",
	"English Pale Ale": "hoppy", "Wet-Hopped IPA": "hoppy",
	# Crisp / light lagers & ales
	"American Light Lager": "crisp", "American Lager": "crisp", "Helles Lager": "crisp",
	"Pilsner (German)": "crisp", "Märzen": "crisp", "Czech Pale Lager": "crisp",
	"Czech Amber Lager": "crisp", "Irish Amber Lager": "crisp", "Kölsch": "crisp", "American Wheat": "crisp",
	"Blonde Ale": "crisp", "Cream Ale": "crisp", "Hefeweizen": "crisp", "Belgian Witbier": "crisp",
	"Hard Seltzer": "crisp",
	# Dark / malty
	"American Stout": "dark", "American Porter": "dark", "English Porter": "dark",
	"Oatmeal Stout": "dark", "Pastry Stout": "dark", "Barrel-Aged Stout": "dark",
	"Dry Irish Stout": "dark", "American Brown Ale": "dark", "American Amber Ale": "dark",
	"Czech Dark Lager": "dark", "Irish Red Ale": "dark",
	# English bitters sit with the ambers (malt-balanced)
	"Ordinary Bitter": "dark", "Best Bitter": "dark", "ESB": "dark",
	# Big / strong
	"American Barleywine": "strong", "English Barleywine": "strong", "Old Ale": "strong",
	"Belgian Dubbel": "strong", "Belgian Tripel": "strong", "Belgian Dark Strong": "strong",
	"Winter Warmer": "strong",
	# Farmhouse
	"Saison": "farmhouse",
	# Sour
	"American Sour (Kettle Sour)": "sour", "Fruited Sour": "sour", "Berliner Weisse": "sour",
	"Gose": "sour", "Barrel-Aged Sour": "sour",
}

# ── Family distance matrix (symmetric, 0 = same) ──────────────────────────────
const DIST := {
	"hoppy":     {"hoppy": 0, "crisp": 2, "dark": 3, "strong": 2, "farmhouse": 1, "sour": 3},
	"crisp":     {"hoppy": 2, "crisp": 0, "dark": 2, "strong": 2, "farmhouse": 1, "sour": 2},
	"dark":      {"hoppy": 3, "crisp": 2, "dark": 0, "strong": 1, "farmhouse": 2, "sour": 3},
	"strong":    {"hoppy": 2, "crisp": 2, "dark": 1, "strong": 0, "farmhouse": 1, "sour": 3},
	"farmhouse": {"hoppy": 1, "crisp": 1, "dark": 2, "strong": 1, "farmhouse": 0, "sour": 2},
	"sour":      {"hoppy": 3, "crisp": 2, "dark": 3, "strong": 3, "farmhouse": 2, "sour": 0},
}

# Satisfaction penalty per family-distance step (index 0..3). Forgiving scale.
const FAMILY_PENALTY := [-10.0, -25.0, -40.0, -50.0]

# ── Demand progression ───────────────────────────────────────────────────────
# Early game (new brewery, 1–2 taps) → customers are forgiving and only ask for a
# FAMILY ("something hoppy"). As the brewery matures they ask for exact STYLES and
# judge substitutions harder. Demand 0.0 (new) → 1.0 (established), driven by level.
const DEMAND_MAX_LEVEL := 8

## Brewery "demand level" 0..1 from the brewer's level. Higher = pickier customers.
static func demand_from_level(level: int) -> float:
	return clampf(float(level - 1) / float(DEMAND_MAX_LEVEL - 1), 0.0, 1.0)

## Style demand from Brewery Reputation (0-100) instead of the old, never-used
## XPSystem level. Retired XPSystem; BreweryReputation.overall is now the single
## source of "how established is this brewery" (see customer_base.gd).
## ~0 for an unknown brewery (customers just want "a beer"), ~1.0 once you're a
## known Destination (regulars know exactly what they want from you).
static func demand_from_reputation(reputation: float) -> float:
	return clampf(reputation / 100.0, 0.0, 1.0)

## Probability this customer asks for an EXACT style (vs just a family).
## ~0 early, ~1 once established.
static func asks_for_exact_style(demand: float) -> bool:
	return randf() < demand

const FAMILY_DISPLAY := {
	"hoppy": "something hoppy", "crisp": "a crisp lager",
	"dark": "something dark", "strong": "a big beer",
	"farmhouse": "a farmhouse ale", "sour": "a sour",
}

static func family_display(family: String) -> String:
	return FAMILY_DISPLAY.get(family, "a beer")

## Satisfaction penalty (<= 0) for an ORDER, accounting for demand level.
## - If they ordered a FAMILY (want_exact=false): in-family is free; cross-family
##   penalty is softened by low demand.
## - If they ordered a STYLE (want_exact=true): same family wrong style stings more
##   as demand rises; cross-family uses the full distance penalty × leniency.
static func order_penalty(target: String, served: String, demand: float, want_exact: bool) -> float:
	if served == target:
		return 0.0
	var same_family := family_of(target) == family_of(served)
	if not want_exact:
		# Asked for a family: anything in-family is perfect.
		if same_family:
			return 0.0
		# Wrong family — soft early, full late.
		return substitution_penalty(target, served) * lerpf(0.4, 1.0, demand)
	# Asked for an exact style.
	if same_family:
		return lerpf(0.0, FAMILY_PENALTY[0], demand)   # 0 early → -10 once picky
	return substitution_penalty(target, served) * lerpf(0.5, 1.0, demand)

static func family_of(style: String) -> String:
	return FAMILY.get(style, DISPLAY_FAMILY.get(style, "other"))

static func family_distance(a: String, b: String) -> int:
	var fa := family_of(a)
	var fb := family_of(b)
	if fa == "other" or fb == "other":
		return 3   # unknown styles treated as far
	if fa == fb:
		return 0
	return int(DIST.get(fa, {}).get(fb, 3))

## Satisfaction penalty (<= 0) for serving `served` to someone who wanted `wanted`.
static func substitution_penalty(wanted: String, served: String) -> float:
	if wanted == served:
		return 0.0
	var d := family_distance(wanted, served)
	if family_of(wanted) == family_of(served):
		return FAMILY_PENALTY[0]   # same family, different style
	return FAMILY_PENALTY[clampi(d, 0, 3)]

## From the styles currently on tap, returns the BEST match for `wanted` as
## { "style": String, "penalty": float, "distance": int }, or {} if tap is empty.
static func best_substitute(wanted: String, on_tap: Array) -> Dictionary:
	var best := {}
	for s in on_tap:
		var style := str(s)
		var pen := substitution_penalty(wanted, style)
		if best.is_empty() or pen > best["penalty"]:   # higher (closer to 0) is better
			best = { "style": style, "penalty": pen, "distance": family_distance(wanted, style) }
	return best
