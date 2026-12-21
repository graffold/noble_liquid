# Headless smoke test: the 2-tank yeast harvest rule, split pitching, the
# waste-out zone scale, and Brad's lesson data / gating.
# Run: Godot --headless -s res://scripts/tests/yeast_lesson_smoke.gd
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol

func _batch(gen: int = 2) -> YeastBatch:
	var b := YeastBatch.new()
	b.generation = gen
	b.viability = YeastBatch.base_viability_for_generation(gen)
	b.source_bbl = 5.0
	b.cell_count_billions = YeastBatch.PERFECT_HARVEST_TANKS * YeastBatch.standard_tank_cells(5.0) / b.viability
	return b

func _run() -> void:
	var fail := 0

	# 1) perfect harvest = 2 normal 5 BBL ales; 1.096 ≈ 1 tank; lager ≈ 1 tank
	var b := _batch()
	YeastBatch.apply_harvest_result(b, {"good_capture": 1.0, "good_zone_scale": 1.0, "harvested_pints": 20.0}, 1.0, 0.0)
	var t_std: float = b.tanks_at(5.0, YeastBatch.STANDARD_OG, false)
	var t_big: float = b.tanks_at(5.0, 1.096, false)
	var t_lag: float = b.tanks_at(5.0, YeastBatch.STANDARD_OG, true)
	print("perfect: %.2f std / %.2f at 1.096 / %.2f lager" % [t_std, t_big, t_lag])
	if not _near(t_std, 2.0, 0.01): push_error("perfect harvest should be 2.0 tanks, got %.2f" % t_std); fail += 1
	if not _near(t_big, 1.0, 0.05): push_error("1.096 should be ~1 tank, got %.2f" % t_big); fail += 1
	if not _near(t_lag, 1.0, 0.01): push_error("lager should be 1 tank, got %.2f" % t_lag); fail += 1
	if b.cell_count_known: push_error("harvest must not reveal cell count"); fail += 1

	# 2) Yeast Handling 100 → 2.5 tanks
	var m := _batch()
	YeastBatch.apply_harvest_result(m, {"good_capture": 1.0, "good_zone_scale": 1.0}, 1.0, 100.0)
	if not _near(m.tanks_at(5.0, YeastBatch.STANDARD_OG, false), 2.5, 0.01):
		push_error("mastery should be 2.5 tanks, got %.2f" % m.tanks_at(5.0, YeastBatch.STANDARD_OG, false)); fail += 1

	# 3) sloppy harvest: half capture + 20% trub + early (0.7) → well under 2
	var s := _batch()
	YeastBatch.apply_harvest_result(s, {"good_capture": 0.5, "good_zone_scale": 1.0, "contamination": 0.2}, 0.7, 0.0)
	var t_s: float = s.tanks_at(5.0, YeastBatch.STANDARD_OG, false)
	print("sloppy: %.2f tanks, %.0f%% viable" % [t_s, s.viability * 100.0])
	if t_s > 0.8: push_error("sloppy harvest too big: %.2f" % t_s); fail += 1

	# 4) split pitching: counted → take half, the rest stays; uncounted → whole keg
	var yi = root.get_node_or_null("/root/YeastInventory")
	if yi == null:
		push_error("YeastInventory missing"); quit(1); return
	var p := _batch()
	YeastBatch.apply_harvest_result(p, {"good_capture": 1.0, "good_zone_scale": 1.0}, 1.0, 0.0)
	yi.add_batch(p)
	yi.count_batch(p)
	var need: float = YeastBatch.standard_tank_cells(5.0)
	var r: Dictionary = yi.pitch_portion(p, need / p.viability, 5.0, YeastBatch.STANDARD_OG, false)
	print("split pitch: %s, %.2f tanks left" % [r["status"], p.tanks_at(5.0, YeastBatch.STANDARD_OG, false)])
	if String(r["status"]) != "Optimal": push_error("half pitch should be Optimal, got %s" % r["status"]); fail += 1
	if not _near(p.tanks_at(5.0, YeastBatch.STANDARD_OG, false), 1.0, 0.02): push_error("one tank should remain"); fail += 1
	if p.was_pitched: push_error("counted batch should still have yeast left"); fail += 1
	var u := _batch()
	yi.add_batch(u)
	var r2: Dictionary = yi.pitch_portion(u, 1.0, 5.0, YeastBatch.STANDARD_OG, false)
	if not u.was_pitched or String(r2["status"]) != "Over": push_error("uncounted must go in whole (Over), got %s" % r2["status"]); fail += 1

	# 5) waste-out: tired yeast leaves a smaller collectable layer
	var w = load("res://scripts/brewing/waste_out_minigame.gd").new()   # run-time load (autoloads)
	w.tank_volume_bbl = 5.0
	w._total_cone_pints = 5.0 * 31.0 * 0.04 * 8.0
	w.generation = 2
	w._calculate_zones()
	var young: float = w._good_zone_scale()
	w.generation = 12
	w._calculate_zones()
	var tired: float = w._good_zone_scale()
	print("zone scale gen2 %.2f / gen12 %.2f, available %.1f pints" % [young, tired, w._available_good_pints()])
	if not _near(young, 1.0, 0.001) or tired >= 0.6: push_error("zone scale wrong: %.2f / %.2f" % [young, tired]); fail += 1
	w.free()

	# 5b) recipe OG comes from the grain bill: more malt = higher OG, and a
	# typical 5 BBL pale (~1.25 lb grain per gallon) lands near 1.040-1.060
	var BM = load("res://scripts/ui/brewhouse_menu.gd")
	var base_name: String = GrainDatabase.base_malts()[0].display_name
	var pale := {"grain_total_lbs": 195.0, "water_bbl": 5.0, "mill_type": "2-roller",
		"base_malt": base_name, "base_malt_pct": 100.0, "specialty_malts": []}
	var og1: float = BM._og_from_grain(pale)
	var big := pale.duplicate(true)
	big["grain_total_lbs"] = 390.0
	var og2: float = BM._og_from_grain(big)
	print("grain OG: %.3f (195 lb) / %.3f (390 lb)" % [og1, og2])
	if og1 < 1.030 or og1 > 1.070: push_error("pale OG off: %.3f" % og1); fail += 1
	if not _near(og2 - 1.0, 2.0 * (og1 - 1.0), 0.001): push_error("OG should scale with grain"); fail += 1

	# 6) Brad's lesson loads, is gated, and every step has a known type
	var lesson: Dictionary = LessonDatabase.get_lesson("brad_yeast_harvest")
	if lesson.is_empty(): push_error("brad lesson missing"); fail += 1
	var known := ["say", "ask", "quiz", "questions", "task", "graded", "reward", "schedule", "action"]
	for step in lesson.get("steps", []):
		if not known.has(String(step.get("type", ""))):
			push_error("unknown step type %s" % step.get("type")); fail += 1
	var lr = root.get_node_or_null("/root/LessonRunner")
	if lr == null:
		push_error("LessonRunner autoload missing"); fail += 1
	elif not lr.gated_visitors().has("Brad"):
		push_error("Brad should be gated until his lesson"); fail += 1
	if BrewerVisits.next_unmet(root.get_node_or_null("/root/BrewerRelations"), ["Brad"]) == "Brad":
		push_error("next_unmet must skip gated Brad"); fail += 1
	print("brad lesson: %d steps" % lesson.get("steps", []).size())

	if fail == 0:
		print("YEAST LESSON SMOKE: PASS")
	else:
		print("YEAST LESSON SMOKE: FAIL (%d)" % fail)
	quit(fail)
