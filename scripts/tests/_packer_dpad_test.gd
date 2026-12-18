extends SceneTree
func _tap(btn: int) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = btn; e.pressed = true; Input.parse_input_event(e)
	var r := InputEventJoypadButton.new(); r.button_index = btn; r.pressed = false; Input.parse_input_event(r)
func _hold(btn: int, down: bool) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = btn; e.pressed = down; Input.parse_input_event(e)
func _frames(n: int) -> void:
	for i in n: await process_frame
func _name(c) -> String:
	return ("%s '%s'" % [c.get_class(), c.text]) if c is Button else str(c)
func _init() -> void:
	await process_frame
	var pad = root.get_node("/root/PadUI"); pad.using_pad = true
	var s := Node3D.new(); root.add_child(s); current_scene = s
	var cam := Camera3D.new(); s.add_child(cam)
	var ov = load("res://scripts/ui/pallet_pack_overlay.gd").new()
	s.add_child(ov)
	ov.open([], {"Moonbeam Pale Ale": {"can_case_full": 3, "keg_half_full": 2}, "Blood Moon Red Ale": {"can_case_full": 2}}, "Car", 1, "LOAD", "Done")
	await _frames(8)
	var v = ov._view
	var svp = v.get_viewport()
	print("start: root focus=", _name(root.gui_get_focus_owner()), " sub focus=", _name(svp.gui_get_focus_owner()))
	for b in [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_A, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_A, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_UP]:
		_hold(b, true); await _frames(2)
		_hold(b, false); await _frames(2)
		print("after ", b, ": focus=", _name(svp.gui_get_focus_owner()), "  brand=", v._cur_brand, " cargo=", v._cur_cargo, " armed=", v._armed)
	quit()
