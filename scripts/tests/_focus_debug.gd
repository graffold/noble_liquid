extends SceneTree
func _frames(n: int) -> void:
	for i in n: await process_frame
func _init() -> void:
	await process_frame
	var pad = root.get_node("/root/PadUI")
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	pad.using_pad = true
	root.gui_focus_changed.connect(func(c): print("  focus_changed -> ", c, " frame ", Engine.get_process_frames()))
	var e := InputEventJoypadButton.new(); e.button_index = JOY_BUTTON_START; e.pressed = true; Input.parse_input_event(e)
	await _frames(2)
	e = InputEventJoypadButton.new(); e.button_index = JOY_BUTTON_START; e.pressed = false; Input.parse_input_event(e)
	for i in 8:
		await process_frame
		print("frame ", Engine.get_process_frames(), " using_pad=", pad.using_pad, " focus=", root.gui_get_focus_owner(), " depth=", root.get_node("/root/MenuStack")._depth)
	quit()
