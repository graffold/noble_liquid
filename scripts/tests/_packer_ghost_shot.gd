extends SceneTree
# Drop preview ("ghost"): real outside scene + driving save (never saved),
# rendered. Pad: pick Can Case, aim at empty deck, then at a placed case (the
# ghost should sit ON it); then mouse hover. Screenshots each.
func _frames(n: int) -> void:
	for i in n: await process_frame
func _axis(ax: int, v: float) -> void:
	var e := InputEventJoypadMotion.new(); e.axis = ax; e.axis_value = v; Input.parse_input_event(e)
func _press(b: int) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = true; Input.parse_input_event(e)
	await _frames(3)
	e = InputEventJoypadButton.new(); e.button_index = b; e.pressed = false; Input.parse_input_event(e)
	await _frames(3)
func _steer(v, target: Vector2) -> void:
	for i in 300:
		var d: Vector2 = target - v._pad_cur
		if d.length() < 6.0:
			break
		var dir := d.normalized() * clampf(d.length() / 150.0, 0.5, 1.0)
		_axis(JOY_AXIS_RIGHT_X, dir.x); _axis(JOY_AXIS_RIGHT_Y, dir.y)
		await process_frame
	_axis(JOY_AXIS_RIGHT_X, 0.0); _axis(JOY_AXIS_RIGHT_Y, 0.0)
	await _frames(4)
func _init() -> void:
	await process_frame
	var ss = root.get_node("/root/SaveSystem")
	ss.active_slot = 1
	ss.load_game()
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(25)
	root.get_node("/root/PadUI").using_pad = true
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
	var shot := func(name: String): v.get_viewport().get_texture().get_image().save_png("user://ghost_%s.png" % name)
	for i in 5:
		await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	var c1: Vector2 = v._cam.unproject_position(Vector3(-0.2, 0, -0.15))
	await _steer(v, c1)
	print("aiming: ghost shown=", v._ghost_node.visible, " crosshair hidden=", not v._pad_mark.visible, " items=", v.stack.items.size())
	shot.call("1_empty_deck")
	await _press(JOY_BUTTON_A)
	print("A: items=", v.stack.items.size(), " (ghost didn't become a piece itself: ", v._ghost_node.get_child_count() <= 2, ")")
	await _frames(3)
	shot.call("2_on_top_of_case")
	print("aiming at the case just placed: ghost y=%.3f (deck=~0.06 case top)" % v._ghost_node.get_child(0).position.y if v._ghost_node.get_child_count() > 0 else "no ghost")
	await _press(JOY_BUTTON_A)
	print("A again: items=", v.stack.items.size(), " second sits on first=", v.stack.items[1].z > 0.5)
	# mouse hover shows it too
	var mp: Vector2 = root.get_final_transform() * v._cam.unproject_position(Vector3(0.3, 0, 0.25))
	var mm := InputEventMouseMotion.new(); mm.position = mp; mm.global_position = mp; mm.relative = Vector2(8, 8)
	Input.parse_input_event(mm)
	print("sent mouse to window ", mp, " final=", root.get_final_transform(), " win=", DisplayServer.window_get_size())
	await _frames(4)
	print("mouse: ghost shown=", v._ghost_node.visible, " pad mode off=", not v._pad_mode, " armed=", v._armed, " avail=", v._avail(v._cur_brand, v._cur_cargo), " grab=", v._grab, " focus=", v.get_viewport().gui_get_focus_owner(), " mouse=", v.get_viewport().get_mouse_position(), " key=", v._ghost_key)
	shot.call("3_mouse")
	v._select("keg_half_full", "side")
	mp = root.get_final_transform() * v._cam.unproject_position(Vector3(0.0, 0, 0.2))
	mm = InputEventMouseMotion.new(); mm.position = mp; mm.global_position = mp; mm.relative = Vector2(8, 8)
	Input.parse_input_event(mm)
	await _frames(4)
	print("side keg ghost shown=", v._ghost_node.visible)
	shot.call("4_keg")
	print("done")
	quit()
