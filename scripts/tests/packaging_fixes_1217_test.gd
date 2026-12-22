# packaging_fixes_1217_test.gd — user 12-17 batch: keg fills (timed, see-through
# gauge, pending beer counted in the BBT), no "Start Serving" gate, starter beers
# as HOUSE beers (no recipe, no slot, 6 slots to start), carrying beer cases.
# Run: godot --headless --path <project> --script scripts/tests/packaging_fixes_1217_test.gd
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
	var SB = load("res://scripts/brewing/starter_brands.gd")
	var PL = load("res://scripts/logistics/pallet.gd")
	var CZ = load("res://scripts/brewing/competition_entry_zone.gd")
	var scene := Node2D.new()
	scene.name = "TestScene"
	root.add_child(scene)
	current_scene = scene
	await process_frame

	print("— BBT: carbonated beer packages without 'Start Serving' —")
	var bbt = BT.new()
	bbt.capacity_bbl = 7.0
	scene.add_child(bbt)
	await process_frame
	bbt.state = 1
	bbt.pints_remaining = 500.0
	bbt.pints_total = 500.0
	bbt.batch_data = { "recipe_name": "Test Pale", "actual_srm": 6.0 }
	_check(not bbt.is_ready_to_package(), "flat beer isn't ready to package")
	bbt.is_carbonated = true
	_check(bbt.is_ready_to_package() and bbt.pkg_ready(), "carbonated CONDITIONING beer is ready (can line pkg_ready too)")
	_check(is_equal_approx(bbt.pour_pint(10.0), 10.0), "the can line can draw from it straight away")

	print("— kegs: timed fill, gauge, pending beer —")
	var keg = BK.new()
	keg.keg_size = 1
	keg.is_clean = true
	scene.add_child(keg)
	await process_frame
	var cap: float = keg.get_capacity_pints()
	var taken: float = keg.fill_with_beer(bbt.batch_data, bbt.pints_remaining, "d", 80.0, 80.0, false, bbt)
	bbt.pints_remaining -= taken
	_check(is_equal_approx(taken, cap), "a half-BBL takes %.0f pints" % taken)
	_check(keg.state == 1, "keg is FILLING")
	_check(keg._fill_duration > 12.0 and keg._fill_duration < 30.0, "half-BBL fills in ~20 s, not 6 min (%.1f s)" % keg._fill_duration)
	_check(keg.get_node_or_null("Visual/FillGauge") != null or keg.find_child("FillGauge", true, false) != null, "a fill gauge is on the keg")
	keg._fill_elapsed = keg._fill_duration * 0.5
	_check(absf(keg.fill_fraction() - 0.5) < 0.02, "half way → gauge reads 50%% (%.2f)" % keg.fill_fraction())
	_check(absf(keg.pending_pints_from(bbt) - cap * 0.5) < 1.0, "half the keg's beer still counts as in the BBT")
	bbt._scan_flow()
	_check(bbt.is_draining_to_kegs(), "the BBT knows it's kegging (shell goes see-through)")
	var frac_with: float = bbt.beer_fill_fraction()
	_check(frac_with > (bbt.pints_remaining / (7.0 * 248.0)), "BBT level includes beer still flowing to the keg")
	var sd: Dictionary = keg.get_save_data()
	_check(int(sd["state"]) == 2 and is_equal_approx(float(sd["pints_in_keg"]), cap),
		"saved mid-fill = saved as the full keg (beer doesn't vanish)")
	keg._process(keg._fill_duration)   # finish
	await process_frame
	_check(keg.state == 2 and keg.find_child("FillGauge", true, false) == null, "keg FULL, gauge gone")
	bbt._scan_flow()
	_check(not bbt.is_draining_to_kegs(), "BBT stops kegging when the keg is full")

	print("— starter beers are house beers; 6 slots to start —")
	var rl = root.get_node("RecipeLibrary")
	var sku = root.get_node("SkuLineup")
	rl.load_save_data({})
	sku.load_save_data({})
	SB.ensure_recipes(self)
	_check(rl.recipes.is_empty(), "the recipe book stays empty (not the player's recipes)")
	_check(rl.house_recipes.size() == 2 and not rl.find_by_name("Pale Never Fails").is_empty(), "house recipes still known by name (art / colour)")
	_check(sku.slot_count == 6 and sku.slots.count("") == 6, "6 empty Beer Line Up slots")
	_check(sku.is_sku("Pale Never Fails") and sku.is_house_beer("Saison Tonight"), "house beers still sell to shops (is_sku) without a slot")
	# an old save that had them in slots
	sku.load_save_data({ "slot_count": 2, "slots": ["Pale Never Fails", "Saison Tonight"] })
	_check(sku.slot_count == 6 and not sku.slots.has("Pale Never Fails") and sku.house_beers.size() == 2, "old 2-slot save → 6 slots, house beers moved out")
	rl.load_save_data({ "recipes": [{ "name": "Pale Never Fails", "starter_brand": true }, { "name": "Mine" }] })
	_check(rl.get_names() == ["Mine"] and rl.is_house("Pale Never Fails"), "old save: starter recipe moved out of the recipe book")

	print("— carrying beer cases —")
	var player := CharacterBody2D.new()
	player.name = "Player"
	player.set_script(load("res://scripts/player/player_controller.gd"))
	scene.add_child(player)
	player.global_position = Vector2(500, 500)
	var src = PL.new()
	src.name = "SrcCases"
	scene.add_child(src)
	src.global_position = Vector2(540, 500)
	src.set_meta("packaged_beer_data", { "recipe_name": "Test Pale", "total_score": 80.0, "cases_count": 3 })
	src.load_cargo("can_cases_full", 3)
	var empty = PL.new()
	empty.name = "EmptyPal"
	scene.add_child(empty)
	empty.global_position = Vector2(900, 900)
	await process_frame
	# Pallets are physics bodies: a new position only shows after a physics tick,
	# and a fast machine can finish a frame without one (CI read them at 0,0).
	await physics_frame
	await physics_frame
	_check(player.case_action_distance() < 80.0, "a case pallet in reach is a case action")
	_check(player.do_case_action() and not player.carried_case.is_empty(), "E grabs a case (brewery, not just taproom)")
	_check(src.cargo_qty == 2, "source pallet down to 2")
	player.global_position = Vector2(880, 900)
	_check(player.do_case_action() and player.carried_case.is_empty(), "E by an empty pallet sets the case down")
	_check(empty.cargo_var == "can_cases_full" and empty.cargo_qty == 1
		and str(empty.get_meta("packaged_beer_data").get("recipe_name", "")) == "Test Pale", "the empty pallet now holds 1 case of Test Pale")
	# fest / comp entry square
	print("— the fest pallet (Comp Entry): kegs to pour + cases for the table (12-18) —")
	var zone = CZ.new()
	scene.add_child(zone)
	zone.global_position = Vector2(200, 200)
	_check(zone.z_index == -1, "the gold square is a floor decal (z −1) — kegs / cases draw over it")
	var fk = BK.new()                      # a full keg set loose on the square first
	fk.keg_size = 0
	scene.add_child(fk)
	await process_frame
	fk.fill_with_beer({ "recipe_name": "Test Pale", "target_style": "American Pale Ale" }, 999.0, "", 80.0, 80.0, true)
	fk.global_position = Vector2(205, 210)
	player.global_position = Vector2(540 - 30, 500)
	player.do_case_action()     # grab another
	player.global_position = Vector2(210, 200)
	_check(player.do_case_action() and player.carried_case.is_empty(), "E at the Comp Entry sets the case there")
	await process_frame
	var comp_pal = null
	for p in get_nodes_in_group("pallets"):
		if str(p.name).begins_with("CompEntryPallet"):
			comp_pal = p
	_check(comp_pal != null and fk.home_pallet == comp_pal, "the keg already on the square was loaded onto the new fest pallet (not buried)")
	if comp_pal == null:     # the rest needs it: fail now rather than hang on a script error
		print("RESULT: FAIL (%d fails) — no Comp Entry pallet was made" % _fails)
		quit(1)
		return
	_check(comp_pal != null and player.get_collision_exceptions().has(comp_pal) and player.get_collision_exceptions().has(fk),
		"the new pallet (and its keg) aren't solid to the player standing on it — no getting stuck")
	for _i in 6:
		await physics_frame
	_check(player.get_collision_exceptions().has(comp_pal), "…still see-through while you're on it")
	var stand: Vector2 = player.global_position
	player.global_position = Vector2(200, 400)    # step off
	for _i in 3:
		await physics_frame
	_check(not player.get_collision_exceptions().has(comp_pal), "step off → it's solid again")
	player.global_position = stand
	_check(fk.pallet_offset.y >= 0.0, "it rides the FRONT of the deck; the case stacks at the back")
	_check(fk.global_position.distance_to(Vector2(200, 200) + fk.pallet_offset) < 1.0, "…and stands ON the pallet (%s), not at the world origin" % fk.global_position)
	var entries: Array = zone.get_entries()
	_check(entries.size() == 1 and str(entries[0]["brand"]) == "Test Pale", "keg + case of one beer = one entry (%d)" % entries.size())
	# a second keg carried over and set down ON the case pallet rides it
	var k2 = BK.new()
	k2.keg_size = 0
	scene.add_child(k2)
	await process_frame
	k2.fill_with_beer({ "recipe_name": "Test Pale" }, 999.0, "", 80.0, 80.0, true)
	k2.pickup(player)
	k2.global_position = comp_pal.global_position + Vector2(14, 30)
	k2.putdown()
	await process_frame
	_check(k2.home_pallet == comp_pal and comp_pal.cargo_nodes.has(k2), "a keg set down on the case pallet rides it")
	_check(k2.pallet_offset.distance_to(fk.pallet_offset) >= 10.0, "…in its own spot, not on top of the other keg")
	_check(comp_pal.cargo_qty == 1, "the pallet still counts 1 case")
	k2.pickup(player)
	_check(comp_pal.cargo_qty == 1 and not comp_pal.cargo_nodes.has(k2), "taking a keg off doesn't take a case with it")
	k2.putdown()
	# touching the pallet's side: the case is in reach (was centre-distance before)
	player.global_position = comp_pal.global_position + Vector2(32 + 14, -20)
	_check(player.case_action_distance() <= 20.0, "touching the pallet's side → the case is in reach (%.0f px)" % player.case_action_distance())
	var cp: Vector2 = player.case_action_point()
	_check(cp.y < comp_pal.global_position.y, "with kegs aboard, the case stack is at the back of the deck")
	# emptying a pallet clears its beer (no ghost comp entry)
	player.global_position = Vector2(510, 500)
	player.do_case_action()
	_check(src.cargo_qty == 0 and not src.has_meta("packaged_beer_data"), "an emptied pallet forgets its beer")

	print("— keg couplers: hose to the REAL keg, no fake keg (12-18) —")
	var KC = load("res://scripts/brewing/keg_coupler.gd")
	var cpl = KC.new()
	scene.add_child(cpl)
	cpl.global_position = Vector2(700, 300)
	var ck = BK.new()
	ck.keg_size = 1
	ck.is_clean = true
	scene.add_child(ck)
	ck.global_position = Vector2(760, 380)
	ck.set_meta("on_pallet", true)
	await process_frame
	cpl.attach_to_keg(ck)
	await process_frame
	await process_frame
	var hose = cpl.get_node_or_null("KegHose")
	_check(hose != null and hose.visible, "a coupled keg gets a fill hose from the coupler")
	var end_w: Vector2 = cpl.to_global(hose.points[hose.points.size() - 1]) if hose != null else Vector2.ZERO
	_check(end_w.distance_to(ck.global_position + Vector2(0, -27)) < 1.5, "the hose ends on that keg's top (%s)" % end_w)
	cpl.detach_from_keg()
	await process_frame
	_check(hose != null and not hose.visible, "uncoupled → no hose")
	var src_art: String = FileAccess.get_file_as_string("res://scripts/brewing/part_art_baker.gd")
	_check(src_art.find("LOOK.make_keg(kr") < 0, "the coupler art no longer bakes a fake keg under itself")

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
