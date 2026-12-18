extends SceneTree
# Headless check: building squares straight south of the brewery entrance moves the
# outside DoorToInside + interior DoorToOutside (and spawns) to the new south face,
# and the player can walk OUT the moved interior exit and back IN the moved outside
# door (real PlayerMover round trip).

var _fails := 0

func _check(ok: bool, msg: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + msg)
	if not ok:
		_fails += 1

func _init() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _walk(body: CharacterBody2D, pm, step: Vector2) -> bool:
	for i in 80:
		body.move_and_collide(step)
		await physics_frame
		if pm.is_transitioning:
			return true
	return false

func _run() -> void:
	await _frames(5)
	var sg = root.get_node("SiteGrid")
	var pm = root.get_node("PlayerMover")
	sg.room_squares = {}
	_check(sg.outside_entrance_pos("brewery") == Vector2(1100, 412), "base outside door (1100,412) got %s" % sg.outside_entrance_pos("brewery"))
	_check(sg.interior_exit_pos("brewery") == Vector2(1000, 1204), "base interior door (1000,1204) got %s" % sg.interior_exit_pos("brewery"))
	_check(sg.outside_exit_spawn("brewery") == Vector2(1100, 500), "base outside spawn unchanged")
	_check(sg.interior_entry_spawn("brewery") == Vector2(1000, 1150), "base inside spawn unchanged")
	for c in [Vector2i(10, 4), Vector2i(11, 4), Vector2i(12, 4), Vector2i(13, 4), Vector2i(11, 5), Vector2i(12, 5)]:
		_check(sg.claim_square("brewery", c), "claim %s" % c)
	var od: Vector2 = sg.outside_entrance_pos("brewery")
	var idp: Vector2 = sg.interior_exit_pos("brewery")
	_check(od == Vector2(1100, 612), "outside door moved to (1100,612) got %s" % od)
	_check(idp == Vector2(970, 1404), "interior door moved to (970,1404) got %s" % idp)

	# ── inside ──
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	var door := current_scene.get_node("World/DoorToOutside") as Node2D
	_check(door.position == idp, "main.tscn DoorToOutside at %s" % door.position)

	# ── real round trip: walk SOUTH out the moved interior exit ──
	var pin := current_scene.find_child("Player", true, false) as CharacterBody2D
	paused = false   # fresh-save popups pause the tree
	pm.is_transitioning = false
	pm._door_cooldown = 0.0
	pin.global_position = sg.interior_entry_spawn("brewery")
	await physics_frame
	var left: bool = await _walk(pin, pm, Vector2(0, 6))
	_check(left, "walking south into the moved interior exit leaves (player y %.0f)" % pin.global_position.y)
	await _frames(40)
	_check(current_scene.scene_file_path == "res://scenes/outside.tscn", "now outside")
	var odoor := current_scene.get_node("World/Building/DoorToInside") as Node2D
	_check(odoor.position == od, "outside DoorToInside at %s" % odoor.position)
	var player := current_scene.find_child("Player", true, false) as CharacterBody2D
	_check(player.global_position.distance_to(Vector2(1100, 700)) < 2.0, "spawned outside below the new door at %s" % player.global_position)
	paused = false
	while pm._door_cooldown > 0.0:
		await physics_frame
	var entered: bool = await _walk(player, pm, Vector2(0, -6))
	_check(entered, "walking north into the moved outside door enters (player y %.0f)" % player.global_position.y)
	await _frames(40)
	_check(current_scene.scene_file_path == "res://scenes/main.tscn", "back inside main.tscn")
	var p2 := current_scene.find_child("Player", true, false) as Node2D
	_check(p2 != null and p2.global_position.distance_to(Vector2(970, 1350)) < 2.0, "spawned inside at %s" % (p2.global_position if p2 else Vector2.ZERO))
	print("RESULT: %s (%d fails)" % ["OK" if _fails == 0 else "FAILED", _fails])
	quit(1 if _fails else 0)
