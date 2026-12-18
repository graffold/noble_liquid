# cip_clock_test.gd — headless: a background CIP advances with brew-day steps.
# Mash-in (30 game-min) must move a running CIP 30 min forward; nothing moves
# when no CIP is running; the HUD time format reads right.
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
	var cs = root.get_node("CipSupplies")
	cs.active_cips.clear()
	cs.cip_clock_credit = 0.0

	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	root.add_child(bm)
	await process_frame

	# No CIP running → brew steps don't touch the CIP clock.
	bm.current_step = 1
	bm.complete_step()
	_check(is_equal_approx(cs.cip_clock_credit, 0.0), "no CIP running → no credit")

	# Start a 60-min caustic cycle in the registry.
	var t0: float = cs.now_gm()
	cs.set_cip_status(1, "FV 1", "caustic_running", t0, t0 + 60.0)
	bm.current_step = 1
	bm.complete_step()
	var left: float = 60.0 - (cs.now_gm() - t0)
	_check(absf(left - 30.0) < 0.01, "mash-in moved the CIP 30 min (left %.2f)" % left)

	# Lauter with a 15-min stuck-mash penalty = 75 min.
	cs.cip_clock_credit = 0.0
	bm.lauter_time_penalty_min = 15
	bm.current_step = 3
	bm.complete_step()
	_check(is_equal_approx(cs.cip_clock_credit, 75.0), "lauter + penalty = 75 min (%.1f)" % cs.cip_clock_credit)

	# Waiting-for-rinse phase isn't "running" → no credit.
	cs.cip_clock_credit = 0.0
	cs.set_cip_status(1, "FV 1", "caustic_done", t0, t0 + 60.0)
	bm.current_step = 6
	bm.complete_step()
	_check(is_equal_approx(cs.cip_clock_credit, 0.0), "rinse-wait CIP doesn't tick")

	var Hud = load("res://scripts/ui/cip_hud.gd")
	_check(Hud._fmt_min(34.0) == "34m", "fmt 34m")
	_check(Hud._fmt_min(65.0) == "1h 05m", "fmt 1h 05m")

	cs.active_cips.clear()
	cs.cip_clock_credit = 0.0
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
