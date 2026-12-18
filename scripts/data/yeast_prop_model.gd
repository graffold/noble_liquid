# yeast_prop_model.gd — Static model of the yeast propagation ladder.
# ─────────────────────────────────────────────────────────────────────────────
# Defines each rung from a banked slant up to a pitchable slurry, plus the cell
# math that makes a propagation TANK produce a correctly-SIZED pitch. All the
# actual pitch-rate arithmetic (cells ↔ barrels) lives in YeastBatch; this file
# only adds the propagation-specific volumes, densities, and step rules.
#
# The through-line: yeast propagated in a stir-plate flask or a jacketed brink
# concentrates FAR above pitching density — so a small volume of dense slurry
# can pitch many barrels of beer. That leverage is why running a yeast company
# is profitable, and why the ladder exists at all.
#
# Used by: the (Phase-1) YeastPropagation autoload, the QA-lab bench UI, the
# cellar prop/storage tanks, and the order board.
class_name YeastPropModel

# ─── Densities ───────────────────────────────────────────────────────────────
# Cell density of a healthy, aerated culture at harvest, in MILLION viable
# cells / mL. Both stir-plate flasks and jacketed prop tanks reach roughly this.
# (Real range ~100–200 M/mL; 150 is a clean mid-point — the single dial that
# tunes how much a given slurry volume can pitch. Raise it = more leverage.)
const HARVEST_DENSITY_M_PER_ML: float = 150.0

# The light starter wort yeast is grown IN (~1.040). Kept separate from the
# beer's OG: you grow in easy wort, then pitch into the real (often bigger) beer.
const PROP_WORT_OG: float = 1.040

# ─── The ladder ──────────────────────────────────────────────────────────────
enum Stage { SLANT, FLASK_250, FLASK_1L, FLASK_2L, FLASK_5L, PROP_TANK, STORAGE }

# A slant is agar, not a liquid volume — it carries a small, fixed cell payload.
const SLANT_YIELD_B: float = 2.0

# Fixed-volume lab step-ups (mL). Each ~×volume of the last → roughly ×10 cells.
const STEP_VOLUMES_ML := {
	Stage.FLASK_250: 250.0,
	Stage.FLASK_1L:  1000.0,
	Stage.FLASK_2L:  2000.0,
	Stage.FLASK_5L:  5000.0,
}

# Where each rung physically lives (QA lab bench vs brewery cellar tank farm).
const LAB_STAGES    := [Stage.SLANT, Stage.FLASK_250, Stage.FLASK_1L, Stage.FLASK_2L, Stage.FLASK_5L]
const CELLAR_STAGES := [Stage.PROP_TANK, Stage.STORAGE]

# The order the lab bench walks the culture through (slant → 5 L flask).
const LAB_LADDER := [Stage.SLANT, Stage.FLASK_250, Stage.FLASK_1L, Stage.FLASK_2L, Stage.FLASK_5L]

static func stage_name(s: int) -> String:
	match s:
		Stage.SLANT:     return "Slant"
		Stage.FLASK_250: return "250 mL flask"
		Stage.FLASK_1L:  return "1 L flask"
		Stage.FLASK_2L:  return "2 L flask"
		Stage.FLASK_5L:  return "5 L flask"
		Stage.PROP_TANK: return "Propagation tank"
		Stage.STORAGE:   return "Storage tank"
	return "?"

static func is_lab_stage(s: int) -> bool:
	return LAB_STAGES.has(s)

static func stage_location(s: int) -> String:
	return "QA Lab" if is_lab_stage(s) else "Cellar"

# ─── Cell-yield math ─────────────────────────────────────────────────────────
## Full-density cell yield (BILLIONS) of a given volume of harvested slurry.
static func yield_for_volume_ml(ml: float) -> float:
	return ml * HARVEST_DENSITY_M_PER_ML / 1000.0

## Nominal cell yield (billions) a LAB rung grows up to.
static func stage_yield_billions(s: int) -> float:
	if s == Stage.SLANT:
		return SLANT_YIELD_B
	if STEP_VOLUMES_ML.has(s):
		return yield_for_volume_ml(STEP_VOLUMES_ML[s])
	return 0.0

# ─── Propagation tanks — rated by PITCH OUTPUT, not slurry volume ─────────────
# The player thinks in "how big a batch can this pitch", not litres of slurry.
# So a prop tank is RATED by the barrels of beer one full charge pitches, at a
# reference gravity (a standard 1.050 ale). A stronger beer or a lager needs
# more cells, so the same tank pitches proportionally fewer real barrels — the
# live figure comes from `rated_pitchable_bbl`.
#
# Sizes are indexed to the brewhouse sizes (BrewhouseSpec.all_sizes()): for each
# brewhouse you can build a tank that pitches exactly ONE batch of that size
# (×1) or FOUR (×4 — fill a bigger fermenter, cover several brews, or sell the
# surplus). The tank's physical vessel size falls out of the cells that requires.
const REF_OG: float      = 1.050    # gravity a tank's rating is quoted at
const REF_IS_LAGER: bool = false    # ...on a standard ale pitch
const PITCH_MULTIPLIERS := [1, 4]   # ×1 (one batch) or ×4 (four)

## Cells (billions) a full charge of a tank rated for `rated_bbl` holds.
static func rated_charge_billions(rated_bbl: float) -> float:
	return YeastBatch.ideal_cell_count_billions(rated_bbl, REF_OG, REF_IS_LAGER)

## The tank's real vessel size — the slurry volume (BBL) it must hold at harvest
## density to carry that charge. (e.g. a tank rated to pitch 15 BBL ≈ 1 BBL of
## slurry; rated to pitch 250 BBL ≈ 16 BBL of slurry.)
static func rated_slurry_bbl(rated_bbl: float) -> float:
	var ml: float = rated_charge_billions(rated_bbl) * 1000.0 / HARVEST_DENSITY_M_PER_ML
	return ml / YeastBatch.ML_PER_BBL

## How many BBL of ACTUAL beer (`og`, `is_lager`) a full charge pitches, at
## `viability`. At the reference (1.050 ale, 100% viable) this == rated_bbl;
## for a lager or a big beer it's less.
static func rated_pitchable_bbl(rated_bbl: float, viability: float, og: float, is_lager: bool) -> float:
	return YeastBatch.pitchable_bbl(rated_charge_billions(rated_bbl), viability, og, is_lager)

## Buildable prop-tank catalog — a ×1 and ×4 tank per brewhouse size. Each entry:
##   { brewhouse_bbl, mult, rated_bbl, slurry_bbl, name }
static func tank_catalog() -> Array:
	var out: Array = []
	for b in BrewhouseSpec.all_sizes():
		for m in PITCH_MULTIPLIERS:
			var rb: float = float(b * m)
			out.append({
				"brewhouse_bbl": b,
				"mult": m,
				"rated_bbl": rb,
				"slurry_bbl": rated_slurry_bbl(rb),
				"name": "Prop tank · pitches %d BBL (×%d of a %d BBL brewhouse)" % [int(rb), m, b],
			})
	return out

# ─── Over-sizing guidance ────────────────────────────────────────────────────
# Tanks are rated on a standard 1.050 ale. A lager or a strong beer needs more
# cells per barrel, so the same tank pitches FEWER real barrels — the player
# should OVER-SIZE for those. These drive that lesson in the build/pitch UI.

## Tank rating (reference-ale BBL) needed to fully pitch `target_bbl` of a real
## beer at `og`/`is_lager`, allowing for slurry `viability`. e.g. a 15 BBL batch
## of a 1.055 lager needs a tank rated ~33 BBL — a 15 BBL brewhouse's ×4, not ×1.
static func rating_needed_for(target_bbl: float, og: float, is_lager: bool, viability: float = 0.90) -> float:
	var cells: float = YeastBatch.ideal_cell_count_billions(target_bbl, og, is_lager)
	if viability > 0.0:
		cells /= viability
	var per_rated: float = rated_charge_billions(1.0)
	if per_rated <= 0.0:
		return 0.0
	return cells / per_rated

## Coverage of a `rated_bbl` tank against a `target_bbl` batch of a real beer:
## 1.0 = exactly covers, <1.0 = under-sized (won't fully pitch), >1.0 = headroom.
static func coverage(rated_bbl: float, target_bbl: float, og: float, is_lager: bool, viability: float = 0.90) -> float:
	if target_bbl <= 0.0:
		return 1.0
	return rated_pitchable_bbl(rated_bbl, viability, og, is_lager) / target_bbl

## Smallest catalog tank that fully pitches `target_bbl` of this beer, or an empty
## Dictionary if even the biggest can't. Same entry shape as tank_catalog().
static func recommend_tank(target_bbl: float, og: float, is_lager: bool, viability: float = 0.90) -> Dictionary:
	var need: float = rating_needed_for(target_bbl, og, is_lager, viability)
	var best: Dictionary = {}
	for t in tank_catalog():
		if float(t["rated_bbl"]) >= need:
			if best.is_empty() or float(t["rated_bbl"]) < float(best["rated_bbl"]):
				best = t
	return best

# ─── The step rule (what forces the ladder) ──────────────────────────────────
# You can only grow a culture into the next volume if the culture you pitch in
# seeds it at MIN_STEP_PITCH_M_PER_ML or better. Below that it is under-pitched:
# slow, stressed, and far more prone to picking up a wild contaminant. This is
# what caps a healthy step at roughly ×10–15 and stops the player jumping from a
# slant straight to a brink. (Prop tanks are fed-batch, so the cellar step is
# advisory — see YeastPropagation for how a stressed step raises contam risk.)
const MIN_STEP_PITCH_M_PER_ML: float = 10.0   # million cells / mL to seed a step

## Minimum viable cells (billions) needed to healthily seed `target_ml`.
static func min_cells_to_seed_volume_billions(ml: float) -> float:
	return ml * MIN_STEP_PITCH_M_PER_ML / 1000.0

## Can `cells_B` viable-billions healthily seed a step of `target_ml`?
static func can_seed_volume(cells_b: float, target_ml: float) -> bool:
	return cells_b >= min_cells_to_seed_volume_billions(target_ml)

## The seed pitch rate (M cells / mL) a `cells_b` culture gives a `target_ml`
## step — 1.0 == exactly the healthy minimum, <1.0 == under-pitched & stressed.
static func step_seed_health(cells_b: float, target_ml: float) -> float:
	var need: float = min_cells_to_seed_volume_billions(target_ml)
	if need <= 0.0:
		return 1.0
	return cells_b / need
