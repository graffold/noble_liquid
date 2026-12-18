extends SceneTree
# Walk the player up behind the bar to the bar sign, press interact, confirm open.
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	for i in 30: await physics_frame
	paused = false
	print("paused after load was cleared")
	var pm = root.get_node("PlayerMover")
	var gm = root.get_node("GameManager")
	gm.current_state = gm.GameState.PLAYING
	var sign = current_scene.get_node("World/Taproom/BarSign")
	var front = current_scene.get_node("World/TaproomSign")
	var p = pm.player
	p.global_position = Vector2(sign.global_position.x, 150)
	for i in 3: await physics_frame
	for i in 90:
		p.velocity = Vector2(0, -200); p.move_and_slide()
		await physics_frame
	print("player at ", p.global_position, " sign at ", sign.global_position, " nearby=", sign._player_nearby)
	if not sign._player_nearby:
		print("RESULT: FAIL player can't reach the bar sign"); quit(1); return
	sign._flip_sign()
	await process_frame
	var warn = root.find_child("TaproomOpenWarning", false, false)
	print("warning shown=", warn != null)
	warn.queue_free()
	await process_frame
	paused = false
	sign._confirm_open()
	await create_timer(4.5, true).timeout
	for i in 240: await process_frame
	var opened_ok = gm.current_state == gm.GameState.TAPROOM and front.is_open
	print("state TAPROOM=", gm.current_state == gm.GameState.TAPROOM, " front sign open=", front.is_open)
	sign._flip_sign()
	await process_frame
	print("closed again=", gm.current_state == gm.GameState.PLAYING, " front sign open=", front.is_open)
	print("RESULT: PASS" if opened_ok else "RESULT: FAIL")
	quit(0)
