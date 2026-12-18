class_name MashCalculator

## MashCalculator — Pure-math helper for all mash-related brewing calculations.
##
## Mash Temperature (148–158°F):
##   148°F → maximum fermentability → driest beer (beta-amylase dominant)
##   158°F → minimum fermentability → sweetest / fullest body (alpha-amylase dominant)
##
## Mash Time (0–60 min):
##   0 min  → ~40% extract efficiency (very poor conversion)
##   30 min → ~86% extract efficiency (good)
##   60 min → ~90% extract efficiency (near-complete; diminishing returns)
##
## Body/Sweetness Score (0.0–1.0):
##   0.0 = bone dry  (Brut IPA, Saison, Berliner territory)
##   0.5 = balanced  (Amber Ale, Hefeweizen, English Pale territory)
##   1.0 = very sweet (Milk Stout, Pastry Stout, Milkshake IPA territory)
##
## Mash Thickness (lbs water per lb malt):
##   THICK    = 2.1 — dense, porridge-like, high enzyme concentration
##   STANDARD = 2.6 — industry default, balanced and predictable
##   THIN     = 3.1 — soupier, higher fermentability, easier lautering

# ─── Constants ────────────────────────────────────────────────────────────
const MIN_MASH_TEMP_F: float = 148.0
const MAX_MASH_TEMP_F: float = 158.0
const MIN_MASH_TIME_MIN: int = 0
const MAX_MASH_TIME_MIN: int = 60

# ─── Mash Thickness ──────────────────────────────────────────────────────
## Thickness tiers: lbs of water per lb of malt
enum MashThickness { THICK, STANDARD, THIN }

const THICKNESS_RATIOS: Dictionary = {
	MashThickness.THICK:    2.1,   # ~0.25 gal/lb — dense, porridge-like
	MashThickness.STANDARD: 2.6,   # ~0.31 gal/lb — industry default
	MashThickness.THIN:     3.1,   # ~0.375 gal/lb — soupier, looser
}

## Boundaries between thickness tiers (midpoints between ratios).
## Below THICK_UPPER → THICK, between → STANDARD, above THIN_LOWER → THIN
const THICK_UPPER: float  = 2.35   # midpoint of 2.1 and 2.6
const THIN_LOWER: float   = 2.85   # midpoint of 2.6 and 3.1
const VERY_THIN_UPPER: float = 4.2 # anything above this is wasted water

## Returns the water ratio (lbs water / lb malt) for a chosen thickness tier.
static func water_ratio_for_thickness(thickness: int) -> float:
	return THICKNESS_RATIOS.get(thickness, THICKNESS_RATIOS[MashThickness.STANDARD])

## Returns total strike water in lbs needed for a given grain weight and thickness.
static func strike_water_lbs(grain_lbs: float, thickness: int) -> float:
	return grain_lbs * water_ratio_for_thickness(thickness)

## Returns total strike water in gallons (1 gal water ≈ 8.33 lbs).
static func strike_water_gallons(grain_lbs: float, thickness: int) -> float:
	return strike_water_lbs(grain_lbs, thickness) / 8.33

## Determines the ACTUAL thickness tier from the real water-to-grain ratio.
## Used when flow rate shifts the ratio away from the player's chosen setting.
##   ratio = actual_water_lbs / grain_lbs
static func actual_thickness_tier(ratio: float) -> int:
	if ratio < THICK_UPPER:
		return MashThickness.THICK
	elif ratio > THIN_LOWER:
		return MashThickness.THIN
	else:
		return MashThickness.STANDARD

## Human-readable label for a thickness tier.
static func thickness_label(thickness: int) -> String:
	match thickness:
		MashThickness.THICK:    return "Thick"
		MashThickness.STANDARD: return "Standard"
		MashThickness.THIN:     return "Thin"
		_:                      return "Unknown"

## How far the actual ratio drifted from the chosen target.
## Returns 0.0 if actual matches chosen tier, positive if it shifted.
static func thickness_drift(chosen: int, actual_ratio: float) -> float:
	var target = water_ratio_for_thickness(chosen)
	return abs(actual_ratio - target)

# ─── Thickness Effects on Brewing ─────────────────────────────────────────

## Fermentability modifier from thickness.
## Thin mash → more fermentable (higher simple sugars) → +bonus
## Thick mash → less fermentable (more dextrins, fuller body) → -penalty
## Returns a multiplier applied to base fermentability (0.90 to 1.10).
static func thickness_fermentability_modifier(thickness: int) -> float:
	match thickness:
		MashThickness.THICK:    return 0.93  # thick = more dextrins, less fermentable
		MashThickness.STANDARD: return 1.00  # baseline
		MashThickness.THIN:     return 1.07  # thin = more simple sugars, more fermentable
		_:                      return 1.00

## Body modifier from thickness (added to body_score before clamping).
## Thick mash builds body; thin mash thins it out.
static func thickness_body_modifier(thickness: int) -> float:
	match thickness:
		MashThickness.THICK:    return 0.08   # thicker body, richer mouthfeel
		MashThickness.STANDARD: return 0.00   # neutral
		MashThickness.THIN:     return -0.06  # thinner body
		_:                      return 0.00

## Enzyme concentration modifier for conversion speed.
## Thick mash = concentrated enzymes = stronger conversion power.
## Thin mash = diluted enzymes = slightly slower but still fine.
## Returns a multiplier on mash_efficiency's time curve.
static func thickness_enzyme_modifier(thickness: int) -> float:
	match thickness:
		MashThickness.THICK:    return 1.05  # concentrated enzymes
		MashThickness.STANDARD: return 1.00
		MashThickness.THIN:     return 0.97  # slightly diluted
		_:                      return 1.00

## Lautering difficulty score (0.0 = easy, 1.0 = very difficult).
## Thick mash = harder to lauter (slower, risk of stuck mash).
## Thin mash = easy lautering.
static func lauter_difficulty(thickness: int) -> float:
	match thickness:
		MashThickness.THICK:    return 0.75  # hard — slow, risk of stuck mash
		MashThickness.STANDARD: return 0.35  # moderate — normal
		MashThickness.THIN:     return 0.10  # easy — flows freely
		_:                      return 0.35

## Stuck mash probability (0.0–1.0).
## Higher with thick mash; nearly zero with thin.
## This is the BASE chance — grain bed composition (wheat, rye, oats) adds to it.
static func stuck_mash_base_chance(thickness: int) -> float:
	match thickness:
		MashThickness.THICK:    return 0.20  # 20% base chance
		MashThickness.STANDARD: return 0.05  # 5% base chance
		MashThickness.THIN:     return 0.01  # 1% base chance
		_:                      return 0.05

# ─── Fermentability ───────────────────────────────────────────────────────

## How fermentable the wort is based on mash temperature.
## 148°F = 1.0 (fully fermentable / maximum dryness)
## 158°F = 0.0 (minimum fermentable / maximum sweetness)
static func mash_fermentability(mash_temp_f: float, thickness: int = MashThickness.STANDARD) -> float:
	var t = clamp(mash_temp_f, MIN_MASH_TEMP_F, MAX_MASH_TEMP_F)
	var base = 1.0 - (t - MIN_MASH_TEMP_F) / (MAX_MASH_TEMP_F - MIN_MASH_TEMP_F)
	# Thickness shifts fermentability: thin → more fermentable, thick → less
	return clamp(base * thickness_fermentability_modifier(thickness), 0.0, 1.0)

# ─── Extract Efficiency ───────────────────────────────────────────────────

## Brewhouse extract efficiency based on mash time.
## Uses a logarithmic curve: fast gains early, diminishing returns after 30 min.
##   0 min  → 0.40 (40% — very poor, conversion barely started)
##   15 min → 0.71 (71%)
##   30 min → 0.86 (86%)
##   45 min → 0.88 (88%)
##   60 min → 0.90 (90% — near complete, max practical efficiency)
## Thickness affects enzyme concentration: thick = slightly faster, thin = slightly slower.
static func mash_efficiency(mash_time_min: int, thickness: int = MashThickness.STANDARD) -> float:
	var t = clamp(mash_time_min, MIN_MASH_TIME_MIN, MAX_MASH_TIME_MIN)
	# Enzyme modifier adjusts the effective time (concentrated enzymes work faster)
	var effective_t = t * thickness_enzyme_modifier(thickness)
	return 0.40 + 0.50 * (1.0 - exp(-0.08 * effective_t))

# ─── Attenuation ─────────────────────────────────────────────────────────

## Effective apparent attenuation combining yeast character with mash temperature.
## Lower mash temp = more fermentable wort = yeast can attenuate more completely.
## Thickness also affects: thin mash → higher fermentability → higher attenuation.
##
## Example (75% base yeast attenuation, STANDARD thickness):
##   148°F → 75%  effective (dry / as designed)
##   153°F → 62%  effective (balanced)
##   158°F → 49%  effective (sweet / full body)
static func effective_attenuation(yeast_attenuation: float, mash_temp_f: float, thickness: int = MashThickness.STANDARD) -> float:
	var fermentability = mash_fermentability(mash_temp_f, thickness)
	# Scale yeast attenuation from 65% of base (least fermentable) to 100% (most fermentable)
	return yeast_attenuation * lerp(0.65, 1.0, fermentability)

# ─── Body / Sweetness Score ───────────────────────────────────────────────

## Final Body/Sweetness score (0.0–1.0) for a finished beer.
## Primarily driven by mash temperature (70%); attenuation provides a small modifier (30%).
## Thickness also contributes: thick mash builds body, thin mash thins it out.
##
##   148°F mash → ~0.0 (bone dry)
##   153°F mash → ~0.45 (balanced)
##   158°F mash → ~0.97 (very sweet)
static func body_score(mash_temp_f: float, effective_attenuation_val: float, thickness: int = MashThickness.STANDARD) -> float:
	# Mash temp sets the primary range (0 → 1 as temp rises)
	var temp_body = (clamp(mash_temp_f, MIN_MASH_TEMP_F, MAX_MASH_TEMP_F) - MIN_MASH_TEMP_F) / (MAX_MASH_TEMP_F - MIN_MASH_TEMP_F)

	# Attenuation modifier: lower effective att = slightly sweeter = small positive push
	# Max practical effective att ≈ 0.85, min ≈ 0.49 (for 75% yeast at 158°F)
	var att_norm = clamp(effective_attenuation_val / 0.85, 0.0, 1.0)
	var att_modifier = lerp(-0.10, 0.10, 1.0 - att_norm)  # low att → +0.1, high att → -0.1

	# Thickness modifier: thick mash adds body, thin mash reduces it
	var thick_mod = thickness_body_modifier(thickness)

	return clamp(temp_body + att_modifier + thick_mod, 0.0, 1.0)

# ─── Style Sweetness Match ────────────────────────────────────────────────

## How well a beer's body/sweetness score matches the target style's acceptable range.
## Returns 0.0–1.0 (1.0 = perfect match, 0.0 = wildly off).
## Penalty: full miss at 0.25 units outside the style's range.
static func sweetness_style_match(body_score_val: float, style_min: float, style_max: float) -> float:
	if body_score_val >= style_min and body_score_val <= style_max:
		return 1.0  # within range — perfect

	var distance = body_score_val if body_score_val < style_min else (body_score_val - style_max) if body_score_val > style_max else 0.0
	if body_score_val < style_min:
		distance = style_min - body_score_val
	else:
		distance = body_score_val - style_max

	# 0.25 units outside = 0 score; linear fade
	return max(0.0, 1.0 - distance * 4.0)

# ─── Ideal Mash Temp for a Style ─────────────────────────────────────────

## Returns the ideal mash temperature for a style's sweetness target.
## Used by process scoring to check whether the brewer chose appropriately.
static func ideal_mash_temp_for_style(style_sweetness_min: float, style_sweetness_max: float) -> float:
	var sweetness_target = (style_sweetness_min + style_sweetness_max) / 2.0
	return lerp(MIN_MASH_TEMP_F, MAX_MASH_TEMP_F, sweetness_target)
