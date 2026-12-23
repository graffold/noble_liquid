extends SceneTree
# Headless check: the malt house door works where it is DRAWN. Walks the player up
# into the dark doorway on the art, in, then back out the inside exit (real
# PlayerMover round trip). Also: a snow day is white in the yard, as in the forest.

const DOORWAY_X := 3267.0        # centre of the doorway drawn by ExteriorBuilder._malt_house()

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

func _walk(pm, from: Vector2, step: Vector2) -> bool:
	var body := current_scene.find_child("Player", true, false) as CharacterBody2D
	paused = false   # fresh-save popups pause the tree
	pm.is_transitioning = false
	pm._door_cooldown = 0.0
	body.global_position = from
	await physics_frame
	for i in 80:
		body.move_and_collide(step)
		await physics_frame
		if pm.is_transitioning:
			return true
	return false

func _arrive(scene: String) -> bool:
	for i in 600:
		await process_frame
		if current_scene and current_scene.scene_file_path == scene:
			await _frames(20)
			return true
	return false

func _run() -> void:
	await _frames(5)
	var pm = root.get_node("PlayerMover")
	var wm = root.get_node("WeatherManager")
	wm.condition = wm.Condition.SNOW
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(40)
	var grass := current_scene.get_node("World/Grass") as ColorRect
	var snow: float = (grass.material as ShaderMaterial).get_shader_parameter("snow")
	_check(snow == 1.0, "a snow day is white in the yard (snow %.1f)" % snow)

	var went_in: bool = await _walk(pm, Vector2(DOORWAY_X, 760), Vector2(0, -6))
	_check(went_in, "walking up into the drawn doorway goes in")
	var inside: bool = await _arrive("res://scenes/malt_house.tscn")
	_check(inside, "arrives in the malt house")
	if inside:
		var p := current_scene.find_child("Player", true, false) as Node2D
		var door := current_scene.get_node("World/DoorToOutside") as Node2D
		_check(absf(p.global_position.x - door.global_position.x) < 20.0, "arrives at the inside door")
		var went_out: bool = await _walk(pm, p.global_position, Vector2(0, 6))
		_check(went_out, "walking down out of the inside door leaves")
		var outside: bool = await _arrive("res://scenes/outside.tscn")
		_check(outside, "arrives back in the yard")
		if outside:
			p = current_scene.find_child("Player", true, false) as Node2D
			_check(absf(p.global_position.x - DOORWAY_X) < 20.0, "lands in front of the drawn doorway (x %.0f)" % p.global_position.x)
	print("FAILS: %d" % _fails)
	quit(1 if _fails > 0 else 0)
