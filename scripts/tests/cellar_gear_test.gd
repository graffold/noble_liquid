# cellar_gear_test.gd — Build Mode's Place Gear tool (CellarGear): buy, put down, refuse
# bad spots, pick up for the full price, turn round, chiller pipe clicks together, hoses
# lie under everything, tanks can't land on kegs, it all saves, and a drain draws its art.
# Run: godot --headless --path . --script res://scripts/tests/cellar_gear_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _open_brewery() -> void:
	root.get_node("FixtureMover").supplies = {"set_out": true}                   # the gear list is this test's own: no supply rack in it
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false

func _go() -> void:
	await process_frame
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var fm := root.get_node("FixtureMover")
	var em := root.get_node("EconomyManager")
	root.get_node("SaveSystem").active_slot = -1
	fm.gear = []
	await _open_brewery()
	em.money = 5000.0
	var bb = current_scene.get_node("World/BreweryBuild")
	bb._toggle_edit()
	bb._select_tool("gear")
	var ids: Array = Gear.ITEMS.keys()
	for id in ids:
		_check(ResourceLoader.exists(Gear.ART % id), "art for " + id)

	# -- a clear stretch of floor for each thing, then onto a tank, a wall and the cold box
	var spots := {}
	for id in ["kegs", "coil_wine", "glycol", "boots"]:
		bb._gear_pick.select(ids.find(id))
		spots[id] = _free_spot(bb)
		var cash: float = em.money
		bb._apply_at(spots[id])
		await _frames(3)
		_check(fm.gear.size() == spots.size() and is_equal_approx(cash - em.money, Gear.price(id)), "%s goes down at %s and is paid for" % [id, spots[id]])
	bb._gear_pick.select(ids.find("ladder"))
	var n: int = fm.gear.size()
	var tank: Node2D = get_nodes_in_group("fermentor_tanks")[0]
	var cold: Array = root.get_node("SiteGrid").cold_rect
	for bad in [[tank.footprint_rect_global().get_center(), "a tank"], [Vector2(5, 700), "the wall"], [Vector2(cold[0] + 80, cold[1] + 80), "the cold box"], [Vector2(1700, 700), "the taproom"]]:
		bb._apply_at(bad[0])
		_check(fm.gear.size() == n, "not on %s: %s" % [bad[1], bb._info.text])
	em.money = 5.0
	bb._apply_at(_free_spot(bb))
	_check(fm.gear.size() == n, "no money, no ladder")
	em.money = 5000.0

	# -- pipe ends click together
	bb._gear_pick.select(ids.find("glycol"))
	var p: Vector2 = spots["glycol"]
	_check(Gear.settle(self, "glycol", p + Vector2(230, 9)) == p + Vector2(Gear.PIPE_LEN, 0), "chiller pipe clicks onto the end of the last length")

	# -- draw order: hose under, kegs stand; tanks keep off the kegs
	var brewery := current_scene.get_node("World/Brewery")
	var order: Array = load("res://scripts/brewing/tank_floor.gd").draw_list(brewery)
	var hose = brewery.get_node("Gear_coil_wine")
	_check(order.find(hose) < order.find(tank), "a hose lies under the tanks")
	var vmm := root.get_node("VesselMoveManager")
	vmm.start_move(tank)
	_check(not vmm._is_placement_valid(spots["kegs"]) and "Gear_kegs" in vmm._reject_reason, "a tank can't land on the kegs")
	vmm.cancel_move()
	await _frames(2)
	var hit := PhysicsPointQueryParameters2D.new()
	hit.position = spots["kegs"]
	await physics_frame
	_check(not current_scene.get_world_2d().direct_space_state.intersect_point(hit).is_empty(), "kegs are solid")
	hit.position = spots["boots"]
	_check(current_scene.get_world_2d().direct_space_state.intersect_point(hit).is_empty(), "boots aren't")

	# -- controller: X turns it, B still closes; then pick up and put down again
	bb._select_tool("gear")
	var x := InputEventJoypadButton.new()
	x.button_index = JOY_BUTTON_X
	x.pressed = true
	bb._input(x)
	_check(bb._gear_flip, "X turns it round")
	bb._gear_flip = false
	var cash2: float = em.money
	bb._apply_at(spots["kegs"] + Vector2(0, 14))
	await _frames(2)
	_check(fm.gear.size() == n - 1 and is_equal_approx(em.money - cash2, Gear.price("kegs")), "clicking the kegs picks them up, money back")
	_check(bb._gear_id() == "kegs", "and they're in hand")
	bb._gear_flip = true
	bb._apply_at(spots["kegs"])
	await _frames(2)
	_check(fm.gear.size() == n and is_equal_approx(em.money, cash2), "put back down, nothing lost")

	# -- a drain square shows its grate
	var drains: int = bb._grid.idrain_cells("brewery").size()
	var arts: int = bb._floor_layer.get_children().filter(func(c): return c is Sprite2D and "drain_" in c.texture.resource_path).size()
	_check(drains > 0 and arts == drains, "every drain square has its grate (%d of %d)" % [arts, drains])
	if OS.get_cmdline_user_args().size() > 0:
		await _shot(OS.get_cmdline_user_args()[0])

	# -- through a save file
	var data = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	fm.load_save_data({})
	_check(fm.gear.is_empty(), "a new game starts with none")
	fm.load_save_data(data)
	await _open_brewery()
	var got := get_nodes_in_group("cellar_gear")
	_check(got.size() == n, "all %d pieces are back after loading (%d)" % [n, got.size()])
	_check(got.any(func(g): return g.item == "kegs" and g.flipped and g.global_position.distance_to(spots["kegs"]) < 0.5), "kegs where they were, turned round")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _free_spot(bb) -> Vector2:
	for y in range(560, 1150, 20):
		for x in range(140, 900, 20):
			var at := Vector2(x, y)
			if bb._gear_block(at) == "" and get_nodes_in_group("cellar_gear").all(func(g): return g.global_position.distance_to(at) > 180.0):
				return at
	return Vector2.INF

func _shot(dir: String) -> void:
	await _frames(20)
	root.get_texture().get_image().save_png(dir.path_join("gear_build.png"))
