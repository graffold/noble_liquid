extends SceneTree
# Controller pallet loading in the real outside scene with the driving save
# (never saved), real rendering, any --resolution. Checks:
#   D-pad to Can Case, A picks it → crosshair shows · LEFT stick aims · A drops,
#   A drops another · B with nothing picked under the crosshair removes it ·
#   A on a piece picks it up (glows) · stick carries it · A puts it down there ·
#   B while carrying puts it back · mouse: right-click removes, wheel turns view.
func _frames(n: int) -> void:
	for i in n: await process_frame
func _axis(ax: int, v: float) -> void:
	var e := InputEventJoypadMotion.new(); e.axis = ax; e.axis_value = v; Input.parse_input_event(e)
func _press(b: int) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = true; Input.parse_input_event(e)
	await _frames(3)
	e = InputEventJoypadButton.new(); e.button_index = b; e.pressed = false; Input.parse_input_event(e)
	await _frames(3)
func _steer(v, target: Vector2, left := false) -> void:
	var ax := JOY_AXIS_LEFT_X if left else JOY_AXIS_RIGHT_X
	var ay := JOY_AXIS_LEFT_Y if left else JOY_AXIS_RIGHT_Y
	for i in 300:
		var d: Vector2 = target - v._pad_cur
		if d.length() < 6.0:
			break
		var dir := d.normalized() * clampf(d.length() / 150.0, 0.5, 1.0)
		_axis(ax, dir.x); _axis(ay, dir.y)
		await process_frame
	_axis(ax, 0.0); _axis(ay, 0.0)
	await _frames(3)
func _fname(v) -> String:
	var f = v.get_viewport().gui_get_focus_owner()
	return ("'%s'" % f.text) if f is Button else "none"
func _mouse(v, p: Vector2, btn: int) -> void:
	var win: Vector2 = root.get_final_transform() * p
	var mm := InputEventMouseMotion.new(); mm.position = win; mm.global_position = win; mm.relative = Vector2(5, 5)
	Input.parse_input_event(mm)
	await _frames(2)
	for down in [true, false]:
		var mb := InputEventMouseButton.new(); mb.button_index = btn; mb.pressed = down
		mb.position = win; mb.global_position = win
		Input.parse_input_event(mb); await _frames(2)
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
	var shot := func(name: String): v.get_viewport().get_texture().get_image().save_png("user://pad_flow_%s.png" % name)
	for i in 5:
		await _press(JOY_BUTTON_DPAD_DOWN)
	print("D-pad down x5: highlight=", _fname(v))
	await _press(JOY_BUTTON_A)
	print("A: cargo=", v._cur_cargo, " armed=", v._armed, " highlight=", _fname(v), " crosshair shown=", v._pad_mark.visible)
	var c1: Vector2 = v._cam.unproject_position(Vector3(-0.25, 0, -0.2))
	var c2: Vector2 = v._cam.unproject_position(Vector3(0.25, 0, 0.2))
	await _steer(v, c1, true)   # LEFT stick aims once the highlight is off
	await _press(JOY_BUTTON_A)
	print("left-stick aim + A: items=", v.stack.items.size(), " armed=", v._armed, " note=", v._note)
	await _steer(v, c2)
	await _press(JOY_BUTTON_A)
	print("right-stick aim + A: items=", v.stack.items.size())
	shot.call("1_two_dropped")
	var c3: Vector2 = v._cam.unproject_position(Vector3(0.3, 0, -0.25))   # empty deck
	await _steer(v, c3)
	await _press(JOY_BUTTON_B)
	print("B on empty deck (armed) → disarmed=", not v._armed, " items=", v.stack.items.size())
	# pick up the piece at c2, carry it to c3, put it down
	await _steer(v, c2)
	var it = v._pick_item(c2)
	var before: Vector2 = it.pos
	print("hover glow on piece=", v._hover_item == it)
	await _press(JOY_BUTTON_A)
	print("A on a piece: carrying=", v._carrying, " grab is it=", v._grab == it)
	await _steer(v, c3)
	shot.call("2_carrying")
	await _press(JOY_BUTTON_A)
	print("A again: carrying=", v._carrying, " moved from ", before, " to ", it.pos, " valid=", v.stack.is_item_valid(it), " note=", v._note)
	# carry, then B puts it back
	await _press(JOY_BUTTON_A)
	var held_from: Vector2 = it.pos
	await _steer(v, c1 + Vector2(0, 60))
	await _press(JOY_BUTTON_B)
	print("carry + B: put back=", it.pos.distance_to(held_from) < 0.5, " carrying=", v._carrying, " items=", v.stack.items.size())
	# B on a piece (nothing picked) removes it
	await _steer(v, v._cam.unproject_position(Vector3(it.pos.x * 0.0254 - v._wm * 0.5, 0.1, it.pos.y * 0.0254 - v._dm * 0.5)))
	print("hover glow on=", v._hover_item == it)
	await _press(JOY_BUTTON_B)
	print("B on a piece: items=", v.stack.items.size(), " packer still open=", is_instance_valid(ov) and not ov.is_queued_for_deletion())
	# mouse: wheel turns the view, right-click removes
	var yaw0: float = v._yaw
	var w := InputEventMouseButton.new(); w.button_index = MOUSE_BUTTON_WHEEL_UP; w.pressed = true
	w.position = root.get_final_transform() * Vector2(640, 400); w.global_position = w.position
	Input.parse_input_event(w); await _frames(2)
	print("wheel: yaw ", "%.2f -> %.2f" % [yaw0, v._yaw], " crosshair hidden=", not v._pad_mark.visible)
	var left = v.stack.items[0]
	var lp: Vector2 = v._cam.unproject_position(Vector3(left.pos.x * 0.0254 - v._wm * 0.5, 0.1, left.pos.y * 0.0254 - v._dm * 0.5))
	await _mouse(v, lp, MOUSE_BUTTON_RIGHT)
	print("right-click: items=", v.stack.items.size(), " note=", v._note)
	print("done window=", DisplayServer.window_get_size())
	quit()
