# flavor_assignments.gd
# ─────────────────────────────────────────────────────────────────────────────
# Maps each INGREDIENT (malt or hop) to the flavor note(s) it contributes and
# at what relative strength. This is the bridge between the ingredient
# databases (GrainDatabase / HopDatabase) and the flavor note registry
# (FlavorDatabase).
#
# A contribution is { "note": <FlavorDatabase key>, "weight": float }.
#   weight is the note's RELATIVE strength FROM THAT INGREDIENT (0–1). It is
#   later scaled by how much of the ingredient is used and (for hops) by the
#   addition step, to produce the perceived intensity in the final beer.
#
# Malt assignments are authored explicitly (intensity reflects malt colour /
# kilning — a C-10 and a C-120 both give caramel-family notes but at very
# different strengths). Hop assignments are derived from the hop's category
# string ("Citrus/Tropical", "Dank/Pine"…): first note is primary, second is
# secondary.
class_name FlavorAssignments

## Named relative-strength tiers for malt notes.
const FOUNDATION := 0.0   # clean base malt — contributes no perceivable note
const MILD       := 0.25
const LIGHT      := 0.40
const MEDIUM     := 0.65
const STRONG     := 1.00

## Hop primary / secondary note weights (used by the category-string fallback).
const HOP_PRIMARY   := 1.00
const HOP_SECONDARY := 0.60

## Authored-profile dominance tiers. A hop's DOMINANT note carries full weight;
## supporting notes fall off, so the dominant note passes through breeding and
## shows in the beer far more strongly than a subtle one.
const NN_DOMINANT := 1.00
const NN_STRONG   := 0.65
const NN_SUPPORT  := 0.40
const NN_SUBTLE   := 0.25

# ── Malt → notes (keyed by GrainDatabase display_name) ──────────────────────
# Base malts are mostly pure foundation; the three genuinely flavorful ones
# (Maris Otter / Vienna / Munich) carry a mild-to-medium note.
static var _malt: Dictionary = {
	# Base malts
	"American 2-Row":  [],
	"Winter 2-Row":    [],
	"Pale Ale Malt":   [],
	"Pilsner Malt":    [],
	"Wheat Malt":      [],
	"Rye Malt":        [],
	"Maris Otter":     [{"note": "biscuit", "weight": MILD}],
	"Vienna Malt":     [{"note": "toast",   "weight": MILD}],
	"Munich Light":    [{"note": "malty",   "weight": MILD}],
	"Munich Dark":     [{"note": "malty",   "weight": MEDIUM}],
	# Crystal / caramel
	"C-10":  [{"note": "caramel", "weight": LIGHT}],
	"C-20":  [{"note": "caramel", "weight": LIGHT},   {"note": "honey",  "weight": LIGHT}],
	"C-40":  [{"note": "toffee",  "weight": MEDIUM},  {"note": "caramel","weight": MEDIUM}],
	"C-60":  [{"note": "caramel", "weight": MEDIUM}],
	"C-80":  [{"note": "caramel", "weight": STRONG},  {"note": "raisin", "weight": LIGHT}],
	"C-120": [{"note": "burnt_sugar", "weight": STRONG}, {"note": "dark_fruit", "weight": MEDIUM}],
	# Roasted
	"Chocolate Malt": [{"note": "chocolate", "weight": MEDIUM}, {"note": "roast", "weight": MEDIUM}],
	"Black Patent":   [{"note": "roast", "weight": STRONG}],
	"Roasted Barley": [{"note": "coffee", "weight": STRONG}, {"note": "roast", "weight": MEDIUM}],
	"Carafa I":       [{"note": "roast", "weight": MEDIUM}],
	"Carafa II":      [{"note": "roast", "weight": MEDIUM}],
	"Carafa III":     [{"note": "roast", "weight": STRONG}],
	# Specialty
	"Victory Malt":    [{"note": "biscuit", "weight": MEDIUM}, {"note": "nutty", "weight": MEDIUM}],
	"Biscuit Malt":    [{"note": "toast", "weight": MEDIUM},   {"note": "biscuit", "weight": MEDIUM}],
	"Aromatic Malt":   [{"note": "malty", "weight": STRONG}],
	"Honey Malt":      [{"note": "honey", "weight": STRONG}],
	"Melanoidin Malt": [{"note": "malty", "weight": STRONG}],
	"Special B":       [{"note": "raisin", "weight": STRONG}, {"note": "dark_fruit", "weight": STRONG}],
	"Carapils":        [],
	"Flaked Oats":     [{"note": "creamy", "weight": MEDIUM}],
	"Flaked Corn":     [{"note": "corn", "weight": MEDIUM}],
	"Flaked Rice":     [{"note": "crisp", "weight": MEDIUM}],
	"Acidulated Malt": [{"note": "tart", "weight": MEDIUM}],
}

## Notes contributed by a malt, by display name.
## Returns Array of { "note", "weight" }; empty for pure-foundation malts.
static func malt_notes(display_name: String) -> Array:
	return _malt.get(display_name, [])

# ── Hop → authored note profiles (keyed by HopDatabase display_name) ─────────
# Real hops get up to 4 notes with a clear DOMINANT note (weight 1.0) plus
# supporting/subtle notes. Weights use the NN_* dominance tiers. Any hop not in
# this table falls back to deriving 1–2 notes from its category string.
static func _n(note: String, w: float) -> Dictionary:
	return { "note": note, "weight": w }

static var _hop: Dictionary = {
	# ── Citrus / Tropical ──────────────────────────────────────────────
	"Citra":            [_n("citrus", NN_DOMINANT), _n("tropical", NN_STRONG), _n("lime", NN_SUPPORT), _n("mango", NN_SUBTLE)],
	"Mosaic":           [_n("tropical", NN_DOMINANT), _n("berry", NN_STRONG), _n("citrus", NN_SUPPORT), _n("stonefruit", NN_SUBTLE)],
	"Galaxy":           [_n("tropical", NN_DOMINANT), _n("citrus", NN_STRONG), _n("stonefruit", NN_SUPPORT), _n("pineapple", NN_SUBTLE)],
	"Amarillo":         [_n("orange", NN_DOMINANT), _n("citrus", NN_STRONG), _n("floral", NN_SUPPORT)],
	"Cascade":          [_n("citrus", NN_DOMINANT), _n("floral", NN_STRONG), _n("stonefruit", NN_SUPPORT)],
	"Centennial":       [_n("citrus", NN_DOMINANT), _n("floral", NN_STRONG), _n("lemon", NN_SUPPORT)],
	"El Dorado":        [_n("tropical", NN_DOMINANT), _n("pineapple", NN_STRONG), _n("stonefruit", NN_SUPPORT), _n("fruit", NN_SUBTLE)],
	"Azacca":           [_n("tropical", NN_DOMINANT), _n("citrus", NN_STRONG), _n("mango", NN_SUPPORT), _n("pineapple", NN_SUBTLE)],
	"Motueka":          [_n("lime", NN_DOMINANT), _n("citrus", NN_STRONG), _n("floral", NN_SUPPORT), _n("tropical", NN_SUBTLE)],
	"Nelson Sauvin":    [_n("white_wine", NN_DOMINANT), _n("tropical", NN_STRONG), _n("stonefruit", NN_SUPPORT), _n("lime", NN_SUBTLE)],
	"Riwaka":           [_n("citrus", NN_DOMINANT), _n("tropical", NN_STRONG), _n("lime", NN_SUPPORT)],
	"Sabro":            [_n("coconut", NN_DOMINANT), _n("tropical", NN_STRONG), _n("citrus", NN_SUPPORT), _n("stonefruit", NN_SUBTLE)],
	"Idaho 7":          [_n("citrus", NN_DOMINANT), _n("pineapple", NN_STRONG), _n("tropical", NN_SUPPORT), _n("pine", NN_SUBTLE)],
	"Mandarina Bavaria":[_n("orange", NN_DOMINANT), _n("citrus", NN_STRONG), _n("fruit", NN_SUPPORT)],
	"Huell Melon":      [_n("melon", NN_DOMINANT), _n("strawberry", NN_STRONG), _n("fruit", NN_SUPPORT)],
	"Lemon Drop":       [_n("lemon", NN_DOMINANT), _n("citrus", NN_STRONG), _n("melon", NN_SUPPORT)],
	"Strata":           [_n("tropical", NN_DOMINANT), _n("berry", NN_STRONG), _n("dank", NN_SUPPORT), _n("citrus", NN_SUBTLE)],
	"HBC 586":          [_n("mango", NN_DOMINANT), _n("tropical", NN_STRONG), _n("fruit", NN_SUPPORT)],
	"HBC 630":          [_n("berry", NN_DOMINANT), _n("stonefruit", NN_STRONG), _n("fruit", NN_SUPPORT)],
	"Vista":            [_n("citrus", NN_DOMINANT), _n("floral", NN_STRONG), _n("melon", NN_SUPPORT), _n("berry", NN_SUBTLE)],
	"Cashmere":         [_n("citrus", NN_DOMINANT), _n("melon", NN_STRONG), _n("lemon", NN_SUPPORT), _n("fruit", NN_SUBTLE)],
	"Belma":            [_n("strawberry", NN_DOMINANT), _n("melon", NN_STRONG), _n("fruit", NN_SUPPORT), _n("citrus", NN_SUBTLE)],
	"Idaho Gem":        [_n("stonefruit", NN_DOMINANT), _n("fruit", NN_STRONG), _n("berry", NN_SUPPORT), _n("citrus", NN_SUBTLE)],

	# ── Noble / Noble-adjacent ─────────────────────────────────────────
	"Hallertau Mittelfrüh":[_n("floral", NN_DOMINANT), _n("herbal", NN_STRONG), _n("spicy", NN_SUPPORT)],
	"Tettnang":         [_n("floral", NN_DOMINANT), _n("spicy", NN_STRONG), _n("herbal", NN_SUPPORT)],
	"Saaz":             [_n("spicy", NN_DOMINANT), _n("herbal", NN_STRONG), _n("earthy", NN_SUPPORT), _n("floral", NN_SUBTLE)],
	"Spalt":            [_n("floral", NN_DOMINANT), _n("spicy", NN_STRONG), _n("herbal", NN_SUPPORT)],
	"Hersbrucker":      [_n("floral", NN_DOMINANT), _n("herbal", NN_STRONG), _n("fruit", NN_SUPPORT)],
	"Liberty":          [_n("floral", NN_DOMINANT), _n("spicy", NN_STRONG), _n("citrus", NN_SUPPORT)],
	"Crystal":          [_n("floral", NN_DOMINANT), _n("spicy", NN_STRONG), _n("wood", NN_SUPPORT)],
	"Mt. Hood":         [_n("floral", NN_DOMINANT), _n("spicy", NN_STRONG), _n("herbal", NN_SUPPORT)],
	"Sterling":         [_n("herbal", NN_DOMINANT), _n("spicy", NN_STRONG), _n("citrus", NN_SUPPORT), _n("floral", NN_SUBTLE)],
	"Vanguard":         [_n("floral", NN_DOMINANT), _n("herbal", NN_STRONG), _n("wood", NN_SUPPORT)],
	"Tradition":        [_n("spicy", NN_DOMINANT), _n("floral", NN_STRONG), _n("herbal", NN_SUPPORT)],
	"Ultra":            [_n("floral", NN_DOMINANT), _n("spicy", NN_STRONG), _n("honey", NN_SUPPORT)],

	# ── English / Earthy ───────────────────────────────────────────────
	"Willamette":       [_n("floral", NN_DOMINANT), _n("earthy", NN_STRONG), _n("spicy", NN_SUPPORT), _n("fruit", NN_SUBTLE)],
	"Fuggle":           [_n("earthy", NN_DOMINANT), _n("wood", NN_STRONG), _n("floral", NN_SUPPORT), _n("mint", NN_SUBTLE)],
	"East Kent Goldings":[_n("honey", NN_DOMINANT), _n("floral", NN_STRONG), _n("earthy", NN_SUPPORT), _n("spicy", NN_SUBTLE)],
	"Styrian Goldings": [_n("floral", NN_DOMINANT), _n("earthy", NN_STRONG), _n("spicy", NN_SUPPORT), _n("citrus", NN_SUBTLE)],

	# ── Bittering workhorses ───────────────────────────────────────────
	"Perle":            [_n("herbal", NN_DOMINANT), _n("spicy", NN_STRONG), _n("floral", NN_SUPPORT), _n("mint", NN_SUBTLE)],
	"Magnum":           [_n("herbal", NN_DOMINANT), _n("spicy", NN_SUPPORT)],
	"Northern Brewer":  [_n("mint", NN_DOMINANT), _n("wood", NN_STRONG), _n("earthy", NN_SUPPORT), _n("pine", NN_SUBTLE)],
	"Cluster":          [_n("floral", NN_DOMINANT), _n("earthy", NN_STRONG), _n("fruit", NN_SUPPORT), _n("spicy", NN_SUBTLE)],

	# ── Dank / Resin / Pine ────────────────────────────────────────────
	"Simcoe":           [_n("pine", NN_DOMINANT), _n("dank", NN_STRONG), _n("citrus", NN_SUPPORT), _n("stonefruit", NN_SUBTLE)],
	"Chinook":          [_n("pine", NN_DOMINANT), _n("resin", NN_STRONG), _n("spicy", NN_SUPPORT), _n("citrus", NN_SUBTLE)],
	"Columbus (CTZ)":   [_n("dank", NN_DOMINANT), _n("resin", NN_STRONG), _n("herbal", NN_SUPPORT), _n("citrus", NN_SUBTLE)],
	"Warrior":          [_n("resin", NN_DOMINANT), _n("dank", NN_STRONG), _n("pine", NN_SUPPORT), _n("citrus", NN_SUBTLE)],
	"Summit":           [_n("dank", NN_DOMINANT), _n("orange", NN_STRONG), _n("earthy", NN_SUPPORT)],
	"Bravo":            [_n("resin", NN_DOMINANT), _n("fruit", NN_STRONG), _n("floral", NN_SUPPORT)],
	"Apollo":           [_n("dank", NN_DOMINANT), _n("resin", NN_STRONG), _n("citrus", NN_SUPPORT), _n("herbal", NN_SUBTLE)],
	"Nugget":           [_n("herbal", NN_DOMINANT), _n("dank", NN_STRONG), _n("pine", NN_SUPPORT), _n("spicy", NN_SUBTLE)],
	"Comet":            [_n("citrus", NN_DOMINANT), _n("dank", NN_STRONG), _n("earthy", NN_SUPPORT), _n("pine", NN_SUBTLE)],
	"Galena":           [_n("earthy", NN_DOMINANT), _n("dank", NN_STRONG), _n("berry", NN_SUPPORT), _n("spicy", NN_SUBTLE)],
	"Ekuanot":          [_n("tropical", NN_DOMINANT), _n("herbal", NN_STRONG), _n("citrus", NN_SUPPORT), _n("melon", NN_SUBTLE)],
}

## Notes contributed by a hop. Uses the authored profile if present (rich 3–4
## notes with a dominant note), else derives 1–2 notes from the category string.
static func hop_notes(display_name: String) -> Array:
	if _hop.has(display_name):
		return _hop[display_name].duplicate(true)
	var hop = HopDatabase.get_hop_by_display(display_name)
	if hop == null:
		return []
	return hop_notes_from_category(hop.category)

## Parse a "Primary/Secondary" category string into weighted note contributions.
static func hop_notes_from_category(category: String) -> Array:
	var out: Array = []
	var tokens := category.split("/", false)
	for i in range(tokens.size()):
		var key := FlavorDatabase.resolve_token(tokens[i])
		if key == "":
			continue
		var w := HOP_PRIMARY if i == 0 else HOP_SECONDARY
		out.append({"note": key, "weight": w})
	return out

# ── Yeast → ester / phenol notes ────────────────────────────────────────────
# A yeast's character (esters, phenols) is authored on each YeastDatabase.Yeast
# (flavor_notes + temp_sensitivity). How strongly it shows depends on how far
# the fermentation temperature sits from that strain's clean reference temp:
# warmer = more banana / spice, cooler = cleaner. A hefe fermented hot is all
# banana; the same yeast run cold is far more restrained.
const YEAST_TEMP_SLOPE := 0.05   # fractional change per °F away from clean temp
const YEAST_TEMP_MIN   := 0.35   # floor — a cold ferment never fully mutes it
const YEAST_TEMP_MAX   := 1.8    # ceiling — a runaway warm ferment caps out

## Notes contributed by a yeast at a given fermentation temperature.
## Pass ferment_temp_f < 0 (the default) for the strain's clean baseline —
## useful for a recipe-time preview before a ferment temperature is set.
static func yeast_notes(display_name: String, ferment_temp_f: float = -1.0) -> Array:
	var y = YeastDatabase.get_yeast_by_display(display_name)
	if y == null or y.flavor_notes.is_empty():
		return []
	var factor := 1.0
	if ferment_temp_f >= 0.0 and y.temp_sensitivity > 0.0:
		var delta: float = ferment_temp_f - y.pitch_temp_f
		factor = clampf(1.0 + delta * YEAST_TEMP_SLOPE * y.temp_sensitivity, YEAST_TEMP_MIN, YEAST_TEMP_MAX)
	var out: Array = []
	for c in y.flavor_notes:
		out.append({"note": c["note"], "weight": float(c["weight"]) * factor})
	return out
