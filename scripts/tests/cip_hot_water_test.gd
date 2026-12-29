# cip_hot_water_test.gd — the CIP's hot and cold water comes out of the water tanks: faster
# than the water line, the tank goes down by what was used, and running out falls back to
# the line, by itself with an empty sensor and by hand without one.
# Run: godot --headless --path . --script res://scripts/tests/cip_hot_water_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _popup(tank: Node, temp: float) -> Node:
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(tank)
	p.set_process(false)          # the test pours, not the frame rate
	p._temp_f = temp
	p._water_on = true
	p._show_stage()
	return p

func _shot(name: String) -> void:
	if OS.get_cmdline_user_args().is_empty():
		return
	for i in 4:
		await process_frame
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name + ".png"))

func _go() -> void:
	await process_frame
	var LC = load("res://scripts/automation/level_control.gd")
	var fm := root.get_node("FixtureMover")
	root.get_node("SaveSystem").active_slot = -1
	var bbt = load("res://scripts/brewing/bright_tank.gd").new()
	for nm in ["Visual", "Label"]:
		var c: Control = ColorRect.new() if nm == "Visual" else Label.new()
		c.name = nm
		bbt.add_child(c)
	bbt.tank_id = 1
	bbt.capacity_bbl = 15.0
	root.add_child(bbt)
	bbt.is_clean = false
	var cart = load("res://scripts/brewing/cip_pump_cart.gd").new()
	root.add_child(cart)
	cart.global_position = bbt.global_position + Vector2(-60, 40)
	await process_frame

	fm.gear = []
	var p := _popup(bbt, 150.0)
	p._process(1.0)
	var line_gal: float = p._water_gal
	_check(line_gal > 0.0 and p._feed_tank.is_empty(), "no tank: hot water still comes off the water line (%.1f gal)" % line_gal)
	p._close()

	var small: Dictionary = LC.new_state(true)
	var big: Dictionary = LC.new_state(true)
	small["empty"] = false
	big["empty"] = false
	small["gal"] = 5.0
	big["gal"] = 60.0
	fm.gear = [["malt_rack", 0, 0, false], ["hot_water_tank_auto", 0, 0, false, small], ["hot_water_tank_auto", 0, 0, false, big]]
	p = _popup(bbt, 70.0)
	p._process(1.0)
	_check(big["gal"] == 60.0 and is_equal_approx(p._water_gal, line_gal), "cold water leaves the hot water tank alone")
	p._close()

	p = _popup(bbt, 150.0)
	p._process(1.0)
	_check(is_equal_approx(p._water_gal, line_gal * 2.0), "the tank fills twice as fast (%.1f gal)" % p._water_gal)
	_check(is_equal_approx(big["gal"], 60.0 - p._water_gal) and small["gal"] == 5.0, "the fullest tank goes down by what was used (%.1f left)" % big["gal"])
	await _shot("cip_feed_tank")

	big["gal"] = 1.0
	small["gal"] = 0.0
	var before: float = p._water_gal
	p._process(1.0)
	_check(big["gal"] == 0.0 and is_equal_approx(p._water_gal, before + 1.0), "it only gives what it has")
	_check("pulling air" in p._source_label.text, "the player is told: %s" % p._source_label.text)
	p._process(1.0)
	_check(is_equal_approx(p._water_gal, before + 1.0) and big["ran_dry"], "nothing more comes, and the tank remembers it ran dry")
	await _shot("cip_pulling_air")
	p._water_on = false
	p._show_stage()
	p._water_on = true
	p._show_stage()
	p._process(1.0)
	_check(is_equal_approx(p._water_gal, before + 1.0 + line_gal), "off and on again: the water line finishes the job")
	p._close()

	# -- with an empty sensor it changes over by itself
	var cold: Dictionary = LC.new_state(true, true)
	cold["gal"] = LC.EMPTY_GAL + 1.0
	fm.gear = [["cold_water_tank_auto", 0, 0, false, cold]]
	p = _popup(bbt, 70.0)
	_check(is_same(p._feed_tank, cold), "cold water comes from the cold water tank")
	p._process(1.0)
	p._process(1.0)
	_check(is_equal_approx(p._water_gal, 1.0 + line_gal) and p._water_on and is_equal_approx(cold["gal"], LC.EMPTY_GAL), "the empty sensor changes over to the water line in time (%.1f gal)" % p._water_gal)
	await _shot("cip_changed_over")

	# -- the rinse
	cold["gal"] = 60.0
	p._water_on = false
	p._stage = p.Stage.RINSE
	p._show_stage()
	await _shot("cip_rinse")
	p._rinse(p._tank_with(true), p._fill_target)
	_check(p._did_rinse and is_equal_approx(cold["gal"], 60.0 - p._fill_target), "the rinse uses cold water from the tank (%.1f left)" % cold["gal"])
	p._did_rinse = false
	cold["empty"] = false
	cold["gal"] = 5.0
	p._stage = p.Stage.RINSE
	p._rinse(p._tank_with(true), p._fill_target)
	_check(not p._did_rinse and is_equal_approx(p._rinse_left, p._fill_target - 5.0), "with no empty sensor the rinse stops short")
	p._rinse(p._tank_with(true), p._rinse_left)
	_check(p._did_rinse, "and the water line finishes it")
	p._close()
	fm.gear = []
	print("cip_hot_water_test: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
