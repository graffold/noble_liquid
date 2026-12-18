# filtering_system.gd
# Calculates beer turbidity before and after filtering.
#
# INCOMING TURBIDITY is determined by five factors:
#   1. Hop load       — more hops (especially dry hops) = more haze particles
#   2. Protein level  — high-protein grains (wheat, oats) contribute haze
#   3. Beta-glucans   — gummy polysaccharides from malt (oats, rye, barley)
#   4. Yeast type     — low-floc yeast (hefe, NEIPA) stays suspended; lager drops bright
#   5. Tank age       — longer cold crash / conditioning = particles settle out
#
# The player chooses a FILTER TYPE which removes a percentage of that haze.
# The goal is to land within the style's target turbidity range.
#
# Over-filtering a hazy IPA = bad (too clear, loses juicy character)
# Under-filtering a lager   = bad (customers expect crystal clear)
class_name FilteringSystem

# ─── Filter Types ──────────────────────────────────────────────────────────
# Three real filter types plus skip (NONE):
#   NONE       — skip filtering, beer goes straight to BBT
#   DE_FILTER  — diatomaceous earth, hands-on pressure management (starter)
#   CENTRIFUGE — spin speed controls clarity, medium interaction (mid-game)
#   CROSS_FLOW — set-and-forget membrane filter (late-game premium)
#
# Equipment specs (sizes, prices, volumes) live in FilterEquipmentDatabase.
# This file handles the turbidity math and scoring.

# Use the same enum as FilterEquipmentDatabase for consistency
const FilterType = FilterEquipmentDatabase.FilterType

## Get the effective clarity power for a filter run.
## DE filter: depends on how well the player managed pressure/dosing.
## Centrifuge: depends on RPM setting.
## Cross flow: fixed — always reliable.
## Returns 0.0 (no haze removal) to 1.0 (removes all haze).
static func get_effective_clarity(filter_type: int, run_data: Dictionary = {}) -> float:
	match filter_type:
		FilterType.NONE:
			return 0.0
		FilterType.DE_FILTER:
			# DE clarity depends on player's DE dosing and pressure management.
			# run_data keys: "avg_pressure_pct" (0-1, how close to limit),
			#                "de_dose_level" (0-1, how much DE was used)
			# Good dosing + low pressure = high clarity (up to 0.90)
			# Poor management = as low as 0.40
			var dose = run_data.get("de_dose_level", 0.5)
			var pressure_pct = run_data.get("avg_pressure_pct", 0.5)
			var clarity = 0.50 + (dose * 0.30) - (pressure_pct * 0.20)
			return clamp(clarity, 0.35, 0.90)
		FilterType.CENTRIFUGE:
			# Clarity depends on RPM — looked up from equipment database.
			# run_data keys: "rpm" (int), "brewhouse_bbl" (int)
			var rpm = run_data.get("rpm", 5000)
			var bh_bbl = run_data.get("brewhouse_bbl", 15)
			return FilterEquipmentDatabase.centrifuge_clarity_at_rpm(rpm, bh_bbl)
		FilterType.CROSS_FLOW:
			# Cross flow is consistent — always good clarity, no player input needed.
			return 0.75
	return 0.0

## Get the flavor loss for a filter type.
static func get_flavor_loss(filter_type: int) -> float:
	match filter_type:
		FilterType.NONE:       return 0.0
		FilterType.DE_FILTER:  return 0.04  # moderate — DE can strip some hop oils
		FilterType.CENTRIFUGE: return 0.02  # gentle — spinning doesn't strip flavor
		FilterType.CROSS_FLOW: return 0.01  # gentlest — membranes are very selective
	return 0.0

## Get a display name for the filter type.
static func filter_display_name(filter_type: int) -> String:
	match filter_type:
		FilterType.NONE:       return "No Filter"
		FilterType.DE_FILTER:  return "DE Filter"
		FilterType.CENTRIFUGE: return "Centrifuge"
		FilterType.CROSS_FLOW: return "Cross Flow"
	return "Unknown"


# ─── Incoming Turbidity Calculation ────────────────────────────────────────
# Call this when transferring from fermentor to bright tank.
# Returns 0.0 (crystal clear) to 1.0 (maximum haze).

class TurbidityFactors:
	var hop_haze: float = 0.0         # from total hop additions (especially dry hops)
	var protein_haze: float = 0.0     # from grain bill protein content
	var beta_glucan_haze: float = 0.0 # from grain bill beta-glucan content
	var yeast_haze: float = 0.0       # from yeast flocculation (low floc = more haze)
	var tank_age_reduction: float = 0.0  # how much the cold crash settled out
	var raw_turbidity: float = 0.0    # before tank age reduction
	var incoming_turbidity: float = 0.0  # final pre-filter turbidity

## Calculate the incoming turbidity of beer leaving the fermentor.
##
## grain_bill: Array of { "grain_name": String, "lbs": float }
## total_hop_oz: total ounces of hops used across all additions
## dry_hop_oz: ounces of hops added as dry hops (post-boil, in fermentor)
## yeast_family: BeerStyleDatabase.YeastFamily enum — determines yeast haze
## conditioning_days: days the beer spent cold-crashing / conditioning in tank
## is_lager: lagers get more benefit from cold conditioning
static func calculate_incoming_turbidity(
	grain_bill: Array,
	total_hop_oz: float,
	dry_hop_oz: float,
	yeast_family: int,
	conditioning_days: int,
	is_lager: bool
) -> TurbidityFactors:
	var result = TurbidityFactors.new()

	# ── 1. HOP HAZE ──
	# Dry hops are the big haze contributor (polyphenols bind with proteins).
	# Regular boil hops contribute much less haze.
	# Scale: 0 oz dry hops = 0.0, 8+ oz dry hops = ~0.5 haze contribution
	var boil_hop_oz = max(0.0, total_hop_oz - dry_hop_oz)
	var dry_hop_factor = clamp(dry_hop_oz / 8.0, 0.0, 1.0) * 0.50
	var boil_hop_factor = clamp(boil_hop_oz / 12.0, 0.0, 1.0) * 0.10
	result.hop_haze = dry_hop_factor + boil_hop_factor

	# ── 2. PROTEIN HAZE ──
	# Weighted average of all grain proteins by weight in the bill.
	# High-protein grains (wheat 0.80, oats 0.70) push this up.
	var total_lbs: float = 0.0
	var weighted_protein: float = 0.0
	var weighted_beta_glucan: float = 0.0
	for entry in grain_bill:
		var grain_name: String = entry.get("grain_name", "")
		var lbs: float = entry.get("lbs", 0.0)
		var grain = GrainDatabase.get_grain_by_display(grain_name)
		if grain != null and lbs > 0.0:
			total_lbs += lbs
			weighted_protein += grain.protein_level * lbs
			weighted_beta_glucan += grain.beta_glucan * lbs

	if total_lbs > 0.0:
		# Average protein and beta-glucan across the grain bill
		var avg_protein: float = weighted_protein / total_lbs
		var avg_beta_glucan: float = weighted_beta_glucan / total_lbs
		# Protein haze contribution: 0.0–0.35 range
		result.protein_haze = clamp(avg_protein * 0.45, 0.0, 0.35)
		# Beta-glucan haze contribution: 0.0–0.25 range
		result.beta_glucan_haze = clamp(avg_beta_glucan * 0.35, 0.0, 0.25)

	# ── 3. YEAST HAZE ──
	# Low-flocculation yeast stays suspended and adds significant haze.
	# Bavarian Wheat (0.75) and Fogbreak/NEIPA (0.70) are the big ones.
	# Old Country Lager (0.05) drops bright — tiny cells settle fast.
	# Yeast haze contribution: 0.0–0.30 range
	var yeast_haze_raw: float = 0.0
	var yeasts = YeastDatabase.get_yeasts_for_family(yeast_family)
	if yeasts.size() > 0:
		yeast_haze_raw = yeasts[0].haze_contribution
	result.yeast_haze = clamp(yeast_haze_raw * 0.40, 0.0, 0.30)

	# ── 4. RAW TURBIDITY (before tank settling) ──
	result.raw_turbidity = clamp(
		result.hop_haze + result.protein_haze + result.beta_glucan_haze + result.yeast_haze,
		0.0, 1.0)

	# ── 5. TANK AGE REDUCTION ──
	# Cold crashing lets particles settle. More days = clearer beer.
	# Lagers benefit more (colder temps, longer conditioning).
	# Low-floc yeast settles slower, so tank age is less effective.
	# 0 days = no reduction, 7 days = moderate, 14+ days = significant
	var settle_rate: float = 0.06 if is_lager else 0.04  # per day
	var max_settle: float = 0.50 if is_lager else 0.35    # cap
	# Stubborn yeast reduces how much settling helps (up to 40% less effective)
	var yeast_settle_penalty: float = yeast_haze_raw * 0.40
	settle_rate *= (1.0 - yeast_settle_penalty)
	result.tank_age_reduction = clamp(
		conditioning_days * settle_rate, 0.0, max_settle)

	# ── 6. FINAL INCOMING TURBIDITY ──
	result.incoming_turbidity = clamp(
		result.raw_turbidity - result.tank_age_reduction, 0.0, 1.0)

	return result


# ─── Post-Filter Turbidity ─────────────────────────────────────────────────

class FilterResult:
	var incoming_turbidity: float = 0.0   # what came into the filter
	var filter_type: int = FilterType.NONE
	var filter_name: String = "No Filter"
	var post_filter_turbidity: float = 0.0  # what came out
	var flavor_loss_pct: float = 0.0        # how much flavor was stripped
	var clarity_power_used: float = 0.0     # the effective clarity that was applied
	var beer_lost_bbl: float = 0.0          # beer lost during filtering (DE resets, etc.)
	var turbidity_factors: TurbidityFactors = null  # detailed breakdown

## Apply a filter to the beer and return the result.
##
## turbidity_factors: the incoming haze breakdown
## filter_type: FilterEquipmentDatabase.FilterType enum
## run_data: player interaction results (DE pressure/dosing, centrifuge RPM, etc.)
##   DE filter keys:  "avg_pressure_pct" (0-1), "de_dose_level" (0-1),
##                    "resets" (int, times pressure blew), "brewhouse_bbl" (int)
##   Centrifuge keys: "rpm" (int), "brewhouse_bbl" (int)
##   Cross flow keys: "brewhouse_bbl" (int)  (no player input needed)
static func apply_filter(
	turbidity_factors: TurbidityFactors,
	filter_type: int,
	run_data: Dictionary = {}
) -> FilterResult:
	var result = FilterResult.new()

	result.incoming_turbidity = turbidity_factors.incoming_turbidity
	result.filter_type = filter_type
	result.filter_name = filter_display_name(filter_type)
	result.turbidity_factors = turbidity_factors

	# Get effective clarity power based on player's filter run
	var clarity_power = get_effective_clarity(filter_type, run_data)
	result.clarity_power_used = clarity_power

	# Filter removes a percentage of the incoming haze
	var removed = turbidity_factors.incoming_turbidity * clarity_power
	result.post_filter_turbidity = clamp(
		turbidity_factors.incoming_turbidity - removed, 0.0, 1.0)

	# CellarFiltration Quality skill tree: chance of a haze-free batch
	# regardless of how the run actually went.
	var _filt_quality_pct: float = SkillTreeDatabase.max_effect("CellarFiltration", "QUALITY", "percent", SkillTreeProgress.unlocked)
	if _filt_quality_pct > 0.0 and randf() < _filt_quality_pct / 100.0:
		result.post_filter_turbidity = 0.0

	# Flavor loss
	result.flavor_loss_pct = get_flavor_loss(filter_type) * 100.0

	# Beer lost (DE filter resets)
	if filter_type == FilterType.DE_FILTER:
		var resets: int = run_data.get("resets", 0)
		var bh_bbl: int = run_data.get("brewhouse_bbl", 15)
		if resets > 0:
			result.beer_lost_bbl = FilterEquipmentDatabase.de_reset_beer_loss(bh_bbl) * resets
			# CellarFiltration Quantity skill tree: chance to save the beer
			# that would have been lost to a DE reset -- you can't recover
			# more beer than went in, just waste less of it to a blowout.
			var _filt_qty_pct: float = SkillTreeDatabase.max_effect("CellarFiltration", "QUANTITY", "percent", SkillTreeProgress.unlocked)
			if _filt_qty_pct > 0.0 and randf() < _filt_qty_pct / 100.0:
				result.beer_lost_bbl = 0.0

	return result


# ─── Turbidity-to-Brand Scoring ────────────────────────────────────────────
# How well does the final turbidity match the style's target range?
# Returns 0.0 (way off) to 1.0 (perfect match).

static func turbidity_style_match(post_filter_turbidity: float, style_name: String) -> float:
	var style = BeerStyleDatabase.get_style(style_name)
	if style == null:
		return 0.5  # unknown style, neutral score

	var t = post_filter_turbidity
	var t_min = style.turbidity_min
	var t_max = style.turbidity_max

	# Within range = perfect
	if t >= t_min and t <= t_max:
		return 1.0

	# How far outside the range are we?
	var range_size = max(t_max - t_min, 0.05)  # avoid div-by-zero
	var distance: float = 0.0
	if t < t_min:
		distance = t_min - t  # too clear
	else:
		distance = t - t_max  # too hazy

	# Score drops off: 0.1 outside range = ~80%, 0.3 outside = ~40%
	var penalty = clamp(distance / (range_size * 2.0), 0.0, 1.0)
	return max(0.0, 1.0 - penalty)


# ─── Player-Facing Messages ───────────────────────────────────────────────

static func turbidity_description(turbidity: float) -> String:
	if turbidity < 0.05:
		return "Brilliant — crystal clear"
	elif turbidity < 0.15:
		return "Clear — slight shimmer"
	elif turbidity < 0.30:
		return "Light haze"
	elif turbidity < 0.50:
		return "Noticeably hazy"
	elif turbidity < 0.75:
		return "Thick haze — juicy look"
	else:
		return "Full haze — opaque juice bomb"

static func filter_recommendation(incoming_turbidity: float, style_name: String) -> String:
	var style = BeerStyleDatabase.get_style(style_name)
	if style == null:
		return "Unknown style — use your best judgment."

	var target_mid = (style.turbidity_min + style.turbidity_max) / 2.0

	if incoming_turbidity <= style.turbidity_max and incoming_turbidity >= style.turbidity_min:
		return "Already in range! Consider skipping the filter."
	elif incoming_turbidity > style.turbidity_max:
		var needed_removal = incoming_turbidity - target_mid
		var needed_power = needed_removal / max(incoming_turbidity, 0.01)
		if needed_power > 0.7:
			return "Very hazy — you'll need a fine filter or centrifuge."
		elif needed_power > 0.4:
			return "Moderate haze — a standard filter should work."
		else:
			return "Light haze — a coarse filter will clean this up."
	else:
		return "Already clearer than the style wants — skip the filter to keep character."
