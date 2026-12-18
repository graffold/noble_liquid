# cave_freight_smoke.gd — Band 3 cold storage (user 11-30): the forklift DRIVES
# a pallet out of the brewery, over the (upgraded) bridge, into the cave, onto
# the Freight Lift → a cold gallery; then back up and home with the SAME kegs.
# Also: costs, the bridge gate, gallery capacity (1 square = 1 bay × 3), cold
# aging, parking the forklift outside, save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_freight_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[FREIGHT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_scene(path: String) -> void:
	for i in 300:
		if current_scene != null and String(current_scene.scene_file_path) == path:
			break
		await process_frame
	await _frames(14)
	paused = false   # a first-visit dialog may have paused the tree; we drive past it

func _give(ci, cost: Dictionary) -> void:
	for k in cost:
		ci.add(String(k), int(cost[k]))

func _run() -> void:
	var cf = root.get_node("/root/CaveFreight")
	var cs = root.get_node("/root/CaveState")
	var ci = root.get_node("/root/CraftingInventory")
	var pm = root.get_node("/root/PlayerMover")
	cf.reset()
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})

	# ── items + costs ───────────────────────────────────────────────────────
	var outs: Array = CraftingRecipeDatabase.metal_recipes().map(func(r): return String(r.output))
	_check(outs.has("manganese_steel"), "Manganese Steel is smelted at the metal shop")
	for k in cf.BRIDGE_COST:
		ci.remove(String(k), ci.get_count(String(k)))
	_check(cf.upgrade_bridge() != "" and not cf.bridge_upgraded, "the bridge upgrade needs Manganese Steel + beams")

	# ── brewery: put the half-barrel keg pallet on the forks ────────────────
	change_scene_to_file(cf.BREWERY)
	await _wait_scene(cf.BREWERY)
	var fl = current_scene.find_child("Forklift1", true, false)
	var pal = current_scene.find_child("HalfBBLPallet", true, false)
	_check(fl != null and pal != null, "brewery has its forklift and the half-barrel keg pallet")
	if fl == null or pal == null:
		quit(1); return
	var keg_ids: Array = []
	for k in pal.cargo_nodes:
		keg_ids.append(int(k.keg_id))
	var first_keg_batch := String((pal.cargo_nodes[0].get_save_data().get("batch_data", {}) as Dictionary).get("recipe_name", ""))
	pm._enter_forklift(fl)
	fl.global_position = pal.global_position + Vector2(0, 80)
	fl._attach(pal)
	_check(fl.carried_pallet == pal, "picked up the keg pallet (%d kegs)" % keg_ids.size())
	cf._cooldown = 0.0
	cf._on_brewery_door(fl)   # = driving into the front door
	await _wait_scene(cf.OUTSIDE)

	# ── outside ─────────────────────────────────────────────────────────────
	var tf = current_scene.find_child("TravelForklift", true, false)
	_check(tf != null and pm.is_in_forklift() and pm.active_forklift == tf, "out the front door, still driving the forklift")
	_check(cf.carried.get("kegs", []).size() == keg_ids.size() and cf.forklift_at == "outside", "the pallet + its %d kegs came along" % keg_ids.size())
	_check(tf != null and tf.carried_pallet != null, "…on the forks")
	var gate = current_scene.find_child("BridgeForkliftGate", true, false)
	_check(gate != null and not gate.get_child(0).disabled and (tf.collision_mask & cf.GATE_LAYER) != 0, "the old bridge stops a forklift (gate up)")
	# park it outside, walk home, come back
	pm._exit_forklift()
	await _frames(3)
	_check(not pm.is_in_forklift() and tf.carried_pallet != null, "climbed out — the pallet stays on the parked forklift")
	var parked: Vector2 = tf.global_position
	pm.go_to(cf.BREWERY, Vector2(1000, 1150), true)
	await _wait_scene(cf.BREWERY)
	var fl_home = current_scene.find_child("Forklift1", true, false)
	_check(fl_home != null and not fl_home.visible and fl_home.collision_layer == 0, "back in the brewery the forklift's spot is empty (it's parked outside)")
	var home_kegs: int = 0
	for k in get_nodes_in_group("beer_kegs"):
		home_kegs += 1
	_check(cf.carried.get("kegs", []).size() == keg_ids.size(), "the %d kegs that left are in transit (the brewery has %d kegs of its own)" % [keg_ids.size(), home_kegs])
	pm.go_to(cf.OUTSIDE, Vector2(1100, 525), true)
	await _wait_scene(cf.OUTSIDE)
	tf = current_scene.find_child("TravelForklift", true, false)
	_check(tf != null and tf.global_position.distance_to(parked) < 2.0 and tf.carried_pallet != null, "the forklift is still parked outside with its pallet (%s vs %s, pallet %s)" % [str(tf.global_position) if tf else "-", str(parked), str(tf.carried_pallet) if tf else "-"])
	pm._enter_forklift(tf)
	# upgrade the bridge
	_give(ci, cf.BRIDGE_COST)
	_check(cf.upgrade_bridge() == "" and cf.bridge_upgraded, "upgraded the bridge with Manganese Steel")
	await _frames(3)
	gate = current_scene.find_child("BridgeForkliftGate", true, false)
	_check(gate.get_child(0).disabled, "the steel bridge lets forklifts across (gate down)")
	cf._cooldown = 0.0
	cf._on_outside_cave_door(tf)
	await _wait_scene(cf.CAVE)

	# ── cave: Freight Lift + gallery ───────────────────────────────────────
	tf = current_scene.find_child("TravelForklift", true, false)
	_check(tf != null and pm.is_in_forklift() and tf.carried_pallet != null, "drove into the cave mouth with the pallet")
	var lift = current_scene.find_child("FreightLift", true, false)
	_check(lift != null, "the Freight Lift site is at the cave mouth")
	tf.global_position = lift.global_position
	await create_timer(0.4).timeout   # let the physics step see it
	_check(cf.forklift_at_lift, "the forklift is on the Freight Lift")
	_check(cf.send_down(cs.row_of_floor(21)) != "", "can't send anything before the lift is built")
	for k in cf.FREIGHT_COST:
		ci.remove(String(k), ci.get_count(String(k)))
	_check(cf.build_freight_lift() != "", "the Freight Lift needs Manganese Steel + steel sheet")
	_give(ci, cf.FREIGHT_COST)
	_check(cf.build_freight_lift() == "" and cf.freight_lift_built, "built the Freight Lift")
	var row: int = cs.row_of_floor(22)   # Lower Level 22, Flooded Galleries
	_check(cf.gallery_rows().is_empty(), "no galleries before you reach Band 3")
	cs._level_unlocked = 3
	cs.note_floor_reached(row)
	var r: Rect2i = cs.floor_rect(row)
	var c0 := Vector3i(r.position.x + r.size.x / 2, row, r.position.y + r.size.y / 2)
	_check(cf.gallery_rows().has(row) and cf.capacity(row) == 0, "Band 3 floor open, but nothing cleared yet = no room")
	for dx in 2:
		cs.force_hollow(c0 + Vector3i(dx, 0, 0))
		cs._modified[c0 + Vector3i(dx, 0, 0)]["dist"] = 1   # as if dug
	_check(cf.bay_cells(row).size() == 2 and cf.capacity(row) == 2 * cf.PER_BAY, "2 cleared squares = 2 bays = %d pallets" % (2 * cf.PER_BAY))
	_check(cf.send_down(row) == "" and cf.carried.is_empty() and cf.stored_on(row).size() == 1 and tf.carried_pallet == null,
			"sent the keg pallet down to %s" % cs.floor_name(row))
	_check(String(cf.stored_on(row)[0].get("label", "")).length() > 0, "stored as: %s" % String(cf.stored_on(row)[0].get("label", "")))
	# cases age at half speed down there
	cf.stored[row].append({"pallet": {"cargo_var": "cases_can", "cargo_qty": 10, "packaged_beer_data": {"recipe_name": "Lager", "days_since_packaged": 0}}, "kegs": [], "label": "test cases"})
	for d in 4:
		cf._on_day_changed()
	_check(int(cf.stored[row][1]["pallet"]["packaged_beer_data"]["days_since_packaged"]) == 2, "cases age at half speed in the cold gallery (4 days → 2)")
	cf.stored[row].remove_at(1)
	# save / load
	var saved: Dictionary = JSON.parse_string(JSON.stringify(cf.get_save_data()))
	cf.reset()
	cf.load_save_data(saved)
	_check(cf.bridge_upgraded and cf.freight_lift_built and cf.stored_on(row).size() == 1 and cf.forklift_at == "cave", "bridge, lift, stored pallets + where the forklift is survive save/load")
	cf._forklift = tf
	# bring it back up and drive home
	_check(cf.bring_up(row, 0) == "" and not cf.carried.is_empty() and tf.carried_pallet != null, "brought the pallet back up onto the forks")
	cf._cooldown = 0.0
	cf._on_cave_exit(tf)
	await _wait_scene(cf.OUTSIDE)
	tf = current_scene.find_child("TravelForklift", true, false)
	_check(tf != null and tf.carried_pallet != null and pm.is_in_forklift(), "out of the cave onto the bridge, still carrying it")
	cf._cooldown = 0.0
	cf._on_outside_brewery_door(tf)
	await _wait_scene(cf.BREWERY)
	await _frames(10)
	fl = current_scene.find_child("Forklift1", true, false)
	_check(fl != null and fl.visible and pm.is_in_forklift() and pm.active_forklift == fl and cf.forklift_at == "brewery", "back in the brewery, driving Forklift1")
	var back = fl.carried_pallet if fl else null
	_check(back != null and back.cargo_nodes.size() == keg_ids.size(), "the pallet came home with its %d kegs" % keg_ids.size())
	if back:
		var ids: Array = []
		for k in back.cargo_nodes:
			ids.append(int(k.keg_id))
		var all_ids: Array = []
		for k in get_nodes_in_group("beer_kegs"):
			all_ids.append(int(k.keg_id))
		var uniq := {}
		for i in all_ids:
			uniq[i] = true
		_check(uniq.size() == all_ids.size(), "every keg in the brewery has its own id (%d kegs)" % all_ids.size())
		var rn := String((back.cargo_nodes[0].get_save_data().get("batch_data", {}) as Dictionary).get("recipe_name", ""))
		_check(rn == first_keg_batch, "…still holding the same beer ('%s')" % rn)
	_check(cf.carried.is_empty(), "nothing left 'in transit'")

	# ── the cave elevator in the cooler (user 12-02) ───────────────────────
	var elev = current_scene.find_child("CaveElevator", true, false)
	var sg = root.get_node_or_null("/root/SiteGrid")
	_check(elev != null and sg != null and Rect2(float(sg.cold_rect[0]), float(sg.cold_rect[1]), float(sg.cold_rect[2]), float(sg.cold_rect[3])).has_point(elev.global_position),
			"the cave elevator site is inside the cooler")
	var elev_cs = root.get_node("/root/CaveState")
	var cold_center: Vector2 = Vector2(float(sg.cold_rect[0]) + float(sg.cold_rect[2]) / 2.0, float(sg.cold_rect[1]) + float(sg.cold_rect[3]) / 2.0) if sg else Vector2.ZERO
	_check(elev_cs.band_of_row(elev_cs.row_of_floor(25)) == 3, "Band 3 lies under the cooler (the whole farm is Band 3's)")
	var saved_level: int = elev_cs._level_unlocked
	elev_cs._level_unlocked = 1
	_check(cf.elevator_block_reason().contains("Band 3"), "the elevator needs you to have dug into Band 3 first")
	var saved_built: bool = cf.elevator_built
	cf.elevator_built = false
	cf.changed.emit()
	_check(elev != null and not elev.visible and not cf.elevator_revealed(), "the elevator site stays hidden in the cooler until Band 3 is found (user 12-08)")
	cf.elevator_built = saved_built
	elev_cs._level_unlocked = maxi(saved_level, 3)
	for item in cf.ELEVATOR_COST:
		ci.add(String(item), int(cf.ELEVATOR_COST[item]))
	_check(cf.build_elevator() == "" and cf.elevator_built, "built the cave elevator (Manganese Steel)")
	if fl and elev and back:
		fl.global_position = elev.global_position
		for i in 6:
			await physics_frame
		_check(cf.forklift_at_elevator, "drove the forklift onto the elevator")
		var before: int = cf.stored_on(row).size()
		_check(cf.elevator_send(row) == "" and fl.carried_pallet == null and cf.stored_on(row).size() == before + 1,
				"sent the keg pallet straight down to %s from the cooler" % elev_cs.floor_name(row))
		await _frames(3)
		_check(cf.elevator_bring(row, cf.stored_on(row).size() - 1) == "", "and brought it back up")
		await _frames(5)
		_check(fl.carried_pallet != null and fl.carried_pallet.cargo_nodes.size() == keg_ids.size(), "…onto the forks with its %d kegs" % keg_ids.size())
	var sv: Dictionary = cf.get_save_data()
	cf.reset()
	cf.load_save_data(sv)
	_check(cf.elevator_built, "the elevator survives save/load")
	_check(cold_center != Vector2.ZERO, "cooler found")

	cf.reset()
	print("[FREIGHT] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
