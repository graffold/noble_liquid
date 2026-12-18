extends SceneTree
# Controller-only pallet load in the real outside scene (driving save, never
# saved): D-pad + A pick Can Case, RIGHT STICK steers the pad cursor onto the
# pallet, RT drops. Run at several window sizes (--resolution).
func _frames(n: int) -> void:
	for i in n: await process_frame
func _axis(ax: int, v: float) -> void:
	var e := InputEventJoypadMotion.new(); e.axis = ax; e.axis_value = v; Input.parse_input_event(e)
func _hold(b: int, down: bool) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = down; Input.parse_input_event(e)
func _init() -> void:
	await process_frame
	var ss = root.get_node("/root/SaveSystem")
	ss.active_slot = 1
	ss.load_game()
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(25)
	var pad = root.get_node("/root/PadUI")
	var door = null
	for n in current_scene.find_children("*", "", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("car_door.gd"):
			door = n
	door._open_packer()
	await _frames(8)
	var ov = null
	for n in root.find_children("*", "CanvasLayer", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("pallet_pack_overlay.gd"):
			ov = n
	var v = ov._view
	pad.using_pad = true
	v._select("can_case_full", "up")
	var target: Vector2 = v._cam.unproject_position(Vector3(0, 0, 0))   # pallet centre, sub/canvas coords
	# steer with the right stick until the packer's mouse is on the target
	for i in 240:
		var m: Vector2 = v.get_viewport().get_mouse_position()
		var d := target - m
		if d.length() < 12.0:
			break
		var dir := d.normalized() * clampf(d.length() / 200.0, 0.45, 1.0)
		_axis(JOY_AXIS_RIGHT_X, dir.x); _axis(JOY_AXIS_RIGHT_Y, dir.y)
		await process_frame
	_axis(JOY_AXIS_RIGHT_X, 0.0); _axis(JOY_AXIS_RIGHT_Y, 0.0)
	await _frames(3)
	print("window=", DisplayServer.window_get_size(), " target=", target, " packer mouse=", v.get_viewport().get_mouse_position(), " root mouse=", root.get_mouse_position())
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0); await _frames(3); _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0); await _frames(3)
	print("after RT: items=", v.stack.items.size(), " note=", v._note)
	quit()
