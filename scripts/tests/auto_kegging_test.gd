# auto_kegging_test.gd — user 12-18: "once keg coupler(s) are on the tank start
# filling a keg on the pallet … that's how brewers keg". A pallet of 8 empty
# half-barrels docked in a BBT's keg zone with 2 couplers fills completely by
# itself: couplers clamp on, fill, move to the next empties, pallet finishes.
# Run: godot --headless --path <project> --script scripts/tests/auto_kegging_test.gd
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
	var BT = load("res://scripts/brewing/bright_tank.gd")
	var BK = load("res://scripts/brewing/beer_keg.gd")
	var PL = load("res://scripts/logistics/pallet.gd")
	var KC = load("res://scripts/brewing/keg_coupler.gd")
	var KS = load("res://scripts/brewing/keg_pallet_station.gd")
	var scene := Node2D.new()
	scene.name = "TestScene"
	root.add_child(scene)
	current_scene = scene
	var tm = root.get_node_or_null("TimeManager")
	if tm:
		tm.time_scale = 40.0          # kegs fill 40× faster (game clock) for the test

	var bbt = BT.new()
	bbt.name = "BBT_Test"
	bbt.capacity_bbl = 15.0
	scene.add_child(bbt)
	bbt.global_position = Vector2(400, 300)
	await process_frame
	bbt.state = 1
	bbt.is_carbonated = true
	bbt.pints_total = 3000.0
	bbt.pints_remaining = 3000.0
	bbt.batch_data = { "recipe_name": "Auto Pale", "actual_srm": 6.0 }

	await process_frame
	var st = null
	for s in get_nodes_in_group("keg_pallet_stations"):
		st = s          # the zone the BBT welds to its own front (BrightTank._ready)
	_check(st != null and get_nodes_in_group("keg_pallet_stations").size() == 1, "the BBT has its one keg zone")
	for i in 2:
		var c = KC.new()
		scene.add_child(c)
		c.global_position = Vector2(380 + i * 30, 380)
	for _f in 5:
		await physics_frame
	var at: Vector2 = st.global_position

	var pal = PL.new()
	pal.name = "EmptyHalves"
	scene.add_child(pal)
	pal.global_position = at
	pal.load_cargo("kegs_half_empty", 8)
	var kegs: Array = []
	for i in 8:
		var k = BK.new()
		k.keg_size = 1
		k.is_clean = true
		k.home_pallet = pal
		k.pallet_offset = Vector2(-20 + (i % 3) * 20, -30 + int(i / 3) * 30)
		k.set_meta("on_pallet", true)
		scene.add_child(k)
		k.global_position = at + k.pallet_offset
		pal.cargo_nodes.append(k)
		kegs.append(k)
	for _f in 10:
		await physics_frame
	var s0: Dictionary = st.get_status_summary()
	_check(bool(s0["has_pallet"]) and int(s0["coupler_count"]) == 2, "pallet docked in the keg zone, 2 couplers (%s)" % str(s0))
	var filling := 0
	for k in kegs:
		if int(k.state) == 1:
			filling += 1
	_check(filling == 2, "the couplers clamped onto 2 kegs ON the pallet and they're filling — nobody took a keg off (%d)" % filling)
	var on_pal := 0
	for k in kegs:
		if k.home_pallet == pal:
			on_pal += 1
	_check(on_pal == 8, "all 8 kegs are still on the pallet")

	var t := 0
	while t < 3000:
		await physics_frame
		t += 1
		var full := 0
		for k in kegs:
			if int(k.state) == 2:
				full += 1
		if full == 8 and str(pal.cargo_var) == "kegs_half_full":
			break
	var full_n := 0
	for k in kegs:
		if int(k.state) == 2:
			full_n += 1
	_check(full_n == 8, "every keg on the pallet filled by itself, batch after batch (%d / 8, %d frames)" % [full_n, t])
	_check(str(pal.cargo_var) == "kegs_half_full" and int(pal.cargo_qty) == 8, "the pallet finished as 8 full half-barrels (%s ×%d)" % [pal.cargo_var, pal.cargo_qty])
	_check(absf(bbt.pints_remaining - (3000.0 - 8.0 * 124.0)) < 1.0, "the BBT gave up exactly 8 kegs' worth (%.0f pints left)" % bbt.pints_remaining)
	var still_coupled := 0
	for c in get_nodes_in_group("connectable_parts"):
		if c.get("attached_keg") != null:
			still_coupled += 1
	_check(still_coupled == 0, "couplers came off when the pallet was done")
	for _f in 20:
		await physics_frame
	_check(int(pal.cargo_qty) == 8 and str(pal.cargo_var) == "kegs_half_full", "…and it stays finished (no re-finishing loop)")

	if tm:
		tm.time_scale = 1.0
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
