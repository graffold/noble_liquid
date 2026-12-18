# yeast_propagation.gd — Autoload "YeastPropagation".
# ─────────────────────────────────────────────────────────────────────────────
# The yeast side of the game's "grow-it-yourself" loop, the counterpart to the
# malt house / pelletizer. It owns:
#   • the SLANT BANK — banked strains frozen at Gen 1, kept for months.
#   • one active PROPAGATION CULTURE — a slant stepped up the ladder
#     (slant → 250 mL → 1 L → 2 L → 5 L flask → propagation tank → storage),
#     one rung per overnight, up to a target the player set.
#
# Cell counts, viability, pitch sizing and tank ratings all come from
# YeastBatch (pitch math) + YeastPropModel (ladder stages). Contamination is a
# REAL fail-state: each lab/tank transfer can pick up a wild bug — worse when a
# step is under-seeded — and a plate check (run_plate) reveals it before the
# player pitches or ships an infected culture.
#
# Load-and-wait like the malt house: readiness is CALENDAR-based (a step
# finishes the next morning), advanced by the sleep day-roll (`_on_day_changed`,
# driven from end_day_hud since TimeManager.day_changed is dead). Saved via
# SaveSystem key "yeast_prop".
#
# This is Phase 1 (data + autoload). The QA-lab room, cellar tanks and the
# order board (later phases) drive their UI through this singleton.
extends Node

signal culture_changed        # active culture started / advanced / finished / cleared
signal slant_bank_changed     # a slant banked / withdrawn / aged out

# ─── Tuning ───────────────────────────────────────────────────────────────────
const SLANT_VIABILITY: float      = 0.98    # a fresh single-colony slant
const SLANT_DECAY_PER_DAY: float  = 0.0015  # slants keep for many months
const STEP_VIABILITY_DRIFT: float = 0.01    # viability lost per transfer
const STEP_BASE_CONTAM: float     = 0.06    # base infection chance, open lab step
const PROP_STEP_CONTAM: float     = 0.03    # closed, fed-batch prop tank — safer
const DAYS_PER_STEP: int          = 1       # one rung per morning

# What full lab competence (sanitation + yeast handling, + strain familiarity)
# buys you. Skill is read from LearningSystem; 0 = a raw novice.
const CONTAM_SKILL_CUT: float  = 0.75    # up to −75% infection chance
const DRIFT_SKILL_CUT: float   = 0.60    # up to −60% viability loss per step
const YIELD_SKILL_BONUS: float = 0.25    # up to +25% cells on lab steps
const XP_PER_STEP: float       = 3.0     # practice earned per rung climbed
const XP_PER_PLATE: float      = 2.0     # ...and per QA plate streaked

# A propagation tank grows its charge IN wort ≈ its slurry volume (BBL → gal).
const WORT_GAL_PER_BBL: float  = 31.0

# ─── State ────────────────────────────────────────────────────────────────────
# Slant bank: Array of { id, strain, family, gen, viability, day_banked }.
var slant_bank: Array = []
# Active culture (empty = idle). Keys:
#   strain, family, gen, stage (YeastPropModel.Stage), cells_b, viability,
#   contam (0..1 hidden risk meter), infected (bool), plated, count_known,
#   target_stage, rated_bbl (for the prop-tank stage), stage_day_started,
#   stage_start_minute.
var culture: Dictionary = {}
var _next_slant_id: int = 1

# Wort set aside from brews (at knockout) that prop tanks grow their charge in.
var wort_reserve_gal: float = 0.0

# ─── Time helpers (same pattern as MaltHouseState) ────────────────────────────
func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

func _now_minute() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	return float(tm.minute_of_day) if tm else 0.0

# ─── Lab competence (LearningSystem skills + strain knowledge) ────────────────
func _skill(id: String) -> float:
	var ls = get_node_or_null("/root/LearningSystem")
	return float(ls.skill(id)) if ls else 0.0

## 0..1 overall lab competence. Sanitation is the everyday driver; yeast_handling
## (mentor-gated) deepens it; knowing the strain adds a small nudge. A raw novice
## reads 0 (full contamination risk, no yield bonus).
func _lab_competence() -> float:
	var san: float = _skill("sanitation") / 100.0
	var yh: float = _skill("yeast_handling") / 100.0
	var base: float = 0.6 * san + 0.4 * yh
	return clampf(base + _strain_familiarity() * 0.15, 0.0, 1.0)

func _strain_familiarity() -> float:
	if not is_busy():
		return 0.0
	var yk = get_node_or_null("/root/YeastKnowledge")
	if yk == null or not yk.has_method("get_brand_level"):
		return 0.0
	return clampf(float(yk.get_brand_level(String(culture.get("strain", "")))) / 100.0, 0.0, 1.0)

## Reward lab practice. sanitation is always trainable; yeast_handling is mentor-
## gated so add_practice safely no-ops there until it's unlocked.
func _award_lab_xp(amount: float) -> void:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return
	ls.add_practice("sanitation", amount)
	ls.add_practice("yeast_handling", amount)

# ─── Wort reserve ─────────────────────────────────────────────────────────────
func add_wort_reserve(gal: float) -> void:
	wort_reserve_gal = maxf(0.0, wort_reserve_gal + gal)
	culture_changed.emit()

func consume_wort_reserve(gal: float) -> bool:
	if gal > wort_reserve_gal + 0.001:
		return false
	wort_reserve_gal = maxf(0.0, wort_reserve_gal - gal)
	culture_changed.emit()
	return true

## Gallons of wort a prop tank rated for `rated_bbl` needs to grow its charge.
static func wort_needed_for_prop(rated_bbl: float) -> float:
	return YeastPropModel.rated_slurry_bbl(rated_bbl) * WORT_GAL_PER_BBL

# ─── Slant bank ───────────────────────────────────────────────────────────────
## Bank a strain onto a slant (a fresh, long-lived Gen-1 seed). Returns the slant.
func bank_slant(strain: String, family: int, gen: int = 1, viability: float = SLANT_VIABILITY) -> Dictionary:
	var s := {
		"id":         _next_slant_id,
		"strain":     strain,
		"family":     family,
		"gen":        max(1, gen),
		"viability":  clampf(viability, 0.0, 1.0),
		"day_banked": _today(),
	}
	_next_slant_id += 1
	slant_bank.append(s)
	slant_bank_changed.emit()
	return s

## Re-isolate a slant from a harvested batch. Single-colony isolation freezes the
## strain and resets it to a fresh Gen 1 — the whole point of banking your house
## strain instead of endlessly re-pitching a drifting cone harvest.
func bank_slant_from_batch(batch) -> Dictionary:
	if batch == null:
		return {}
	return bank_slant(batch.yeast_name, batch.yeast_family, 1, SLANT_VIABILITY)

func get_slant(id: int) -> Dictionary:
	for s in slant_bank:
		if int(s["id"]) == id:
			return s
	return {}

func discard_slant(id: int) -> void:
	for i in range(slant_bank.size()):
		if int(slant_bank[i]["id"]) == id:
			slant_bank.remove_at(i)
			slant_bank_changed.emit()
			return

func _age_slants() -> void:
	if slant_bank.is_empty():
		return
	for s in slant_bank:
		s["viability"] = maxf(float(s["viability"]) - SLANT_DECAY_PER_DAY, 0.0)
	slant_bank_changed.emit()

# ─── Culture lifecycle ────────────────────────────────────────────────────────
func is_busy() -> bool:
	return not culture.is_empty()

## Whether the culture has climbed to (or past) the stage the player targeted.
func at_target() -> bool:
	return is_busy() and int(culture["stage"]) >= int(culture["target_stage"])

## True once the current step has finished (the next morning after it started).
func step_ready() -> bool:
	if not is_busy() or at_target():
		return false
	var d0 = int(culture.get("stage_day_started", _today()))
	if d0 > _today():
		# Self-heal a future stamp (calendar rewind) so it can't get stuck.
		culture["stage_day_started"] = _today()
		d0 = _today()
	return (_today() - d0) >= DAYS_PER_STEP

## Start a new culture from a banked slant, targeting `target_stage`. For a prop
## tank target, pass the tank's `rated_bbl` (barrels of 1.050 ale it's rated to
## pitch — see YeastPropModel.tank_catalog). Returns "" on success, else an error.
func start_from_slant(id: int, target_stage: int, rated_bbl: float = 0.0) -> String:
	if is_busy():
		return "The propagation bench is already running a culture."
	var s := get_slant(id)
	if s.is_empty():
		return "That slant isn't in the bank."
	if target_stage < YeastPropModel.Stage.FLASK_250:
		return "Pick a step to grow the slant up to."
	if target_stage >= YeastPropModel.Stage.PROP_TANK and rated_bbl <= 0.0:
		return "Choose a propagation tank size for the tank stage."
	culture = {
		"strain":             String(s["strain"]),
		"family":             int(s["family"]),
		"gen":                int(s["gen"]),
		"stage":              YeastPropModel.Stage.SLANT,
		"cells_b":            YeastPropModel.SLANT_YIELD_B,
		"viability":          float(s["viability"]),
		"contam":             0.0,
		"infected":           false,
		"plated":             false,
		"count_known":        true,   # a fresh slant is a known starting point
		"target_stage":       int(target_stage),
		"rated_bbl":          float(rated_bbl),
		"stage_day_started":  _today(),
		"stage_start_minute": _now_minute(),
	}
	discard_slant(id)   # the slant is consumed into the culture
	culture_changed.emit()
	return ""

## Raise the target so a culture already at (or near) the 5 L flask keeps climbing
## into a prop tank of the given rating. No-op if the culture is idle.
func set_target(target_stage: int, rated_bbl: float = -1.0) -> void:
	if not is_busy():
		return
	if rated_bbl >= 0.0:
		culture["rated_bbl"] = float(rated_bbl)
	# Don't let the culture aim for a tank stage with no size set (would grow to
	# zero cells) — cap it at the 5 L flask until a size is chosen.
	if target_stage >= YeastPropModel.Stage.PROP_TANK and float(culture.get("rated_bbl", 0.0)) <= 0.0:
		target_stage = YeastPropModel.Stage.FLASK_5L
	culture["target_stage"] = int(target_stage)
	culture_changed.emit()

func discard_culture() -> void:
	culture = {}
	culture_changed.emit()

# ─── Day roll (driven by end_day_hud sleep path) ─────────────────────────────
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_age_slants()
	_advance_culture()

func _advance_culture() -> void:
	if not is_busy() or at_target():
		return
	if not step_ready():
		return
	_advance_one_stage()

func _advance_one_stage() -> void:
	var to_stage: int = int(culture["stage"]) + 1
	if to_stage > int(culture["target_stage"]):
		return

	# Growing into a propagation tank consumes reserved wort (≈ its slurry volume).
	# No wort → the step can't run: hold at the current rung and flag it so the UI
	# can tell the player to reserve wort at knockout. It retries each morning.
	if to_stage == YeastPropModel.Stage.PROP_TANK:
		var need: float = wort_needed_for_prop(float(culture.get("rated_bbl", 0.0)))
		if not consume_wort_reserve(need):
			culture["wort_blocked"] = true
			culture_changed.emit()
			return
	culture["wort_blocked"] = false

	# Seed health: how well the current culture pitches the step it grows into.
	# Under-seeding a step (too few viable cells for the new volume) stresses the
	# yeast and opens the door to contamination.
	var health: float = 1.0
	var target_ml: float = _stage_volume_ml(to_stage)
	if target_ml > 0.0:
		var viable_b: float = float(culture["cells_b"]) * float(culture["viability"])
		health = YeastPropModel.step_seed_health(viable_b, target_ml)

	culture["cells_b"] = _stage_cells(to_stage)
	# Skilled, careful handling loses less viability per transfer.
	var drift: float = STEP_VIABILITY_DRIFT * (1.0 - _lab_competence() * DRIFT_SKILL_CUT)
	culture["viability"] = maxf(float(culture["viability"]) - drift, 0.0)
	culture["stage"] = to_stage
	culture["count_known"] = false    # new volume — recount to KNOW the numbers
	culture["plated"] = false         # and re-plate to re-clear it
	culture["stage_day_started"] = _today()
	culture["stage_start_minute"] = _now_minute()
	_roll_contamination(to_stage, health)
	_award_lab_xp(XP_PER_STEP)
	culture_changed.emit()

func _stage_volume_ml(stage: int) -> float:
	if YeastPropModel.STEP_VOLUMES_ML.has(stage):
		return float(YeastPropModel.STEP_VOLUMES_ML[stage])
	return 0.0

## Cells (billions) the culture holds once it reaches `stage`.
func _stage_cells(stage: int) -> float:
	if stage == YeastPropModel.Stage.PROP_TANK:
		return YeastPropModel.rated_charge_billions(float(culture.get("rated_bbl", 0.0)))
	if stage == YeastPropModel.Stage.STORAGE:
		return float(culture["cells_b"])   # cold storage holds the prop charge
	# Lab flask steps: skilled propagation packs in more cells (better step-seed
	# health downstream). Prop-tank/storage yields are physical, so no bonus there.
	return YeastPropModel.stage_yield_billions(stage) * (1.0 + _lab_competence() * YIELD_SKILL_BONUS)

## Roll for a wild contaminant on a transfer. Slant/storage steps don't roll
## (nothing new is inoculated). Under-seeded steps roll higher.
func _roll_contamination(stage: int, seed_health: float) -> void:
	if stage == YeastPropModel.Stage.SLANT or stage == YeastPropModel.Stage.STORAGE:
		return
	if bool(culture.get("infected", false)):
		return   # already infected — it stays infected
	var base: float = PROP_STEP_CONTAM if stage == YeastPropModel.Stage.PROP_TANK else STEP_BASE_CONTAM
	var risk: float = base
	if seed_health < 1.0:
		risk = base * clampf(2.0 - seed_health, 1.0, 3.0)
	# Sterile technique + yeast handling cut the odds of picking up a wild bug.
	risk *= (1.0 - _lab_competence() * CONTAM_SKILL_CUT)
	culture["contam"] = clampf(float(culture.get("contam", 0.0)) + risk, 0.0, 1.0)
	if randf() < risk:
		culture["infected"] = true

# ─── QA (active stations at the microscope) ──────────────────────────────────
## Cell count + viability stain — turns the ESTIMATED numbers into KNOWN ones.
func run_cell_count() -> Dictionary:
	if not is_busy():
		return {}
	culture["count_known"] = true
	culture_changed.emit()
	return { "cells_b": float(culture["cells_b"]), "viability": float(culture["viability"]) }

## Streak a plate — reveals contamination. Returns true if CLEAN, false if a
## wild bug is present.
func run_plate() -> bool:
	if not is_busy():
		return true
	culture["plated"] = true
	_award_lab_xp(XP_PER_PLATE)
	culture_changed.emit()
	return not bool(culture.get("infected", false))

# ─── Reads for UI / other systems ─────────────────────────────────────────────
func culture_stage() -> int:
	return int(culture.get("stage", -1)) if is_busy() else -1

func culture_stage_name() -> String:
	if not is_busy():
		return "Idle"
	return YeastPropModel.stage_name(int(culture["stage"]))

## How many BBL of `og` beer the current culture can pitch right now.
func culture_pitchable_bbl(og: float, is_lager: bool) -> float:
	if not is_busy():
		return 0.0
	return YeastBatch.pitchable_bbl(float(culture["cells_b"]), float(culture["viability"]), og, is_lager)

## 0..1 progress through the CURRENT step (start → next morning). For the banner.
func step_progress() -> float:
	if not is_busy() or at_target():
		return 1.0
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	var d0: int = int(culture.get("stage_day_started", _today()))
	var m0: float = float(culture.get("stage_start_minute", 0.0))
	var start_min: float = float(d0) * 1440.0 + m0
	var ready_min: float = float(d0 + DAYS_PER_STEP) * 1440.0
	var now_min: float = float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)
	var span: float = ready_min - start_min
	if span <= 0.0:
		return 1.0
	return clampf((now_min - start_min) / span, 0.0, 1.0)

# ─── Harvest the culture into a pitchable YeastBatch ──────────────────────────
## Build a YeastBatch from the current culture (for pitching, storing, or
## selling) and clear the bench. Returns the YeastBatch, or null if idle.
func withdraw_batch():
	if not is_busy():
		return null
	var b = YeastBatch.new()
	b.yeast_name          = String(culture["strain"])
	b.yeast_family        = int(culture["family"])
	b.generation          = int(culture["gen"])
	b.viability           = float(culture["viability"])
	b.cell_count_billions = float(culture["cells_b"])
	b.cell_count_known    = bool(culture.get("count_known", false))
	b.harvest_method      = YeastBatch.HarvestMethod.VESSEL
	b.harvest_game_day    = _today()
	b.contaminated        = bool(culture.get("infected", false))
	b.contamination_risk  = float(culture.get("contam", 0.0))
	culture = {}
	culture_changed.emit()
	return b

## Withdraw and drop the batch straight into YeastInventory storage. True on ok.
func withdraw_to_inventory() -> bool:
	var b = withdraw_batch()
	if b == null:
		return false
	var yi = get_node_or_null("/root/YeastInventory")
	if yi and yi.has_method("add_batch"):
		yi.add_batch(b)
		return true
	return false

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"slant_bank":    slant_bank.duplicate(true),
		"culture":       culture.duplicate(true),
		"next_slant_id": _next_slant_id,
		"wort_reserve_gal": wort_reserve_gal,
	}

func load_save_data(data: Dictionary) -> void:
	slant_bank = (data.get("slant_bank", []) as Array).duplicate(true)
	culture = (data.get("culture", {}) as Dictionary).duplicate(true)
	_next_slant_id = int(data.get("next_slant_id", 1))
	wort_reserve_gal = float(data.get("wort_reserve_gal", 0.0))
	slant_bank_changed.emit()
	culture_changed.emit()
