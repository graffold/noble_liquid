class_name BeerRecipe
extends Resource

## BeerRecipe — The player's custom recipe for a brew.
## Stores all ingredient quantities, hop additions by step, and target style.
## From design doc: Player has a "complete sandbox on what you brew,
## how much grain you use, how much water you use, what hops, and at
## what time you use hops, and what yeast you use."

# ─── Identity ─────────────────────────────────────────────────────────────
@export var recipe_name: String = "Unnamed Brew"
@export var style_target: String = "American IPA"   # Must match BeerStyleDatabase key
@export var description: String = ""
@export var batch_number: int = 1

## Player-chosen label color. Follows the beer everywhere: keg body, tap handle,
## cases/6-packs, and the small swatch shown next to the beer name in all UIs.
## Stored as a hex string in save data (e.g. "d4a832ff").
@export var label_color: Color = Color(0.83, 0.66, 0.20)   # warm golden default

# ─── CORE4 Ingredients ───────────────────────────────────────────────────
## Water
@export var water_bbl: float = 0.5  # Strike + sparge water in US Barrels (1 BBL = 31 gal)

## Malt Bill
@export var grain_bill: Array = []  # Array of GrainAddition

## Hop Schedule
@export var hop_schedule: Array = []  # Array of HopAddition

## Yeast
@export var yeast: YeastEntry = YeastEntry.new()

# ─── Mash Parameters ─────────────────────────────────────────────────────
@export var mash_temp_f: float = 152.0  # °F — 148=dry/fermentable, 158=sweet/full body
@export var mash_time_min: int = 45    # minutes — longer = more extract (0→40%, 60→90%)
@export var mash_thickness: int = MashCalculator.MashThickness.STANDARD  # THICK=2.1, STANDARD=2.6, THIN=3.1 lbs water/lb malt

# ─── Brewhouse Config ────────────────────────────────────────────────────
@export var brewhouse_size_bbl: int = 5
@export var target_ko_temp: float = 68.0   # °F knockout temp
## The mill efficiency this recipe's grain was computed at — so scaling to a
## brewhouse with a different mill adjusts the grain correctly.
@export var design_mill_eff: float = 0.70

# ─── Constants ─────────────────────────────────────────────────────────
const GALS_PER_BBL: float = 31.0

# ─── Computed Properties ───────────────────────────────────────────────

func get_total_grain_lbs() -> float:
	var total = 0.0
	for g in grain_bill:
		if g is GrainAddition:
			total += g.weight_lbs
	return total

# ─── Scaling to a brewhouse (size + its mill efficiency) ─────────────────
# Grain scales with volume and INVERSELY with mill efficiency (a better mill
# needs less grain for the same OG). Hops scale with volume; water = size.

## Grain scale factor for a target size + mill efficiency.
func _grain_scale(target_bbl: int, target_eff: float) -> float:
	var design_bbl := maxf(float(brewhouse_size_bbl), 0.1)
	return (float(target_bbl) / design_bbl) * (maxf(design_mill_eff, 0.1) / maxf(target_eff, 0.1))

## Total grain (lbs) this recipe needs at `target_bbl` on a mill of `target_eff`.
func total_grain_for(target_bbl: int, target_eff: float) -> float:
	return get_total_grain_lbs() * _grain_scale(target_bbl, target_eff)

## Whether this recipe fits `target_bbl` (grain ≤ the brewhouse's mash-tun max).
## Returns { fits, needed, max }.
func fits_brewhouse(target_bbl: int, target_eff: float) -> Dictionary:
	var needed := total_grain_for(target_bbl, target_eff)
	var maxl := float(BrewhouseSpec.for_size(target_bbl).grain_max_lbs)
	return {"fits": needed <= maxl, "needed": needed, "max": maxl}

## A scaled COPY of this recipe for `target_bbl` on a mill of `target_eff`. Never
## mutates the original (rebuilds the grain/hop additions). clamp_to_fit → if it
## overflows the mash tun, grain is clamped down (a weaker version).
func scaled_to(target_bbl: int, target_eff: float, clamp_to_fit: bool = false) -> BeerRecipe:
	var vol_ratio := float(target_bbl) / maxf(float(brewhouse_size_bbl), 0.1)
	var gscale := _grain_scale(target_bbl, target_eff)
	if clamp_to_fit:
		var needed := get_total_grain_lbs() * gscale
		var maxl := float(BrewhouseSpec.for_size(target_bbl).grain_max_lbs)
		if needed > maxl and needed > 0.0:
			gscale *= maxl / needed
	var r: BeerRecipe = duplicate(false)
	r.grain_bill = []
	for g in grain_bill:
		if g is GrainAddition:
			var ng := GrainAddition.new()
			ng.grain_name = g.grain_name
			ng.weight_lbs = g.weight_lbs * gscale
			ng.lovibond = g.lovibond
			ng.is_base = g.is_base
			ng.max_sugar = g.max_sugar
			r.grain_bill.append(ng)
	r.hop_schedule = []
	for h in hop_schedule:
		if h is HopAddition:
			var nh := HopAddition.new()
			nh.hop_variety = h.hop_variety
			nh.weight_oz = h.weight_oz * vol_ratio
			nh.alpha_acid_pct = h.alpha_acid_pct
			nh.step = h.step
			nh.boil_minutes = h.boil_minutes
			nh.is_pellet = h.is_pellet
			r.hop_schedule.append(nh)
	r.water_bbl = float(target_bbl)
	r.brewhouse_size_bbl = target_bbl
	r.design_mill_eff = target_eff
	return r

func get_total_hop_oz() -> float:
	var total = 0.0
	for h in hop_schedule:
		if h is HopAddition:
			total += h.weight_oz
	return total

# ─── Mash Water Calculations ──────────────────────────────────────────────

## Strike water needed in lbs based on grain weight and chosen mash thickness.
func get_strike_water_lbs() -> float:
	return MashCalculator.strike_water_lbs(get_total_grain_lbs(), mash_thickness)

## Strike water needed in gallons.
func get_strike_water_gallons() -> float:
	return MashCalculator.strike_water_gallons(get_total_grain_lbs(), mash_thickness)

## The water-to-grain ratio (lbs water per lb malt) for the chosen thickness.
func get_water_ratio() -> float:
	return MashCalculator.water_ratio_for_thickness(mash_thickness)

## Human-readable thickness label ("Thick", "Standard", "Thin").
func get_thickness_label() -> String:
	return MashCalculator.thickness_label(mash_thickness)

## Lautering difficulty for this recipe's thickness (0.0=easy, 1.0=very hard).
func get_lauter_difficulty() -> float:
	return MashCalculator.lauter_difficulty(mash_thickness)

## Base chance of a stuck mash for this recipe's thickness (0.0–1.0).
func get_stuck_mash_chance() -> float:
	return MashCalculator.stuck_mash_base_chance(mash_thickness)

# ─── IBU Estimate ──────────────────────────────────────────────────────

## Simple IBU estimate using Tinseth formula approximation.
func estimated_ibu() -> float:
	var ibu = 0.0
	var vol_gal = brewhouse_size_bbl * GALS_PER_BBL

	for hop in hop_schedule:
		if hop is HopAddition:
			if hop.step == HopAddition.HopStep.DRY_HOP:
				continue  # DH doesn't add IBU
			var utilization = _tinseth_utilization(hop.boil_minutes)
			ibu += (hop.weight_oz * hop.alpha_acid_pct * utilization * 74.89) / vol_gal

	return ibu

# ─── ABV Estimate ──────────────────────────────────────────────────────

## ABV estimate accounting for mash efficiency, thickness, and mash-temp-adjusted attenuation.
## Longer mash = more sugar extracted. Lower mash temp = more fermentable = drier.
## Thickness affects enzyme concentration (efficiency) and fermentability (attenuation).
func estimated_abv() -> float:
	var ppg = 30.0   # points per pound per gallon (base malt average)
	var vol_gal = brewhouse_size_bbl * GALS_PER_BBL
	var efficiency = MashCalculator.mash_efficiency(mash_time_min, mash_thickness)
	var og = 1.0 + (get_total_grain_lbs() * ppg * efficiency) / (vol_gal * 1000.0)
	var attenuation = MashCalculator.effective_attenuation(yeast.attenuation, mash_temp_f, mash_thickness)
	var fg = og - (og - 1.0) * attenuation
	return (og - fg) * 131.25

# ─── Body/Sweetness Score ──────────────────────────────────────────────

## Body/sweetness score 0→1 driven by mash temp and thickness.
##   148°F → ~0.0 (bone dry), 153°F → ~0.45 (balanced), 158°F → ~0.97 (very sweet)
##   Thick mash adds body (+0.08), thin mash reduces it (-0.06).
func get_body_score() -> float:
	var attenuation = MashCalculator.effective_attenuation(yeast.attenuation, mash_temp_f, mash_thickness)
	return MashCalculator.body_score(mash_temp_f, attenuation, mash_thickness)

# ─── SRM Colour Estimate ──────────────────────────────────────────────

## SRM colour estimate (Morey formula).
func estimated_srm() -> float:
	var mcu = 0.0
	var vol_gal = brewhouse_size_bbl * GALS_PER_BBL

	for g in grain_bill:
		if g is GrainAddition:
			mcu += (g.weight_lbs * g.lovibond) / vol_gal

	return 1.4922 * pow(mcu, 0.6859)

# ─── Validation ────────────────────────────────────────────────────────

func is_valid_for_brewhouse(min_grain: int, max_grain: int) -> bool:
	var g = get_total_grain_lbs()
	return g >= min_grain and g <= max_grain

# ─── Tinseth Utilization ──────────────────────────────────────────────

func _tinseth_utilization(boil_minutes: int) -> float:
	var bigness = 1.65 * pow(0.000125, 0.0)  # simplified at 1.050 OG
	var boil_factor = (1.0 - exp(-0.04 * boil_minutes)) / 4.15
	return bigness * boil_factor


# ─── Supporting Data Types ────────────────────────────────────────────

class GrainAddition:
	extends Resource

	var grain_name: String = "2-Row Pale Malt"
	var weight_lbs: float = 10.0
	var lovibond: float = 2.0    # colour in degrees Lovibond
	var is_base: bool = true  # base malt vs specialty
	var max_sugar: float = 0.8  # 0-1: potential fermentable sugar

class HopAddition:
	extends Resource

	enum HopStep { FIRST_WORT, BOIL_60, BOIL_30, BOIL_15, BOIL_10, BOIL_5, BOIL_0, WHIRLPOOL, DRY_HOP }

	var hop_variety: String = "Cascade"
	var weight_oz: float = 1.0
	var alpha_acid_pct: float = 5.5
	var step: int = HopStep.BOIL_60
	var boil_minutes: int = 60
	var is_pellet: bool = true

class YeastEntry:
	extends Resource

	var yeast_name: String = "Pacific Hoppy"
	var family: int = BeerStyleDatabase.YeastFamily.PACIFIC_HOP
	var attenuation: float = 0.75
	var pitch_temp_f: float = 68.0
	var is_harvested: bool = false
	var generation_count: int = 0
