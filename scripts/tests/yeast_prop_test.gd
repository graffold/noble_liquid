# yeast_prop_test.gd
# Self-checking sanity test for the yeast pitch-rate math + propagation model.
# Run headless from the project folder:
#   godot --headless --script scripts/tests/yeast_prop_test.gd
#
# "It worked" = the final line reads ALL PASS. Any FAIL prints expected vs got.
extends SceneTree

var _passed := 0
var _failed := 0

func _init() -> void:
	print("\n=== YEAST PITCH-RATE + PROPAGATION — SELF TEST ===\n")

	# ── 1. Pitch-rate math (the ÷1000 fix) ─────────────────────────────────
	print("— Pitch rate —")
	# A 5 gal (0.1613 BBL) 1.050 ale needs ~180-200 B (real pitching charts).
	_check_range("5 gal 1.050 ale ideal cells (B)",
		YeastBatch.ideal_cell_count_billions(0.1613, 1.050, false), 175.0, 195.0)
	# The old ÷1e9 bug would give ~0.0002 B — guard we're nowhere near it.
	_check_true("1 BBL ideal is a sane number (not the ÷1e9 bug)",
		YeastBatch.ideal_cell_count_billions(1.0, 1.050, false) > 100.0)
	# Lagers pitch ~2× an ale.
	var ale1: float = YeastBatch.ideal_cell_count_billions(1.0, 1.050, false)
	var lag1: float = YeastBatch.ideal_cell_count_billions(1.0, 1.050, true)
	_check_close("Lager needs ~2× the cells", lag1 / ale1, 2.0, 0.01)
	# pitchable_bbl is the exact inverse of ideal.
	var need10: float = YeastBatch.ideal_cell_count_billions(10.0, 1.050, false)
	_check_close("pitchable_bbl inverts ideal (10 BBL)",
		YeastBatch.pitchable_bbl(need10, 1.0, 1.050, false), 10.0, 0.01)
	# Only viable cells count — half viability → half the barrels.
	_check_close("50% viability pitches half",
		YeastBatch.pitchable_bbl(need10, 0.5, 1.050, false), 5.0, 0.01)

	# ── 2. Ladder stage yields (150 M/mL) ──────────────────────────────────
	print("\n— Ladder yields —")
	_check_close("Slant yield (B)", YeastPropModel.stage_yield_billions(YeastPropModel.Stage.SLANT), 2.0, 0.01)
	_check_close("250 mL flask yield (B)", YeastPropModel.stage_yield_billions(YeastPropModel.Stage.FLASK_250), 37.5, 0.01)
	_check_close("1 L flask yield (B)", YeastPropModel.stage_yield_billions(YeastPropModel.Stage.FLASK_1L), 150.0, 0.01)
	_check_close("5 L flask yield (B)", YeastPropModel.stage_yield_billions(YeastPropModel.Stage.FLASK_5L), 750.0, 0.01)

	# ── 3. Prop-tank rating (output-rated) ─────────────────────────────────
	print("\n— Prop tanks —")
	_check_close("Tank rated 15 holds 15× the 1-BBL charge",
		YeastPropModel.rated_charge_billions(15.0), 15.0 * ale1, 0.5)
	# Slurry vessel ≈ 6.5% of what it pitches (rated 250 ≈ ~16 BBL brink).
	_check_range("Rated-250 tank slurry vessel (BBL)", YeastPropModel.rated_slurry_bbl(250.0), 15.0, 17.5)
	# Catalog = a ×1 and ×4 tank per brewhouse size (6 sizes → 12 tanks).
	_check_true("Tank catalog has a ×1 and ×4 tank for every brewhouse size",
		YeastPropModel.tank_catalog().size() == BrewhouseSpec.all_sizes().size() * 2)
	# At the reference (1.050 ale, 100% viable) a tank pitches exactly its rating.
	_check_close("Rated 50 pitches 50 at the reference",
		YeastPropModel.rated_pitchable_bbl(50.0, 1.0, 1.050, false), 50.0, 0.1)

	# ── 4. Over-size guidance ──────────────────────────────────────────────
	print("\n— Over-size guidance —")
	# A 15 BBL batch of a 1.055 lager needs a tank rated well above 15.
	var need_lager: float = YeastPropModel.rating_needed_for(15.0, 1.055, true, 1.0)
	_check_true("15 BBL lager needs a bigger-than-15 tank", need_lager > 15.0)
	_check_range("...roughly rated ~33", need_lager, 28.0, 40.0)
	var rec = YeastPropModel.recommend_tank(15.0, 1.055, true, 1.0)
	_check_true("recommend_tank covers the need", not rec.is_empty() and float(rec["rated_bbl"]) >= need_lager)
	_check_close("Coverage of an exactly-matched tank ≈ 1.0",
		YeastPropModel.coverage(15.0, 15.0, 1.050, false, 1.0), 1.0, 0.02)

	# ── 5. Propagation autoload logic ──────────────────────────────────────
	print("\n— Propagation flow —")
	var yp = load("res://scripts/brewing/yeast_propagation.gd").new()
	if root:
		root.add_child(yp)   # so /root lookups resolve (TimeManager absent → day 0)
	# Bank a slant, start a culture, climb one rung, withdraw a pitchable batch.
	var slant: Dictionary = yp.bank_slant("Pacific Hoppy", 0)
	_check_true("Slant banked", yp.slant_bank.size() == 1 and slant.has("id"))
	var err: String = yp.start_from_slant(int(slant["id"]), YeastPropModel.Stage.FLASK_5L)
	_check_true("Culture started (no error)", err == "" and yp.is_busy())
	_check_close("Culture starts at slant cells", float(yp.culture["cells_b"]), 2.0, 0.01)
	_check_true("Slant consumed into culture", yp.slant_bank.is_empty())
	yp._advance_one_stage()   # slant → 250 mL flask
	_check_true("Climbed to 250 mL flask", int(yp.culture["stage"]) == YeastPropModel.Stage.FLASK_250)
	_check_close("Cells grew to flask yield", float(yp.culture["cells_b"]), 37.5, 0.01)
	_check_true("A lab step adds contamination risk", float(yp.culture["contam"]) > 0.0)
	var batch = yp.withdraw_batch()
	_check_true("Withdrew a YeastBatch", batch != null and batch.yeast_name == "Pacific Hoppy")
	_check_true("Batch carries a contamination field", "contaminated" in batch)
	_check_true("Bench cleared after withdraw", not yp.is_busy())
	# Prop-tank target needs a size.
	var slant2: Dictionary = yp.bank_slant("Old Country Lager", 4)
	var err2: String = yp.start_from_slant(int(slant2["id"]), YeastPropModel.Stage.PROP_TANK, 0.0)
	_check_true("Prop-tank target rejects a zero size", err2 != "")

	# ── 6. Wort reserve + skill baseline ───────────────────────────────────
	print("\n— Wort & skill —")
	yp.add_wort_reserve(100.0)
	_check_close("Wort reserve adds", yp.wort_reserve_gal, 100.0, 0.01)
	_check_true("Consume within reserve ok", yp.consume_wort_reserve(30.0))
	_check_close("Reserve decremented", yp.wort_reserve_gal, 70.0, 0.01)
	_check_true("Over-consume refused", not yp.consume_wort_reserve(1000.0))
	_check_range("Prop tank (rated 15) wort need (gal)", yp.wort_needed_for_prop(15.0), 25.0, 35.0)
	_check_close("Novice competence = 0 (no LearningSystem)", yp._lab_competence(), 0.0, 0.001)

	# ── Summary ────────────────────────────────────────────────────────────
	print("\n=== %d passed, %d failed ===" % [_passed, _failed])
	print("ALL PASS" if _failed == 0 else "SOME FAILED — see above")
	quit(1 if _failed > 0 else 0)

# ── helpers ────────────────────────────────────────────────────────────────
func _check_true(label: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  PASS  %s" % label)
	else:
		_failed += 1
		print("  FAIL  %s  (expected true)" % label)

func _check_close(label: String, got: float, want: float, tol: float) -> void:
	if absf(got - want) <= tol:
		_passed += 1
		print("  PASS  %s = %.3f" % [label, got])
	else:
		_failed += 1
		print("  FAIL  %s = %.3f (wanted %.3f ± %.3f)" % [label, got, want, tol])

func _check_range(label: String, got: float, lo: float, hi: float) -> void:
	if got >= lo and got <= hi:
		_passed += 1
		print("  PASS  %s = %.3f" % [label, got])
	else:
		_failed += 1
		print("  FAIL  %s = %.3f (wanted %.3f..%.3f)" % [label, got, lo, hi])
