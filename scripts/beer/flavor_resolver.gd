# flavor_resolver.gd
# ─────────────────────────────────────────────────────────────────────────────
# PHASE 2 — turns a BeerRecipe (grain bill + hop schedule) into the TARGET
# FlavorProfile: the flavor the finished beer is aiming for. This is the bridge
# from "what the player put in the recipe" to "what the beer tastes like".
#
# Two contributors:
#   • Malt — each grain's note(s) (from FlavorAssignments) scaled by how big a
#     share of the grain bill it is. Specialty malts are a small % but punch
#     above their weight, so MALT_FULL_PCT sets the share at which a malt
#     delivers its full assigned intensity.
#   • Hops — each addition's note(s) scaled by the hop load (oz per barrel) AND
#     by WHEN it's added. Bittering charges (60 min) boil their aroma away and
#     add almost no flavor; late/whirlpool/dry-hop additions deliver it — and a
#     dry hop is the strongest of all (×2, per HopDatabase's design).
#
# The same hop helper is reused in Phase 3 when the player throws a dry-hop
# addition into the fermentor mid-fermentation.
class_name FlavorResolver

# ── Tunables ─────────────────────────────────────────────────────────────────
const MALT_FULL_PCT := 0.10      # a malt at 10% of the bill = full assigned tier
const MALT_PCT_CAP  := 1.3       # cap so a huge share doesn't run away
const HOP_REF_OZ_PER_BBL := 24.0 # hop load that scores a full ×1 flavor unit
const HOP_LOAD_CAP  := 1.2

## Build the full target profile for a finished recipe.
static func resolve(recipe: BeerRecipe) -> FlavorProfile:
	var p := FlavorProfile.new()
	if recipe == null:
		return p
	_add_grain_bill(p, recipe)
	_add_hop_schedule(p, recipe)
	_add_yeast(p, recipe)
	return p

# ── Yeast ──────────────────────────────────────────────────────────────────
# Ester / phenol character, scaled by the pitch/fermentation temperature the
# recipe calls for (warm = more banana / spice). Clean strains add nothing.

static func _add_yeast(p: FlavorProfile, recipe: BeerRecipe) -> void:
	if recipe.yeast == null:
		return
	var notes := FlavorAssignments.yeast_notes(recipe.yeast.yeast_name, recipe.yeast.pitch_temp_f)
	for c in notes:
		p.add(c["note"], float(c["weight"]))

# ── Malt ─────────────────────────────────────────────────────────────────────

static func _add_grain_bill(p: FlavorProfile, recipe: BeerRecipe) -> void:
	var total := recipe.get_total_grain_lbs()
	if total <= 0.0:
		return
	for g in recipe.grain_bill:
		if not (g is BeerRecipe.GrainAddition):
			continue
		var notes := FlavorAssignments.malt_notes(g.grain_name)
		if notes.is_empty():
			continue
		var share: float = g.weight_lbs / total
		var load: float = minf(share / MALT_FULL_PCT, MALT_PCT_CAP)
		for c in notes:
			p.add(c["note"], float(c["weight"]) * load)

# ── Hops ─────────────────────────────────────────────────────────────────────

static func _add_hop_schedule(p: FlavorProfile, recipe: BeerRecipe) -> void:
	var bbl := maxf(float(recipe.brewhouse_size_bbl), 0.1)
	for h in recipe.hop_schedule:
		if not (h is BeerRecipe.HopAddition):
			continue
		add_hop_addition(p, h.hop_variety, h.weight_oz, h.step, bbl)

## Add one hop addition's flavor to a profile. Reused by the fermentor for
## dry-hop additions made during fermentation (Phase 3).
static func add_hop_addition(
	p: FlavorProfile, variety: String, weight_oz: float, step: int, brewhouse_bbl: float
) -> void:
	var notes := FlavorAssignments.hop_notes(variety)
	if notes.is_empty():
		return
	var step_f := flavor_factor_for_step(step)
	if step_f <= 0.0 or weight_oz <= 0.0:
		return
	# Aroma intensity scales the LATE (whirlpool / dry-hop) additions only — a
	# high-oil hop (Citra 90) delivers far more per oz than a bittering hop
	# (Magnum 15). Boil additions are unaffected. An average hop (aroma 60 =
	# HopDatabase.AROMA_REF) is unchanged, so this only spreads hops apart.
	var is_boil := not (step == BeerRecipe.HopAddition.HopStep.WHIRLPOOL \
		or step == BeerRecipe.HopAddition.HopStep.DRY_HOP)
	step_f = HopDatabase.aroma_scaled_multiplier(step_f, HopDatabase.get_hop_by_display(variety), is_boil)
	var bbl := maxf(brewhouse_bbl, 0.1)
	var load: float = minf((weight_oz / bbl) / HOP_REF_OZ_PER_BBL, HOP_LOAD_CAP)
	for c in notes:
		p.add(c["note"], float(c["weight"]) * step_f * load)

## How much FLAVOR (not bitterness) a hop addition contributes, by step.
## Early boil = bittering, almost no surviving aroma; later = more; whirlpool
## and dry hop deliver the most (matches HopDatabase's ×1.5 / ×2 multipliers).
static func flavor_factor_for_step(step: int) -> float:
	match step:
		BeerRecipe.HopAddition.HopStep.FIRST_WORT: return 0.10
		BeerRecipe.HopAddition.HopStep.BOIL_60:    return 0.10
		BeerRecipe.HopAddition.HopStep.BOIL_30:    return 0.25
		BeerRecipe.HopAddition.HopStep.BOIL_15:    return 0.50
		BeerRecipe.HopAddition.HopStep.BOIL_10:    return 0.70
		BeerRecipe.HopAddition.HopStep.BOIL_5:     return 0.85
		BeerRecipe.HopAddition.HopStep.BOIL_0:     return 1.00
		BeerRecipe.HopAddition.HopStep.WHIRLPOOL:  return HopDatabase.WHIRLPOOL_X_MULTIPLIER
		BeerRecipe.HopAddition.HopStep.DRY_HOP:    return HopDatabase.DRY_HOP_X_MULTIPLIER
	return 1.0
