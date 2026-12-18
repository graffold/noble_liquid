# yeast_batch.gd — Data object representing a single harvested yeast sample.
# Created when the player harvests yeast from a fermentor cone.
# Tracks generation, viability, cell count, and shelf life.
class_name YeastBatch

## Which harvest method was used
enum HarvestMethod { VESSEL, CONE_TO_CONE }

# ─── Identity ───────────────────────────────────────────────────────────
var yeast_name: String = ""          # Display name from YeastDatabase (e.g. "Pacific Hoppy")
var yeast_family: int = 0            # BeerStyleDatabase.YeastFamily enum
var source_brew_id: int = -1         # Brew Log ID of the beer this yeast came from
var source_recipe_name: String = ""  # Name of the recipe it fermented

# ─── Generation & Health ────────────────────────────────────────────────
var generation: int = 1              # Each harvest increments by 1
var viability: float = 0.97          # 0.0–1.0 (percentage of live cells)
var cell_count_billions: float = 0.0 # Estimated cell count (billions)
var pitch_rate_status: String = ""   # "Under", "Optimal", "Over" — set at pitch time

# ─── Harvest Info ───────────────────────────────────────────────────────
var harvest_method: int = HarvestMethod.VESSEL
var harvest_game_day: int = 0        # Game day when harvested
var hours_since_harvest: float = 0.0 # Ticked by YeastInventory each game-hour

var slurry_pints: float = 0.0        # What actually went into the keg (visible without a count)
var source_bbl: float = 5.0          # Size of the tank it came from — "tanks" are measured against it
var harvest_result: Dictionary = {}  # Waste-out minigame result (session only — lessons grade from it)

# ─── Flags ──────────────────────────────────────────────────────────────
var cell_count_known: bool = false    # True only after a cell count at the QA microscope
var is_expired: bool = false          # True if vessel yeast sat > 48 hours or cone yeast wasn't used same day
var was_pitched: bool = false         # True once this batch has been used

# ─── Off-Flavor Burden ─────────────────────────────────────────────────
# If yeast was harvested while diacetyl/acetaldehyde were above trace,
# the burden carries over: the next batch will take longer to clean up.
var diacetyl_at_harvest: float = 0.0       # off-flavor level when harvested
var acetaldehyde_at_harvest: float = 0.0
var off_flavor_burden: float = 0.0         # combined burden (0 = clean harvest, 1 = severe)

# ─── Contamination (from propagation) ───────────────────────────────────
# A propagated culture that picked up a wild yeast/bacteria carries the
# infection here. Pitching or shipping a contaminated batch is a fail-state
# (ruins the beer / bounces the delivery). contamination_risk is the standing
# 0–1 odds a plate check would flag, even when not (yet) infected.
var contaminated: bool = false
var contamination_risk: float = 0.0

# ─── Generation → Viability Curves ──────────────────────────────────────
# These define the BASE viability when yeast is first harvested.
# Vessel harvests get the full value; Cone-to-Cone gets a slight penalty.

## Returns the base viability for a given generation.
## Gen 1-5: 95-99%   Gen 6-10: 90-95%   Gen 10+: drops faster
static func base_viability_for_generation(gen: int) -> float:
	if gen <= 1:
		return 0.99
	elif gen <= 3:
		return lerp(0.97, 0.96, float(gen - 2) / 2.0)
	elif gen <= 5:
		return lerp(0.96, 0.95, float(gen - 4) / 2.0)
	elif gen <= 7:
		return lerp(0.95, 0.93, float(gen - 6) / 2.0)
	elif gen <= 10:
		return lerp(0.93, 0.88, float(gen - 8) / 3.0)
	else:
		# Beyond gen 10: drops ~2% per generation, floor at 0.60
		return maxf(0.88 - (gen - 10) * 0.02, 0.60)

## Returns a variance multiplier for cell count based on generation.
## Higher generation = more unpredictable cell counts.
static func cell_count_variance_for_generation(gen: int) -> float:
	if gen <= 3:
		return 0.02   # ±2%
	elif gen <= 7:
		return 0.05   # ±5%
	elif gen <= 10:
		return 0.10   # ±10%
	else:
		return 0.18   # ±18% — risky territory

## Returns a text label describing the generation health tier.
static func generation_health_label(gen: int) -> String:
	if gen <= 3:
		return "Strong Growth"
	elif gen <= 7:
		return "Peak Consistency"
	elif gen <= 9:
		return "Increasing Variability"
	else:
		return "Risk of Drift"

## ── Pitch-rate model ────────────────────────────────────────────────────
## Standard professional pitching rates, in MILLION cells / mL / °Plato.
## Ales pitch ~0.75M; lagers pitch ~2× that (colder & slower — need more cells).
const PITCH_RATE_ALE_M: float   = 0.75
const PITCH_RATE_LAGER_M: float = 1.5
const ML_PER_BBL: float         = 117348.0   # 1 US beer barrel = 31 US gal

## Convert specific gravity (e.g. 1.050) to degrees Plato (low-gravity approx).
static func og_to_plato(og: float) -> float:
	return (og - 1.0) * 259.0

## Ideal number of VIABLE cells (in BILLIONS) to correctly pitch `bbl` barrels
## of wort at gravity `og`.
##   cells = rate[M/mL/°P] × volume[mL] × °Plato  → count in MILLIONS
##   millions ÷ 1000 = billions
## e.g. a 5 gal (0.16 BBL) 1.050 ale → ~184 B (one pack + a starter), matching
## real-world pitching charts.
static func ideal_cell_count_billions(bbl: float, og: float, is_lager: bool) -> float:
	var ml: float = bbl * ML_PER_BBL
	var plato: float = og_to_plato(og)
	var rate: float = PITCH_RATE_LAGER_M if is_lager else PITCH_RATE_ALE_M
	return (rate * ml * plato) / 1000.0

## Inverse of the above — how many BARRELS of `og` wort a slurry of
## `cell_count_billions` cells at `viability` can correctly pitch. Only LIVE
## cells count toward a pitch, so a low-viability slurry pitches proportionally
## fewer barrels. This is what sizes a propagated "pitchable".
static func pitchable_bbl(cell_count_billions: float, viability: float, og: float, is_lager: bool) -> float:
	var per_bbl: float = ideal_cell_count_billions(1.0, og, is_lager)
	if per_bbl <= 0.0:
		return 0.0
	var viable: float = cell_count_billions * clampf(viability, 0.0, 1.0)
	return viable / per_bbl

## Convenience: how many BBL of `og` wort THIS batch can pitch (uses its own
## cell count and viability).
func pitchable_bbl_at(og: float, is_lager: bool) -> float:
	return YeastBatch.pitchable_bbl(cell_count_billions, viability, og, is_lager)

## ── Harvest size rule ───────────────────────────────────────────────────
## A PERFECT harvest from an X-BBL tank pitches 2 tanks of X BBL of a
## normal-gravity ale. Mistakes scale it down (apply_harvest_result); Yeast
## Handling skill scales it up to 2.5. Bigger beers and lagers need more cells,
## so the same harvest covers fewer of them (ideal_cell_count_billions).
const PERFECT_HARVEST_TANKS: float = 2.0
const STANDARD_OG: float = 1.048
const MAX_SKILL_BONUS: float = 0.25   # Yeast Handling 100 → +25% (2.5 tanks)

## Live cells one normal-gravity ale tank of `bbl` needs.
static func standard_tank_cells(bbl: float) -> float:
	return ideal_cell_count_billions(bbl, STANDARD_OG, false)

## How many tanks of `bbl` at `og` this batch's LIVE cells can pitch.
func tanks_at(bbl: float, og: float, is_lager: bool) -> float:
	var need: float = ideal_cell_count_billions(bbl, og, is_lager)
	if need <= 0.0:
		return 0.0
	return cell_count_billions * viability / need

## Take `billions` cells out of this batch for a pitch. Returns what was taken.
## The batch is used up once less than ~1% of a tank is left.
func take_cells(billions: float) -> float:
	var taken: float = clampf(billions, 0.0, cell_count_billions)
	cell_count_billions -= taken
	if cell_count_billions * viability < standard_tank_cells(source_bbl) * 0.01:
		cell_count_billions = 0.0
		was_pitched = true
	return taken

## Apply the waste-out minigame and the harvest conditions to a fresh batch.
## `floc_mult` = the tank's harvest-timing multiplier (early 0.4/0.7, late 0.9);
## `skill` = the harvester's Yeast Handling (0-100).
static func apply_harvest_result(batch: YeastBatch, result: Dictionary, floc_mult: float, skill: float) -> void:
	batch.slurry_pints = float(result.get("harvested_pints", 0.0))
	batch.harvest_result = result.duplicate()
	# Trub in the keg drags viability down.
	var contamination: float = clampf(float(result.get("contamination", 0.0)), 0.0, 1.0)
	batch.viability = clampf(batch.viability - contamination * 0.25, 0.0, 1.0)
	var mult: float = clampf(float(result.get("good_capture", 0.5)), 0.0, 1.0)
	mult *= clampf(float(result.get("good_zone_scale", 1.0)), 0.0, 1.0)
	mult *= floc_mult
	# Stressed fermentation (off-flavors at harvest) = fewer, weaker cells.
	mult *= 1.0 - 0.3 * batch.off_flavor_burden
	mult *= 1.0 + MAX_SKILL_BONUS * clampf(skill, 0.0, 100.0) / 100.0
	batch.cell_count_billions = maxf(batch.cell_count_billions * mult, 1.0)
	if floc_mult < 0.9:
		batch.viability = clampf(batch.viability - (1.0 - floc_mult) * 0.05, 0.0, 1.0)

## Create a harvested yeast batch from a fermentor's current state.
static func harvest_from_tank(tank, method: int) -> YeastBatch:
	var batch = YeastBatch.new()
	batch.harvest_method = method

	# Pull yeast info from the tank
	batch.source_brew_id = tank.brew_id
	batch.source_recipe_name = tank.recipe_name
	batch.generation = tank.yeast_generation + 1  # Next generation

	# Look up yeast name from batch_data or default
	var yeast_used: String = tank.batch_data.get("yeast_name", "")
	if yeast_used == "":
		yeast_used = tank.batch_data.get("yeast", "Unknown Yeast")
	batch.yeast_name = yeast_used
	batch.yeast_family = tank.batch_data.get("yeast_family", 0)

	# Calculate viability based on generation
	var base_viab: float = base_viability_for_generation(batch.generation)
	if method == HarvestMethod.CONE_TO_CONE:
		# Cone-to-cone loses ~2-4% viability due to less controlled handling
		base_viab -= randf_range(0.02, 0.04)
	# Biotransformation dry hopping penalty — hop oils/acids stress yeast during
	# active fermentation, reducing the harvested yeast's viability.
	var biotrans_penalty: float = 0.0
	if "biotrans_viability_penalty" in tank:
		biotrans_penalty = tank.biotrans_viability_penalty
	base_viab -= biotrans_penalty
	batch.viability = clampf(base_viab, 0.0, 1.0)

	# Cell count — the PERFECT-harvest ceiling: enough LIVE cells for
	# PERFECT_HARVEST_TANKS normal-gravity tanks of this size. The minigame and
	# harvest conditions scale it down afterwards (apply_harvest_result).
	batch.source_bbl = maxf(float(tank.current_bbl), 0.1)
	var perfect_live: float = PERFECT_HARVEST_TANKS * standard_tank_cells(batch.source_bbl)
	var variance: float = cell_count_variance_for_generation(batch.generation)
	var jitter: float = randf_range(-variance, variance)
	batch.cell_count_billions = maxf(perfect_live / maxf(batch.viability, 0.01) * (1.0 + jitter), 10.0)

	# Unknown until the player counts a sample at the QA lab microscope.
	batch.cell_count_known = false

	# Capture off-flavor levels at harvest time
	# If above trace, this yeast carries a burden into the next batch
	batch.diacetyl_at_harvest = tank.diacetyl_level
	batch.acetaldehyde_at_harvest = tank.acetaldehyde_level
	var dia_burden: float = maxf(tank.diacetyl_level - 0.05, 0.0) / 0.30  # normalize: 0.05=0, 0.35=1
	var acet_burden: float = maxf(tank.acetaldehyde_level - 0.05, 0.0) / 0.30
	batch.off_flavor_burden = clampf(maxf(dia_burden, acet_burden), 0.0, 1.0)

	# Harvest timing
	var tm = Engine.get_singleton("TimeManager") if Engine.has_singleton("TimeManager") else null
	if tm == null:
		# Try autoload path
		var tree = Engine.get_main_loop() as SceneTree
		if tree:
			tm = tree.root.get_node_or_null("TimeManager")
	if tm and tm.has_method("get_game_day"):
		batch.harvest_game_day = tm.get_game_day()
	else:
		batch.harvest_game_day = 0

	return batch

## Tick time forward (called each game-day by YeastInventory).
## Vessel yeast is stable for 48 hours, then viability starts dropping.
## Cone-to-cone yeast must be used the same day it's harvested.
func tick_day() -> void:
	hours_since_harvest += 24.0

	if harvest_method == HarvestMethod.CONE_TO_CONE:
		# Cone-to-cone: must be used the same brew day
		if hours_since_harvest > 24.0:
			is_expired = true
			viability = maxf(viability - 0.10, 0.0)
	else:
		# Vessel storage: stable for 48 hours, then declines
		if hours_since_harvest > 48.0:
			var days_past_fresh: float = (hours_since_harvest - 48.0) / 24.0
			viability = maxf(viability - days_past_fresh * 0.03, 0.0)
			if viability < 0.50:
				is_expired = true

## Determine the pitch rate status when pitching into a target batch.
## Returns "Under", "Optimal", or "Over".
func evaluate_pitch_rate(target_bbl: float, target_og: float, target_is_lager: bool) -> String:
	var ideal: float = ideal_cell_count_billions(target_bbl, target_og, target_is_lager)
	if ideal <= 0.0:
		return "Unknown"
	# Only live cells contribute to the pitch.
	var viable: float = cell_count_billions * viability
	var ratio: float = viable / ideal
	if ratio < 0.75:
		return "Under"
	elif ratio > 1.50:
		return "Over"
	else:
		return "Optimal"

## Serialize for saving.
func to_dict() -> Dictionary:
	return {
		"yeast_name": yeast_name,
		"yeast_family": yeast_family,
		"source_brew_id": source_brew_id,
		"source_recipe_name": source_recipe_name,
		"generation": generation,
		"viability": viability,
		"cell_count_billions": cell_count_billions,
		"harvest_method": harvest_method,
		"harvest_game_day": harvest_game_day,
		"hours_since_harvest": hours_since_harvest,
		"cell_count_known": cell_count_known,
		"slurry_pints": slurry_pints,
		"source_bbl": source_bbl,
		"is_expired": is_expired,
		"was_pitched": was_pitched,
		"diacetyl_at_harvest": diacetyl_at_harvest,
		"acetaldehyde_at_harvest": acetaldehyde_at_harvest,
		"off_flavor_burden": off_flavor_burden,
		"contaminated": contaminated,
		"contamination_risk": contamination_risk,
	}

## Deserialize from save data.
static func from_dict(data: Dictionary) -> YeastBatch:
	var b = YeastBatch.new()
	b.yeast_name = data.get("yeast_name", "")
	b.yeast_family = int(data.get("yeast_family", 0))
	b.source_brew_id = int(data.get("source_brew_id", -1))
	b.source_recipe_name = data.get("source_recipe_name", "")
	b.generation = int(data.get("generation", 1))
	b.viability = data.get("viability", 0.97)
	b.cell_count_billions = data.get("cell_count_billions", 0.0)
	b.harvest_method = int(data.get("harvest_method", 0))
	b.harvest_game_day = int(data.get("harvest_game_day", 0))
	b.hours_since_harvest = data.get("hours_since_harvest", 0.0)
	b.cell_count_known = data.get("cell_count_known", false)
	b.slurry_pints = float(data.get("slurry_pints", 0.0))
	b.source_bbl = float(data.get("source_bbl", 5.0))
	b.is_expired = data.get("is_expired", false)
	b.was_pitched = data.get("was_pitched", false)
	b.diacetyl_at_harvest = data.get("diacetyl_at_harvest", 0.0)
	b.acetaldehyde_at_harvest = data.get("acetaldehyde_at_harvest", 0.0)
	b.off_flavor_burden = data.get("off_flavor_burden", 0.0)
	b.contaminated = data.get("contaminated", false)
	b.contamination_risk = data.get("contamination_risk", 0.0)
	return b
