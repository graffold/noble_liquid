# sour_beer.gd — quick sours: kettle sours, "fake" sours, and the fruit that goes in them.
#
# KETTLE SOUR  mash in, cover the mash, leave it about a day. Bacteria on the grain
#              (Lactobacillus) turn sugar into lactic acid and the pH falls. The boil
#              then kills them, so the clean tanks stay clean.
# FAKE SOUR    no waiting: pour lactic acid into the boil kettle. acid_oz() works out
#              how much this wort needs to reach the pH you want.
# FRUIT        goes in cold side (the fermenter). THE HUNT: when the beer finishes at the
#              same °Plato as the fruit's own sugar (its Brix), it tastes like biting into
#              the ripe fruit, and scores a bonus. Very sweet fruit (20 °P and up: cherry,
#              mango, persimmon…) aims for HALF its sugar, or the beer would be syrup. Lactose (sugar yeast can't eat) in the
#              boil kettle is how a brewer lifts the final gravity that high.
#
# All pure maths and tuning numbers — the menus, tank and scoring call into here.
class_name SourBeer

# ── pH ───────────────────────────────────────────────────────────────────────
const WORT_PH := 5.2          # ordinary wort, before any souring
const CLEAN_BEER_PH := 4.4    # an ordinary finished beer
const TARGET_PH := 3.4        # a classic quick sour
const SOUR_LOW := 3.1         # below this it's harsh
const SOUR_HIGH := 3.6        # above this it's only tart
const MIN_PH := 3.0           # as far as the lactic acid menu goes

## Styles that are meant to be sour (BeerStyleDatabase names).
const SOUR_STYLES := ["American Sour (Kettle Sour)", "Fruited Sour", "Berliner Weisse", "Gose", "Barrel-Aged Sour"]

static func is_sour_style(style: String) -> bool:
	return style in SOUR_STYLES

# ── Kettle sour: hours under the cover → pH ──────────────────────────────────
const SOUR_LAG_H := 4.0       # the bacteria wake up first
const SOUR_FLOOR_PH := 3.2    # they stop themselves about here
const SOUR_RATE_H := 9.0      # smaller = faster
const SOUR_DAY_H := 24.0      # "about a day" (progress bar)
const SOUR_TOO_LONG_H := 48.0 # past two days it starts turning to vinegar

static func ph_after_hours(hours: float) -> float:
	var h: float = maxf(hours - SOUR_LAG_H, 0.0)
	return SOUR_FLOOR_PH + (WORT_PH - SOUR_FLOOR_PH) * exp(-h / SOUR_RATE_H)

## 0 up to two days, then climbs to 1 over the next two.
static func vinegar_after_hours(hours: float) -> float:
	return clampf((hours - SOUR_TOO_LONG_H) / 48.0, 0.0, 1.0)

# ── Fake sour: how much lactic acid ──────────────────────────────────────────
# Wort resists a pH change (it's a "buffer"), and stronger wort resists more. Lactic
# acid is also weak: near pH 3.4 only about a quarter of it does any work.
#   acid (mmol per litre) = (buffer × pH drop + free H+) ÷ share of the acid at work
const LACTIC_VAR := "lactic_acid_oz"   # IngredientInventory, fl oz
const LACTIC_PKA := 3.86
const LACTIC_MOL_PER_L := 11.8         # 88% food-grade lactic acid
const BUFFER_12P := 7.0                # mmol per litre per pH, for a 12 °P wort
const L_PER_BBL := 117.35
const ML_PER_OZ := 29.57

## Total lactic acid (mmol/L) it takes to bring plain wort down to `ph`.
static func acid_mmol(ph: float, plato: float) -> float:
	if ph >= WORT_PH:
		return 0.0
	var buffer: float = BUFFER_12P * maxf(plato, 1.0) / 12.0
	var free_h: float = (pow(10.0, -ph) - pow(10.0, -WORT_PH)) * 1000.0
	var at_work: float = 1.0 / (1.0 + pow(10.0, LACTIC_PKA - ph))
	return (buffer * (WORT_PH - ph) + free_h) / at_work

## Fl oz of 88% lactic acid to take `bbl` of wort from one pH to another. Counts the acid
## already there, so a half-soured mash only needs topping up.
static func acid_oz(bbl: float, plato: float, from_ph: float, to_ph: float) -> float:
	var mmol: float = maxf(acid_mmol(to_ph, plato) - acid_mmol(from_ph, plato), 0.0)
	return mmol * bbl * L_PER_BBL / LACTIC_MOL_PER_L / ML_PER_OZ

## The recipe's batch size (BBL). "bbl" is only set at knockout, so read the estimate first.
static func recipe_bbl(recipe: Dictionary, fallback: float) -> float:
	if recipe.has("bbl"):
		return float(recipe["bbl"])
	var v: float = str(recipe.get("est_volume", "")).to_upper().replace("BBL", "").strip_edges().to_float()
	return v if v > 0.0 else fallback

## Lactic acid poured into the boil kettle: sets the brew's new pH. `kettle_share` keeps
## track of how much of the sourness came from the mash (rounder) or the jug (sharper).
static func apply_lactic(recipe: Dictionary, plato: float, to_ph: float, oz: float) -> void:
	var from_ph: float = float(recipe.get("beer_ph", WORT_PH))
	var from_mash: float = acid_mmol(from_ph, plato) * float(recipe.get("kettle_share", 0.0))
	recipe["beer_ph"] = to_ph
	recipe["kettle_share"] = from_mash / maxf(acid_mmol(to_ph, plato), 0.001)
	recipe["lactic_oz"] = float(recipe.get("lactic_oz", 0.0)) + oz

# ── What sourness tastes like ────────────────────────────────────────────────
## Notes for a soured beer. A jug of acid is plain tart; a soured mash brings its own.
static func sour_notes(ph: float, kettle_share: float, vinegar: float = 0.0) -> Dictionary:
	var s: float = clampf((4.2 - ph) / 0.8, 0.0, 1.2)
	return {"tart": s * 0.7, "yogurt": s * 0.35 * kettle_share, "green_apple": s * 0.3 * kettle_share,
			"vinegar": vinegar * 0.6}

static func method_text(d: Dictionary) -> String:
	var k: float = float(d.get("kettle_share", 0.0))
	if k > 0.95:
		return "kettle soured"
	return "kettle soured + lactic acid" if k > 0.05 else "lactic acid"

static func is_soured(d: Dictionary) -> bool:
	return d.has("kettle_share")

# ── Lactose ──────────────────────────────────────────────────────────────────
const LACTOSE_VAR := "lactose_lbs"     # IngredientInventory

## Unfermentable sugar in the wort: OG and FG climb together, ABV hardly moves.
static func lactose_blend(bbl: float, og: float, fg: float, lbs: float) -> Dictionary:
	return _blend(bbl, og, fg, lbs, lbs, 0.0)

static func lactose_notes(lbs: float, bbl: float) -> Dictionary:
	return {"creamy": minf(lbs / maxf(bbl, 0.1) / 20.0, 1.0) * 0.5}

# ── Fruit ────────────────────────────────────────────────────────────────────
const FRUIT_FULL_RATE := 15.0          # lb per bbl for the full fruit flavor (~½ lb a gallon)
const FRUIT_FERMENTABLE := 0.95
const FRUIT_AROMA_FERMENTING := 0.7    # busy yeast blows some of the aroma off

## Fruit → flavor note (FlavorDatabase). Anything not listed reads as plain "fruit".
const FRUIT_NOTE := {
	"strawberry": "strawberry", "serviceberry": "berry", "mulberry": "berry", "rhubarb": "green_apple",
	"cherry": "stonefruit", "blackberry": "berry", "black_raspberry": "berry", "plum": "dark_fruit",
	"blueberry": "berry", "apple": "green_apple", "crabapple": "green_apple", "pear": "white_grape",
	"wild_grape": "red_wine", "elderberry": "berry", "pawpaw": "tropical", "persimmon": "stonefruit",
	"banana": "banana", "pineapple": "pineapple", "mango": "mango", "papaya": "tropical",
	"passion_fruit": "tropical", "guava": "tropical", "fig": "raisin", "orange": "orange", "lemon": "lemon",
	"peach": "stonefruit", "apricot": "stonefruit",
}

## Fruit that can go in a beer: anything with juice (not flowers, honey or cane).
static func fruit_keys() -> Array:
	return FruitDB.FRUITS.keys().filter(func(k):
		return float(FruitDB.def(k).get("juice", 0.0)) > 0.0 and not (k in ["honey", "sugarcane", "agave"]))

## Beer + fruit → {og, fg, abv}. While the yeast is working it eats the fruit's sugar (drier,
## stronger). Once it's done the sugar stays in the beer, pulling the FG toward the fruit's Brix.
static func fruit_blend(bbl: float, og: float, fg: float, key: String, lbs: float, fermenting: bool) -> Dictionary:
	var juice: float = lbs * float(FruitDB.def(key).get("juice", 0.0))
	return _blend(bbl, og, fg, juice, juice * FruitDB.brix(key) / 100.0, FRUIT_FERMENTABLE if fermenting else 0.0)

## Weigh the sugar in and work the gravities out again (wort lb = bbl × 31 gal × 8.34 × SG).
static func _blend(bbl: float, og: float, fg: float, added_lb: float, sugar_lb: float, fermentable: float) -> Dictionary:
	var wort_lb: float = maxf(bbl, 0.1) * 31.0 * 8.34 * (1.0 + og / 259.0)
	var total: float = wort_lb + added_lb
	var fg2: float = (wort_lb * fg / 100.0 + sugar_lb * (1.0 - fermentable)) * 100.0 / total
	var og2: float = (wort_lb * og / 100.0 + sugar_lb) * 100.0 / total
	return {"og": og2, "fg": fg2, "abv": (og2 - fg2) * 0.516}

const HIGH_SUGAR_BRIX := 20.0          # fruit this sweet or sweeter…
const HIGH_SUGAR_AIM := 0.5            # …aims for half its own sugar

## The final gravity to hunt for with one fruit.
static func aim_for(key: String) -> float:
	var brix: float = FruitDB.brix(key)
	return brix * HIGH_SUGAR_AIM if brix >= HIGH_SUGAR_BRIX else brix

## The gravity to hunt for with all the fruit in the beer, mixed by juice. -1 = no fruit.
static func fruit_aim(d: Dictionary) -> float:
	if Seltzer.is_seltzer(d):      # stays dry: its hunt is how much flavor (Seltzer.check)
		return -1.0
	var juice: float = float(d.get("fruit_juice_lbs", 0.0))
	return float(d.get("fruit_aim_lbs", 0.0)) / juice * 100.0 if juice > 0.0 else -1.0

# ── Scoring (points in BeerQualityCalculator's total) ────────────────────────
const SOUR_PTS := 1.5           # a sour style at a proper sour pH…
const KETTLE_PTS := 1.0         # …and this much more if the mash did the work
const WRONG_PH_PTS := 6.0       # a sour that isn't sour / a clean beer that is
const FRUIT_MATCH_PTS := 2.0    # FG hits the fruit's aim (and as much again in SourFinish)
const FRUIT_PERFECT_GAP := 0.5  # within this many °P counts as perfect
const FRUIT_MAX_GAP := 3.0      # no bonus from here out

## `ph` < 0 = never measured (older beers, staff brews): no points either way.
static func acid_adj(ph: float, kettle_share: float, style: String) -> float:
	if ph < 0.0 or style == Seltzer.STYLE:      # a sugar wash is acidic on its own
		return 0.0
	if not is_sour_style(style):
		return -WRONG_PH_PTS * clampf((4.1 - ph) / 0.7, 0.0, 1.0)
	var best: float = SOUR_PTS + KETTLE_PTS * clampf(kettle_share, 0.0, 1.0)
	if ph < SOUR_LOW:
		return best - (SOUR_LOW - ph) * 40.0
	if ph <= SOUR_HIGH:
		return best
	if ph <= 4.0:
		return best * (4.0 - ph) / (4.0 - SOUR_HIGH)
	return -WRONG_PH_PTS * clampf((ph - 4.0) / 0.3, 0.0, 1.0)

## 0–1: how close the final gravity is to the fruit's aim.
static func fruit_match(fg: float, aim: float) -> float:
	if aim < 0.0 or fg < 0.0:
		return 0.0
	return clampf((FRUIT_MAX_GAP - absf(fg - aim)) / (FRUIT_MAX_GAP - FRUIT_PERFECT_GAP), 0.0, 1.0)

## Needs enough fruit to taste: one berry in the tank earns next to nothing.
static func fruit_adj(fg: float, aim: float, rate_lb_bbl: float) -> float:
	return FRUIT_MATCH_PTS * fruit_match(fg, aim) * clampf(rate_lb_bbl / FRUIT_FULL_RATE, 0.0, 1.0)

static func match_text(fg: float, aim: float) -> String:
	var gap: float = fg - aim
	if absf(gap) <= FRUIT_PERFECT_GAP:
		return "Perfect! Like biting into it"
	var way := "too sweet" if gap > 0.0 else "too dry"
	return ("%.1f °P %s" if fruit_match(fg, aim) <= 0.0 else "Close: %.1f °P %s") % [absf(gap), way]

static func match_color(fg: float, aim: float) -> Color:
	var m: float = fruit_match(fg, aim)
	return Color(0.4, 0.85, 0.4) if m >= 1.0 else (Color(0.95, 0.85, 0.3) if m > 0.0 else Color(0.75, 0.7, 0.6))

# ── What travels with the beer, and what the computer sells ──────────────────
const BATCH_KEYS := ["beer_ph", "kettle_share", "lactic_oz", "sour_hours", "lactose_added_lbs", "fruit_additions",
	"fruit_lbs", "fruit_rate", "fruit_juice_lbs", "fruit_aim_lbs"]
## What every beer's score needs from brew day (BeerQualityCalculator).
const BREW_KEYS := ["water", "water_ppm", "water_read", "salts", "yeast_substitution_penalty", "brand_brews"]

## Copies the brew-day, sour + fruit facts from the fermenter's batch onto the one leaving it. The flavor
## goes too, but only for these beers: other beers don't carry theirs to the bright tank yet.
static func carry(from: Dictionary, to: Dictionary) -> void:
	for k in BATCH_KEYS + BREW_KEYS + [Seltzer.DOSES]:
		if from.has(k):
			to[k] = from[k]
	if Seltzer.is_seltzer(from) or is_soured(from) or from.has("fruit_lbs") or from.has("lactose_added_lbs"):
		to["flavor_profile"] = from.get("flavor_profile", {})

## Rows for the computer's Brewing Additives list.
const SUPPLIES := [
	{"var": LACTIC_VAR, "unit": "oz", "amount": 128.0, "price": 45.0, "label": "Lactic Acid (88%) — 1 gal jug (128 oz)",
		"blurb": "Sours a beer in minutes: pour it into the boil kettle. The kettle works out how much you need for the pH you want."},
	{"var": LACTOSE_VAR, "unit": "lb", "amount": 55.0, "price": 90.0, "label": "Lactose (milk sugar) — 55 lb bag",
		"blurb": "Sugar yeast can't eat. Add it in the boil kettle to finish sweeter, so a fruited beer can hit its fruit's perfect gravity."},
]
