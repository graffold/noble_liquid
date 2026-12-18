# pantry_carry_smoke.gd — carrying fruit + the OG's hidden pantry (user 11-26).
# Carriers (basket 60 / backpack 100 / wheelbarrow 400, slow, never underground),
# carried fruit spoils in days; the pantry keeps it a month; green fruit ripens
# first; bananas spoil ripe fruit on / beside their shelf and ripen green fruit
# faster; the OG's stash; digging + building; the still draws pantry fruit
# (off the books) and uses up jars; the scenes (pantry room, cave door, valley
# hatch, brewery hooks); save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/pantry_carry_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[PANTRY] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _days(node, n: int) -> void:
	for i in n:
		node._on_day_changed()

func _run() -> void:
	var carry = root.get_node("/root/CarryState")
	var pan = root.get_node("/root/PantryState")
	var cs = root.get_node("/root/CaveState")
	var ms = root.get_node("/root/MoonshineState")
	var ci = root.get_node("/root/CraftingInventory")
	var em = root.get_node("/root/EconomyManager")
	var lr = root.get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242})
	ms.reset(); carry.reset(); pan.reset()
	for it in ["backpack", "wheelbarrow", "mason_jar", "apples", "bananas", "plank", "beam", "wooden_barrel"]:
		var n: int = int(ci.get_count(it))
		if n > 0:
			ci.remove(it, n)

	# ── carriers ────────────────────────────────────────────────────────────
	_check(carry.tier == "basket" and is_equal_approx(carry.capacity(), 60.0), "you start with a 60 lb basket")
	_check(is_equal_approx(carry.add("apples", 20.0), 20.0) and is_equal_approx(carry.add("pears", 20.0), 20.0)
			and is_equal_approx(carry.add("apples", 30.0), 20.0), "the basket takes 60 lb, then what fits")
	_check(carry.add("apples", 20.0) == 0.0, "a full basket takes nothing")
	_check(carry.switch_to("backpack") != "", "can't use a backpack you don't own")
	em.add_money(1000.0)
	_check(carry.buy_backpack() == "" and carry.owns("backpack"), "buy a backpack ($%d)" % int(Carry.BACKPACK_PRICE))
	_check(carry.switch_to("backpack") == "" and is_equal_approx(carry.capacity(), 100.0), "backpack holds 100 lb")
	ci.add("wheelbarrow", 1)
	_check(carry.switch_to("wheelbarrow") == "" and is_equal_approx(carry.capacity(), 400.0), "wheelbarrow holds 400 lb")
	_check(carry.speed_mult() < 1.0, "pushing the wheelbarrow is slower (×%.2f)" % carry.speed_mult())
	_check(carry.scene_block_reason("res://scenes/cave.tscn") == "" and carry.scene_block_reason("res://scenes/pantry.tscn") != ""
			and carry.scene_block_reason("res://scenes/forest.tscn") == "", "the wheelbarrow rolls into the cave (12-02) but not the pantry door (forest is fine)")
	carry.add("peaches", 300.0)
	_check(carry.switch_to("basket") != "", "can't swap down to a basket holding more than 60 lb")

	# ── brewery: walk in and it's unloaded (on the books) ───────────────────
	var apples_before: int = int(ci.get_count("apples"))
	var moved: float = carry.unload_to_brewery()
	_check(moved >= 300.0 and carry.lots.is_empty() and int(ci.get_count("apples")) == apples_before + 40,
			"unloading at the brewery puts it in cold storage (%.0f lb)" % moved)

	# ── carried fruit spoils fast; green holds out longer ───────────────────
	carry.switch_to("backpack")
	carry.add("apples", 40.0, false)
	carry.add("pears", 40.0, true)
	_days(carry, 3)
	var ripe_left: float = carry.carried_of("apples")
	var green_left: float = carry.carried_of("pears")
	_check(ripe_left < 40.0, "ripe apples rot within 3 days in a backpack (%.0f lb left)" % ripe_left)
	_check(is_equal_approx(green_left, 40.0), "green pears are still fine after 3 days carried")
	carry.reset()
	carry.switch_to("backpack")

	# ── the pantry: found with the spring ───────────────────────────────────
	_check(not pan.found() and not cs.is_hollow(cs.PANTRY_DOOR_CELL.x, cs.PANTRY_DOOR_CELL.y, cs.PANTRY_DOOR_CELL.z),
			"no pantry door before the spring is found")
	cs.discover_spring()
	_check(pan.found() and cs.is_hollow(cs.PANTRY_DOOR_CELL.x, cs.PANTRY_DOOR_CELL.y, cs.PANTRY_DOOR_CELL.z),
			"finding the spring opens the pantry door off the crawlway")
	_check(not cs.is_gassy(cs.PANTRY_DOOR_CELL.x, cs.PANTRY_DOOR_CELL.y, cs.PANTRY_DOOR_CELL.z), "no gas at the pantry door")
	_check(pan.shelf_keys().size() == 2 and is_equal_approx(pan.capacity(), 2 * Pantry.SHELF_LBS), "the OG left 2 shelves (%d lb)" % int(pan.capacity()))

	# ── the OG's stash ──────────────────────────────────────────────────────
	var corn0: float = ms.off_books_lbs("corn")
	_check(pan.take_stash() == "" and int(ci.get_count("mason_jar")) == Pantry.STASH_JARS and int(ci.get_count("wooden_barrel")) == Pantry.STASH_BARRELS
			and ms.off_books_lbs("corn") > corn0, "the OG's crates: %d jars, %d barrels, grain off the books" % [Pantry.STASH_JARS, Pantry.STASH_BARRELS])
	_check(pan.take_stash() != "", "the crates only give once")

	# ── shelves: a month in the cold; green ripens first ────────────────────
	var keys: Array = pan.shelf_keys()
	var sa: String = keys[0]
	var sb: String = keys[1]
	carry.add("apples", 60.0, false)
	var stored: float = pan.store_lots_at(sa, carry.lots)
	_check(is_equal_approx(stored, 60.0) and carry.lots.is_empty(), "unload apples onto a shelf")
	carry.add("pears", 40.0, true)
	pan.store_lots_at(sb, carry.lots)
	_check(is_equal_approx(pan.ripe_lbs("apples"), 60.0) and is_equal_approx(pan.ripe_lbs("pears"), 0.0),
			"ripe apples are usable; green pears aren't yet")
	_check(is_equal_approx(ms.available_for("mixed", "apple"), 60.0 + float(ci.get_count("apples"))) and ms.off_books_of("apple") >= 60.0,
			"the still sees pantry apples (off the books)")
	_days(pan, 15)
	_check(pan.ripe_lbs("pears") >= 39.0, "green pears ripen in the pantry in about two weeks")
	_days(pan, 14)
	_check(is_equal_approx(pan.total_lbs("apples"), 60.0), "ripe apples still keep after 29 days in the cave")
	_days(pan, 3)
	_check(pan.total_lbs("apples") < 60.0, "…and start rotting after a month (%.0f lb)" % pan.total_lbs("apples"))
	pan.reset(); cs.discover_spring()

	# ── bananas: ethylene ───────────────────────────────────────────────────
	keys = pan.shelf_keys()
	sa = keys[0]; sb = keys[1]   # the two OG shelves are side by side
	carry.add("apples", 40.0, false)
	pan.store_lots_at(sa, carry.lots)
	carry.add("bananas", 10.0, false)
	pan.store_lots_at(sb, carry.lots)
	_check(pan.ethylene_at(sa), "bananas on the next shelf reach the apples")
	_days(pan, 16)
	_check(pan.total_lbs("apples") < 40.0, "apples beside bananas go off in ~half the time (%.0f lb left after 16 days)" % pan.total_lbs("apples"))
	pan.reset(); cs.discover_spring()
	# a shelf built far away has no banana gas
	ci.add("plank", 20); ci.add("beam", 10)
	var far := Vector2i(6, 8)
	_check(pan.build(far, "shelf") == "", "build a shelf on open floor")
	var fk := Pantry.tkey(far)
	carry.add("apples", 40.0, false)
	pan.store_lots_at(fk, carry.lots)
	carry.add("bananas", 10.0, false)
	pan.store_lots_at(pan.shelf_keys()[0], carry.lots)
	_check(not pan.ethylene_at(fk), "bananas two shelves away don't reach them")
	_days(pan, 16)
	_check(is_equal_approx(pan.total_lbs("apples"), 40.0), "apples away from the bananas keep the full month")
	# green fruit ripens 3× faster next to bananas
	pan.reset(); cs.discover_spring()
	keys = pan.shelf_keys()
	carry.add("pears", 40.0, true)
	pan.store_lots_at(keys[0], carry.lots)
	carry.add("bananas", 10.0, false)
	pan.store_lots_at(keys[1], carry.lots)
	_days(pan, 5)
	_check(pan.ripe_lbs("pears") >= 39.0, "green pears beside bananas are ripe in 5 days (not 14)")

	# ── the hatch auto-places: bananas away from fruit ──────────────────────
	pan.reset(); cs.discover_spring()
	pan.build(far, "shelf")
	carry.add("apples", 50.0, false)
	carry.add("bananas", 10.0, false)
	var lowered: float = carry.unload_to_pantry()
	_check(is_equal_approx(lowered, 60.0) and carry.lots.is_empty(), "lowering the load down the hatch stores it all")
	var banana_shelf := ""
	for k in pan.shelf_keys():
		if pan.has_bananas(k):
			banana_shelf = k
	var apples_near := false
	for k in pan.shelf_keys():
		for l in pan.shelf_lots(k):
			if str(l.item) == "apples" and pan.ethylene_at(k):
				apples_near = true
	_check(banana_shelf != "" and not apples_near, "the hatch keeps the bananas away from the apples")

	# ── digging + building ──────────────────────────────────────────────────
	pan.reset(); cs.discover_spring()
	var dig_t: Vector2i = pan.diggable_tiles()[0]
	var cap0: float = pan.capacity()
	_check(pan.dig(Vector2i(0, 0)) != "", "can't dig the outer wall")
	_check(pan.dig(dig_t) == "" and pan.is_open(dig_t) and pan.is_buildable(dig_t), "dig out a rock tile next to the floor")
	ci.add("plank", 20); ci.add("beam", 10)
	_check(pan.build(dig_t, "shelf") == "" and pan.capacity() > cap0, "a new shelf adds storage (%d → %d lb)" % [int(cap0), int(pan.capacity())])
	var dig2: Vector2i = pan.diggable_tiles()[0]
	pan.dig(dig2)
	_check(pan.build(dig2, "rack") == "" and pan.rack_tiles().size() == 2, "build a second barrel rack")
	var c0: Vector3i = pan.rack_cell(pan.rack_tiles()[0])
	var c1: Vector3i = pan.rack_cell(pan.rack_tiles()[1])
	var cc = root.get_node("/root/CaveCellarState")
	_check(c0 != c1 and CaveAging.is_pantry_cell(c1) and cc._hollow(c1), "each rack ages in its own (virtual) cellar cell")
	_check(cc.conditions(c1).word in ["very steady", "steady"] and str(cc.conditions(c1).humidity) == "normal", "pantry racks age steady, neither damp nor dry (%s)" % [cc.conditions(c1)])
	ci.add("plank", 40); ci.add("beam", 20)
	for i in 6:   # no rack limit any more — barrels need room (user 11-26)
		var dt: Vector2i = pan.diggable_tiles()[0]
		pan.dig(dt)
		pan.build(dt, "rack")
	_check(pan.rack_tiles().size() == 8, "no limit on racks (%d built)" % pan.rack_tiles().size())

	# ── the still: pantry fruit first, and jars get used up ─────────────────
	pan.reset(); cs.discover_spring()
	carry.add("apples", 60.0, false)
	pan.store_lots_at(pan.shelf_keys()[0], carry.lots)
	ms.still_found = true; ms.still_fixed = true; ms.cave_water_piped = true; ms.cave_pump = true; ms.cave_pump_charge = 100.0
	var cold_apples: int = int(ci.get_count("apples"))
	_check(ms.start_mash({"apple": 50.0}, 0.9, "mixed") == "", "mash 50 lb of apples")
	_check(is_equal_approx(pan.total_lbs("apples"), 10.0) and int(ci.get_count("apples")) == cold_apples,
			"the mash took the pantry's apples, not the brewery's")
	ms.wash["day_started"] = ms.today() - 5
	ci.add("charred_wood", 2)
	var jars_have: int = int(ci.get_count("mason_jar"))
	if jars_have > 0:
		ci.remove("mason_jar", jars_have)
	_check(ms.can_run().find("jar") >= 0, "no empty jars → can't run")
	ci.add("mason_jar", 1)
	var res: Dictionary = ms.run_still(0.1, 0.9, 0.2, 0.8)
	_check(not res.has("error") and int(res.jars) <= 1 and int(ci.get_count("mason_jar")) == 1 - int(res.jars),
			"a run only fills the jars you have (%d) and uses them" % int(res.jars))

	# ── save / load ─────────────────────────────────────────────────────────
	pan.reset(); cs.discover_spring()
	pan.dig(pan.diggable_tiles()[0])
	carry.add("pears", 30.0, true)
	pan.store_lots_at(pan.shelf_keys()[0], carry.lots)
	carry.add("apples", 20.0)
	var psave: Dictionary = pan.get_save_data()
	var csave: Dictionary = carry.get_save_data()
	pan.reset(); carry.reset()
	pan.load_save_data(psave); carry.load_save_data(csave)
	_check(pan.open_tiles.size() == Pantry.START_OPEN.size() + 1 and is_equal_approx(pan.total_lbs("pears"), 30.0)
			and pan.ripe_lbs("pears") == 0.0, "pantry saves its dug tiles + green pears")
	_check(carry.tier == "backpack" and is_equal_approx(carry.carried_of("apples"), 20.0), "carrier + load saved")

	# ── saves from the first (10×7) pantry line up with the new room ─────────
	pan.load_save_data({"open": [[3, 2], [4, 2], [5, 2], [6, 2], [3, 3], [4, 3], [5, 3], [6, 3], [3, 4], [4, 4], [5, 4], [6, 4], [2, 3], [5, 1], [7, 3]],
			"fixtures": {"3,2": "shelf", "4,2": "shelf", "6,2": "crate", "6,4": "rack", "3,4": "hooks"},
			"shelves": {"3,2": [{"item": "apples", "lbs": 20.0, "green": false, "ripen": 0.0, "life": 30.0}], "4,2": []}})
	_check(pan.is_open(Pantry.HATCH_TILE + Vector2i(0, 1)) and pan.is_open(Pantry.DOOR_TILE) and pan.is_open(Vector2i(7, 8))
			and pan.fixture_at(Vector2i(3, 7)) == "shelf" and is_equal_approx(pan.total_lbs("apples"), 20.0),
			"an old-layout save is shifted to line up with the new door / hatch (dug tile + apples kept)")
	pan.reset(); cs.discover_spring()

	# ── scenes ──────────────────────────────────────────────────────────────
	carry.reset()
	change_scene_to_file("res://scenes/pantry.tscn")
	await _frames(20)
	var room = current_scene
	_check(room is PantryScene, "the pantry room loads")
	var spots: Array = room.find_children("*", "Area2D", true, false)
	var kinds: Dictionary = {}
	for s in spots:
		var k = s.get("kind")
		if k != null:
			kinds[str(k)] = int(kinds.get(str(k), 0)) + 1
	_check(int(kinds.get("shelf", 0)) >= 2 and kinds.has("crate") and kinds.has("rack") and kinds.has("hooks") and int(kinds.get("dig", 0)) > 3 and kinds.has("build"),
			"room has shelves, crates, a rack, hooks, dig + build spots: %s" % [kinds])
	var pl := room.find_child("Player", true, false) as Node2D
	pl.position = PantryScene.tile_center(Vector2i(15, 2))   # deep in the rock
	room._keep_player_on_floor()
	await _frames(6)
	var pt := Vector2i(floor((pl.position.x - PantryScene.ORIGIN.x) / PantryScene.TILE), floor((pl.position.y - PantryScene.ORIGIN.y) / PantryScene.TILE))
	_check(pan.is_open(pt), "a player stuck in rock is put back on the floor (%s)" % [pt])
	_check(room.find_child("DoorToCave", true, false) != null and room.find_child("LadderToValley", true, false) != null,
			"door back to the cave + ladder up to the valley")
	change_scene_to_file("res://scenes/cave.tscn")
	await _frames(30)
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	_check(ctrl != null and ctrl.get("_pantry_door") != null, "the cave has the pantry door off the crawlway")
	change_scene_to_file("res://scenes/forest.tscn")
	await _frames(40)
	var hatch = current_scene.find_child("PantryHatch", true, false)
	_check(hatch != null and hatch.visible, "the valley has the OG's hatch (spring found)")
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(30)
	_check(current_scene.find_child("CarrierHooks", true, false) != null, "carrier hooks by the brewery door")

	print("[PANTRY] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
