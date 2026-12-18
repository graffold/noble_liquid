extends SceneTree
# Full mouse path with the real driving save: car-door menu → click "Load the
# pallet" → click "Can Case" → click the pallet. Screenshots each step. Never saves.
func _frames(n: int) -> void:
	for i in n: await process_frame
func _click(cp: Vector2) -> void:
	var p: Vector2 = root.get_final_transform() * cp   # canvas → window pixels (stretch)
	var mm := InputEventMouseMotion.new(); mm.position = p; mm.global_position = p; Input.parse_input_event(mm)
	await _frames(2)
	for down in [true, false]:
		var mb := InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_LEFT; mb.pressed = down
		mb.position = p; mb.global_position = p
		if down: mb.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(mb); await _frames(3)
func _btn(rootn: Node, prefix: String) -> Button:
	for b in rootn.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(prefix) and (b as Button).is_visible_in_tree():
			return b
	return null
func _init() -> void:
	await process_frame
	var ss = root.get_node("/root/SaveSystem")
	ss.active_slot = 1
	ss.load_game()
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(25)
	var door = null
	for n in current_scene.find_children("*", "", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("car_door.gd"):
			door = n
	door._open_menu()
	await _frames(5)
	var lb := _btn(door, "📦 Load the pallet")
	print("load button=", lb, " rect=", lb.get_global_rect() if lb else "-")
	await _click(lb.get_global_rect().get_center())
	await _frames(10)
	var ov = null
	for n in root.find_children("*", "CanvasLayer", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("pallet_pack_overlay.gd"):
			ov = n
	print("overlay open=", ov != null)
	var v = ov._view
	var cb := _btn(v, "Can Case")
	print("can case button rect (sub coords)=", cb.get_global_rect())
	await _click(cb.get_global_rect().get_center())
	print("after clicking Can Case: cargo=", v._cur_cargo, " armed=", v._armed)
	var sp: Vector2 = v._cam.unproject_position(Vector3(0, 0, 0))
	await _click(sp)
	print("after clicking pallet at ", sp, ": items=", v.stack.items.size(), " note=", v._note, " armed=", v._armed)
	await _frames(10)
	v.get_viewport().get_texture().get_image().save_png("user://packer_full.png")
	root.get_texture().get_image().save_png("user://packer_full_root_" + str(DisplayServer.window_get_size().x) + ".png")
	print("saved  root size=", root.get_visible_rect().size, " sub size=", v.get_viewport().size)
	quit()
