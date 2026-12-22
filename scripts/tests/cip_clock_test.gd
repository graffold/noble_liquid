# cip_clock_test.gd — headless: a background CIP advances with the world clock.
# Mash-in spends mash-in game-minutes on TimeManager; a running CIP reads that
# same clock. Nothing extra is credited when no CIP is running.
# Run: godot --headless --path <project> --script scripts/tests/cip_clock_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	# Load game classes at run time: naming them at compile time pulls in scripts
	# that use autoloads (SkillTreeProgress) before -s mode has registered them.
	var btm = load("res://scripts/data/brewhouse_time_matrix.gd")
	var cs = root.get_node("CipSupplies")
	var tm = root.get_node("TimeManager")
	cs.active_cips.clear()
	cs.cip_clock_credit = 0.0

	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	root.add_child(bm)
	await process_frame

	var t_before: float = cs.now_gm()
	bm.current_step = 1
	bm.complete_step()
	var mash_in: float = btm.step_minutes(5, "mash_in")
	_check(cs.now_gm() - t_before >= mash_in - 0.05, "mash-in spent %.0f world minutes" % mash_in)

	# Start a 30-min caustic cycle. CIP follows TimeManager, not a side credit.
	cs.cip_clock_credit = 0.0
	var t0: float = cs.now_gm()
	cs.set_cip_status(1, "FV 1", "caustic_running", t0, t0 + 30.0)
	bm.current_step = 1
	bm.complete_step()
	var left: float = 30.0 - (cs.now_gm() - t0)
	_check(left <= 30.0 - mash_in + 0.05, "mash-in moved the CIP with the world clock (left %.2f)" % left)
	_check(is_equal_approx(cs.cip_clock_credit, 0.0), "brew steps no longer inflate cip_clock_credit")

	# Lauter with a 15-min stuck-mash penalty.
	var t1: float = cs.now_gm()
	bm.lauter_time_penalty_min = 15
	bm.current_step = 3
	bm.complete_step()
	var lauter: float = btm.step_minutes(5, "lauter") + 15.0
	_check(cs.now_gm() - t1 >= lauter - 0.05, "lauter + penalty spent %.0f min" % lauter)

	# Waiting-for-rinse phase isn't "running".
	cs.set_cip_status(1, "FV 1", "caustic_done", t0, t0 + 30.0)
	_check(not cs.has_running_cip(), "rinse-wait CIP is not running")

	var Hud = load("res://scripts/ui/cip_hud.gd")
	_check(Hud._fmt_min(34.0) == "34m", "fmt 34m")
	_check(Hud._fmt_min(65.0) == "1h 05m", "fmt 1h 05m")

	_check(int(cs.CAUSTIC_CIP_MIN) == 30, "caustic CIP calibrated to 30 min")
	_check(int(cs.PAA_SANITIZE_MIN) == 15, "PAA sanitize calibrated to 15 min")
	_check(btm.two_batch_day_minutes(5) >= 540.0 \
			and btm.two_batch_day_minutes(5) <= 660.0,
			"2-vessel 5 BBL two-batch day ~10 h (%.0f min)" % btm.two_batch_day_minutes(5))

	cs.active_cips.clear()
	cs.cip_clock_credit = 0.0
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
