# roof_tank_test.gd — headless: 400 BBL and bigger tanks hang through the ceiling (RoofTank), need a
# reinforced roof, and leave the floor under them free for other tanks and packaging lines.
# Run: godot --headless --path <project> --script scripts/tests/roof_tank_test.gd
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
	var F = load("res://scripts/brewing/vessel_factory.gd")
	var RT = load("res://scripts/brewing/roof_tank.gd")
	var TF = load("res://scripts/brewing/tank_floor.gd")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for i in 30:
		await process_frame
	var br := scene.find_child("Brewery", true, false)
	load("res://scripts/tests/_tank_layouts.gd").clear_hall(br)
	await process_frame
	var vmm := root.get_node("VesselMoveManager")
	var grid := root.get_node("SiteGrid")
	var at := Vector2(500, 420)
	var big = F.create_fermentor(900, 500, at, F.fermentor_dims(500, "upright"))
	var bbt = F.create_bright_tank(901, 500, Vector2(900, 420), F.bright_tank_dims(500))
	var small = F.create_fermentor(902, 15, Vector2(100, 1000), F.fermentor_dims(15, "upright"))
	for t in [big, bbt, small]:
		br.add_child(t)
	for i in 5:
		await process_frame
	_check(RT.is_hung(big) and RT.is_hung(bbt) and not RT.is_hung(small), "500 BBL tanks hang from the roof, a 15 BBL stands on the floor")
	_check(big.collision_layer == 0 and big.get_node_or_null("WalkCore") == null, "you can walk under it")
	_check(big.get_node("HangArt").texture != null and bbt.get_node("HangArt").texture != big.get_node("HangArt").texture, "a fermentor's cone and a bright tank's dish look different")
	var spot: Rect2 = TF.floor_rect(big)
	_check(big.interaction_rect().intersects(spot), "E works from the floor below it")
	_check(load("res://scripts/brewing/cip_arm.gd").geometry(big)["valid"], "a CIP hose still has somewhere to go")

	print("— putting things under it —")
	vmm.start_move(small)
	var stand: Vector2 = spot.get_center() - (TF.floor_rect(small).get_center() - small.global_position)
	_check(vmm._is_placement_valid(stand), "a small tank fits right under it: %s" % vmm._reject_reason)
	vmm.cancel_move()
	await process_frame
	var line: Node = load("res://scripts/brewing/packaging_line.gd").new()
	line.line_type_export = 1
	for part in [["Visual", ColorRect.new()], ["Col", CollisionShape2D.new()], ["Label", Label.new()]]:
		part[1].name = part[0]
		line.add_child(part[1])
	line.get_node("Col").shape = RectangleShape2D.new()
	line.position = Vector2(500, 1000)
	br.add_child(line)
	for i in 5:
		await process_frame
	vmm.start_move(line)
	_check(vmm._is_placement_valid(spot.get_center()), "and so does a packaging line: %s" % vmm._reject_reason)
	vmm.cancel_move()
	await process_frame

	print("— where it can go —")
	vmm.start_move(big)
	_check(not vmm._is_placement_valid(at) and "roof" in vmm._reject_reason, "not without a reinforced roof")
	grid.retrofit_tank_roof("brewery", grid.square_at_interior("brewery", spot.get_center()))
	small.global_position = stand
	_check(vmm._is_placement_valid(at), "with one it can, even over a tank that's already there: %s" % vmm._reject_reason)
	grid.retrofit_tank_roof("brewery", grid.square_at_interior("brewery", TF.floor_rect(bbt).get_center()))
	_check(not vmm._is_placement_valid(bbt.global_position), "but two roof tanks can't share a spot")
	vmm.cancel_move()

	print("— from outside —")
	var ss := root.get_node("SaveSystem")
	ss._pending_scene_data["fermentor_tanks"] = [big.get_save_data(), small.get_save_data()]
	ss._pending_scene_data["bright_tanks"] = [bbt.get_save_data()]
	var up: Array = RT.on_roof(root)
	_check(up.size() == 2 and up[0]["kind"] == "fv" and up[1]["kind"] == "bbt", "both stand on the roof, the small one doesn't")
	_check(up[0]["square"] == grid.square_at_interior("brewery", spot.get_center()), "over the same square")

	print("ROOF TANK TEST: %s" % ("ALL PASSED" if _fails == 0 else "%d FAILED" % _fails))
	quit(0 if _fails == 0 else 1)
