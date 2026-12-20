# default_recipes.gd
# Starter / house / test recipes sized so knockout wort is at least
# MIN_KO_BBL on the 5 BBL starter (and 90 % of capacity on larger rigs).
# Grain is capped at the mash tun max; leftover gravity is made up with
# dextrose (or liquid corn sugar) in the boil.
class_name DefaultRecipes

const MIN_KO_BBL_5: float = 4.5
const GALS_PER_BBL: float = 31.0
## Typical stacked brew-day losses after the kettle is full: lauter
## retention, boil-off, whirlpool cone, dead-leg. Used to size water so
## the FV still sees ≥ the KO floor.
const TYPICAL_POST_KETTLE_YIELD: float = 0.82
const DEXTROSE_PPG: float = 46.0
const DEXTROSE_NAME := "Dextrose"
const CORN_SUGAR_NAME := "Liquid Corn Sugar"

static func min_ko_bbl(size_bbl: int) -> float:
	if size_bbl <= 5:
		return MIN_KO_BBL_5
	return maxf(MIN_KO_BBL_5, float(size_bbl) * 0.90)

## Water (BBL) to charge so typical losses still leave min_ko_bbl in the FV.
static func water_bbl_for_ko(size_bbl: int) -> float:
	return min_ko_bbl(size_bbl) / TYPICAL_POST_KETTLE_YIELD

static func mash_tun_max_lbs(size_bbl: int) -> float:
	return float(BrewhouseSpec.for_size(size_bbl).grain_max_lbs)

## Cap malt at the mash tun and return leftover gravity as boil sugar.
## grain_lbs is the malt the recipe wanted; target_points is gravity points
## that malt was meant to deliver (lbs * ppg * eff). If grain is clamped,
## sugar_lbs covers the missing points at DEXTROSE_PPG.
static func cap_grain_and_sugar(grain_lbs: float, size_bbl: int, malt_ppg_eff: float = 26.0) -> Dictionary:
	var maxl: float = mash_tun_max_lbs(size_bbl)
	var malt: float = grain_lbs
	var sugar: float = 0.0
	if malt > maxl and maxl > 0.0:
		var missing_lbs: float = malt - maxl
		malt = maxl
		if malt_ppg_eff > 0.0:
			sugar = missing_lbs * malt_ppg_eff / DEXTROSE_PPG
	return {
		"grain_total_lbs": malt,
		"sugar_lbs": sugar,
		"sugar_name": DEXTROSE_NAME,
		"capped": sugar > 0.0,
	}

## Apply KO-volume + mash-tun rules to a recipe dict (mutates and returns it).
static func apply_defaults(recipe: Dictionary, size_bbl: int) -> Dictionary:
	var water: float = water_bbl_for_ko(size_bbl)
	recipe["water_bbl"] = water
	recipe["brewhouse_size"] = size_bbl
	recipe["target_ko_bbl"] = min_ko_bbl(size_bbl)
	var grain: float = float(recipe.get("grain_total_lbs", 0.0))
	var sized: Dictionary = cap_grain_and_sugar(grain, size_bbl)
	recipe["grain_total_lbs"] = sized["grain_total_lbs"]
	if float(sized["sugar_lbs"]) > 0.05:
		recipe["boil_sugars"] = [{
			"name": sized["sugar_name"],
			"lbs": snappedf(float(sized["sugar_lbs"]), 0.1),
		}]
	# est_volume is the KO wort the player reads on the recipe card.
	recipe["est_volume"] = "%.1f BBL" % min_ko_bbl(size_bbl)
	recipe["bbl"] = min_ko_bbl(size_bbl)
	return recipe

static func pale_ale(size_bbl: int) -> Dictionary:
	var spec := BrewhouseSpec.for_size(size_bbl)
	var grain := float(spec.grain_min_lbs + spec.grain_max_lbs) / 2.0
	var recipe := {
		"name":            "Test Pale Ale",
		"mode":            "easy",
		"style":           "American Pale Ale",
		"brewhouse_size":  size_bbl,
		"mill_type":       spec.base_mill_type,
		"grain_total_lbs": grain,
		"base_malt":       "American 2-Row",
		"base_malt_pct":   90.0,
		"specialty_malts": [{ "name": "C-40", "pct": 10.0 }],
		"hop_additions":   [{ "boil_min": 60, "ibu": 40, "rows": [
			{ "hop": "Cascade", "weight": "%.2f lbs" % maxf(grain * 0.01, 0.25) },
		] }],
		"dry_hops":        [{ "hop": "Centennial", "lbs": maxf(grain * 0.006, 0.25) }],
		"yeast":           "Pacific Hoppy",
		"target_ibu":      40,
		"ibu_pct":         50.0,
		"est_srm":         "6.0",
		"est_abv":         "5.40 %",
		"label_color":     "d4a832ff",
	}
	return apply_defaults(recipe, size_bbl)
