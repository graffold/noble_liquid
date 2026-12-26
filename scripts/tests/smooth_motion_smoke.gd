# smooth_motion_smoke.gd — walking and driving stay smooth, and the setting persists.
# Pixel snapping plus camera smoothing made the view hitch; Smooth motion turns
# snapping off and draws the player / chase camera between physics ticks.
# Run: Godot --headless --path . --script res://scripts/tests/smooth_motion_smoke.gd
extends SceneTree

var fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print("[SMOOTH] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	await _frames(4)
	var gs = root.get_node_or_null("/root/GraphicsSettings")
	_check(gs != null, "GraphicsSettings autoload is present")
	if gs == null:
		print("[SMOOTH] 1 FAILED")
		quit(1)
		return

	gs.reset_for_test()
	_check(bool(gs.smooth_motion), "Smooth motion starts on")
	_check(not root.snap_2d_transforms_to_pixel, "smooth motion turns pixel snapping off")

	var gm = root.get_node("/root/GameManager")
	gm.is_new_game = false
	gm.skip_setup_overlays = true
	gm.current_state = gm.GameState.PLAYING

	await _walk_scene("brewery", "res://scenes/main.tscn")
	await _walk_scene("outside", "res://scenes/outside.tscn")

	gs.set_smooth_motion(false)
	_check(not bool(gs.smooth_motion), "Smooth motion can be turned off")
	_check(root.snap_2d_transforms_to_pixel, "turning it off puts pixel snapping back")
	gs.set_smooth_motion(true)
	_check(not root.snap_2d_transforms_to_pixel, "turning it on takes snapping off again")

	var path := "user://noble_liquid_settings_smooth_test.cfg"
	gs.save_to_path(path)
	gs.smooth_motion = false
	gs.load_from_path(path)
	_check(bool(gs.smooth_motion), "Smooth motion survives a settings reload")

	await _drive_campus()

	print("[SMOOTH] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail else 0)


func _walk_scene(tag: String, path: String) -> void:
	var scene: Node = load(path).instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(40)
	paused = false
	var pm = root.get_node("/root/PlayerMover")
	var player: Node2D = pm.player as Node2D if pm else null
	var cam: Camera2D = pm.camera as Camera2D if pm else null
	_check(player != null and cam != null, "%s has a player and camera" % tag)
	if player == null or cam == null:
		scene.queue_free()
		current_scene = null
		await _frames(2)
		return
	_check(physics_interpolation and player.is_physics_interpolated() and cam.is_physics_interpolated(),
		"%s draws the player and camera between physics ticks" % tag)
	_check(not root.snap_2d_transforms_to_pixel, "%s walks without pixel snapping" % tag)

	if tag == "brewery":
		player.global_position = Vector2(700, 700)
	elif tag == "outside":
		player.global_position = Vector2(1100, 620)
	player.reset_physics_interpolation()
	cam.reset_smoothing()
	await _frames(8)
	Input.action_press("move_right")
	await _frames(12)
	var prev := cam.get_screen_center_position()
	var steps: Array = []
	for i in 48:
		await process_frame
		var c := cam.get_screen_center_position()
		steps.append(c.distance_to(prev))
		prev = c
	Input.action_release("move_right")
	var avg := 0.0
	var mx := 0.0
	for x in steps:
		avg += float(x)
		mx = maxf(mx, float(x))
	avg /= float(maxi(steps.size(), 1))
	var sd := 0.0
	for x in steps:
		sd += (float(x) - avg) * (float(x) - avg)
	sd = sqrt(sd / float(maxi(steps.size() - 1, 1)))
	_check(sd < 2.5, "%s camera steps stay even (sd %.2f, max %.2f)" % [tag, sd, mx])
	_check(mx < 18.0, "%s camera has no large hitch jump (max %.2f)" % [tag, mx])

	scene.queue_free()
	current_scene = null
	var pm2 = root.get_node("/root/PlayerMover")
	if pm2:
		pm2.player = null
		pm2.camera = null
	await _frames(3)


func _drive_campus() -> void:
	var scene = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(80)
	_check(physics_interpolation, "campus driving interpolates physics")
	var van = scene._van
	_check(van != null, "campus spawned a van")
	if van:
		_check(van.is_physics_interpolated(), "the van is drawn between physics ticks")
		_check(van.has_method("uses_smooth_camera") and bool(van.uses_smooth_camera()),
			"the chase camera updates every drawn frame")
	scene.queue_free()
	current_scene = null
	await _frames(3)
