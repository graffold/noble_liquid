# hand_pump_smoke.gd — the still's water from the cave spring (user 11-26).
# The OG's hand pump at the spring is broken: fix it with gaskets, then work the
# handle (time) to fill the still's header tank — a mash takes a tankful, a run
# another. A battery pump does it for you; when its battery is flat the hand
# pump still works. The pump station sits at the spring in the cave; the still
# menu just shows the tank. Old saves with a working still keep their water.
# Run:  Godot --headless --path . -s res://scripts/tests/hand_pump_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[HANDPUMP] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var ms = root.get_node("/root/MoonshineState")
	var cs = root.get_node("/root/CaveState")
	var ci = root.get_node("/root/CraftingInventory")
	var tm = root.get_node("/root/TimeManager")
	var em = root.get_node("/root/EconomyManager")
	var lr = root.get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242})
	cs.discover_spring()
	ms.reset()
	ms.still_found = true
	ms.still_fixed = true
	var g: int = int(ci.get_count("gasket"))
	if g > 0:
		ci.remove("gasket", g)
	ms.add_off_books("corn", 200.0)
	ms.add_off_books("malt", 40.0)
	ci.add("mason_jar", 100)
	ci.add("charred_wood", 4)

	# ── Theo's hookup pipe is set aside for the still (user 11-27) ──────────
	var p0: int = int(ci.get_count("pipe"))
	if p0 > 0:
		ci.remove("pipe", p0)                 # the brewery's plumbing used every foot
	lr.flags.erase("theo_still_kit")
	_check(ms.cave_water_block_reason().find("pipe") >= 0, "no Theo, no pipe → can't hook up")
	lr._action("theo_still_kit", {})   # Theo hands over his kit
	var g2: int = int(ci.get_count("gasket"))
	if g2 > 0:
		ci.remove("gasket", g2)          # (his gaskets are tested below)
	_check(int(ci.get_count("pipe")) == 0 and ms.theo_pipe_ready() and ms.cave_water_block_reason() == "", "Theo's kit: the hookup pipe is set aside, even with none in the inventory")
	_check(ms.pipe_cave_water() == "" and ms.cave_water_piped and ms.theo_pipe_used and not ms.theo_pipe_ready(), "hook up with Theo's pipe")
	var dd: Dictionary = ms.get_save_data()
	ms.reset()
	ms.load_save_data(dd)
	_check(ms.cave_water_piped and ms.theo_pipe_used, "saved")
	ms.reset()
	ms.still_found = true
	ms.still_fixed = true
	ms.theo_pipe_used = true                  # (the rest of this test pipes it by hand)
	ms.add_off_books("corn", 200.0)
	ms.add_off_books("malt", 40.0)

	# ── nothing until the pipe + pump ───────────────────────────────────────
	_check(ms.can_mash({"corn": 50.0}, "all_grain").find("pipe") >= 0, "no pipe → can't mash")
	ms.cave_water_piped = true
	_check(ms.can_mash({"corn": 50.0}, "all_grain").find("hand pump") >= 0, "pipe but a broken hand pump → 'fix the OG's hand pump'")
	_check(ms.fix_hand_pump().find("gasket") >= 0, "fixing it needs gaskets")
	ci.add("gasket", Moonshine.HAND_PUMP_GASKETS)
	var t0: float = tm.total_minutes() if tm.has_method("total_minutes") else 0.0
	_check(ms.fix_hand_pump() == "" and ms.hand_pump_fixed and int(ci.get_count("gasket")) == 0, "new leathers: the hand pump works")
	_check(ms.can_mash({"corn": 50.0}, "all_grain").find("dry") >= 0, "fixed but the tank's dry")

	# ── work the handle ─────────────────────────────────────────────────────
	_check(ms.hand_pump() == "" and ms.still_water == 1, "one tankful up to the still")
	_check(ms.hand_pump() == "" and ms.still_water == 2, "two tankfuls")
	_check(ms.hand_pump() != "" and ms.still_water == Moonshine.TANK_FILLS, "the tank holds %d" % Moonshine.TANK_FILLS)
	_check(ms.start_mash({"corn": 50.0}, 0.9, "all_grain") == "" and ms.still_water == 1, "mashing takes a tankful")
	ms.wash["day_started"] = ms.today() - 3
	var res: Dictionary = ms.run_still(0.3, 0.7, 0.3, 0.7)
	_check(not res.has("error") and ms.still_water == 0, "running takes the other (worm cooling)")
	_check(ms.can_mash({"corn": 50.0}, "all_grain").find("dry") >= 0, "tank empty again → pump more")

	# ── battery pump: saves the handle; flat battery falls back to the tank ─
	em.add_money(1000.0)
	_check(ms.install_cave_pump() == "" and ms.cave_pump, "put in a battery pump")
	_check(ms.can_mash({"corn": 50.0}, "all_grain") == "", "battery pump: mash with an empty tank")
	ms.start_mash({"corn": 50.0}, 0.9, "all_grain")
	_check(is_equal_approx(ms.cave_pump_charge, 100.0 - Moonshine.CAVE_PUMP_DRAIN_MASH) and ms.still_water == 0, "…the battery did the pumping")
	ms.cave_pump_charge = 2.0
	ms.wash["day_started"] = ms.today() - 3
	_check(ms.can_run().find("flat") >= 0, "flat battery + dry tank → can't run")
	ms.hand_pump()
	_check(ms.can_run() == "", "…hand-pump a tankful and you can")
	var r2: Dictionary = ms.run_still(0.3, 0.7, 0.3, 0.7)
	_check(not r2.has("error") and ms.still_water == 0 and is_equal_approx(ms.cave_pump_charge, 2.0), "the run used the tank, not the flat battery")

	# ── Theo's how-to: its new conditions read the real state ──────────────
	var ok_polls: bool = lr._poll("ms:hand_pump_fixed") and lr._poll("ms:has_still_water") == (ms.still_water >= 1) and lr._cond("!ms:hand_pump_fixed") == false
	_check(ok_polls, "Theo's lesson conditions (ms:hand_pump_fixed, ms:has_still_water) resolve")
	var steps: Array = (load("res://scripts/lessons/lessons/theo_still_howto.gd").data() as Dictionary).steps
	var objs: Array = steps.filter(func(s): return str(s.get("type", "")) == "task").map(func(s): return str(s.get("poll", s.get("objective", ""))))
	_check("ms:hand_pump_fixed" in objs and "ms:has_still_water" in objs and not ("ms:cave_pump" in objs), "Theo takes you down to fix + work the hand pump (no forced $300 pump): %s" % [objs])

	# ── save / load + old saves ─────────────────────────────────────────────
	ms.hand_pump()
	var d: Dictionary = ms.get_save_data()
	ms.reset()
	ms.load_save_data(d)
	_check(ms.hand_pump_fixed and ms.still_water == 1, "hand pump + tank saved")
	d.erase("hand_pump_fixed")
	ms.reset()
	ms.load_save_data(d)
	_check(ms.hand_pump_fixed, "a save from before the hand pump with a working still keeps its water")

	# ── the pump station sits at the spring in the cave ─────────────────────
	change_scene_to_file("res://scenes/cave.tscn")
	await _frames(30)
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	if ctrl and ctrl.has_method("_do_switch_view"):
		ctrl.set("_fixed_depth", cs.SPRING_CELL.z)
		ctrl._refresh_spring_features()
	await _frames(3)
	var pump = ctrl.get("_spring_pump") if ctrl else null
	_check(pump != null and pump.visible, "the pump station shows at the spring (front view, depth %d)" % cs.SPRING_CELL.z)
	if pump:
		pump.open_menu()
		await _frames(4)
		var texts: Array = []
		for b in pump.find_children("*", "Button", true, false):
			texts.append(str(b.text))
		for b in current_scene.find_children("*", "Button", true, false):
			texts.append(str(b.text))
		var joined := " | ".join(texts)
		_check(joined.find("Work the handle") >= 0 and joined.find("battery") >= 0, "its menu: work the handle + battery pump  [%s]" % joined.left(160))
		pump._close()

	print("[HANDPUMP] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
