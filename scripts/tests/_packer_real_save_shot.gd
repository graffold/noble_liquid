extends SceneTree
# The real case: load the "Test: driving" save (slot index 1), walk-free open the
# car door's packer in outside.tscn, click the pallet with real mouse events,
# screenshot. Never saves.
func _frames(n: int) -> void:
	for i in n: await process_frame
func _init() -> void:
	await process_frame
	var ss = root.get_node("/root/SaveSystem")
	ss.active_slot = 1
	print("load_game=", ss.load_game())
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(25)
	var door = null
	for n in current_scene.find_children("*", "", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("car_door.gd"):
			door = n
	var dr = root.get_node("/root/DeliveryRoutes")
	print("door=", door, "  van_pallets=", dr.van_pallets.size(), "  pieces_for_today=", dr.pieces_for_today(), "  van_loose=", dr.van_loose)
	door._open_packer()
	await _frames(10)
	var ov = null
	for n in root.find_children("*", "CanvasLayer", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("pallet_pack_overlay.gd"):
			ov = n
	var v = ov._view
	print("brand=", v._cur_brand, " brands=", v._brand_list.map(func(b): return b.id), " available=", v.available)
	print("stack items before=", v.stack.items.size(), " deck=", v._wm, "x", v._dm)
	v._select("can_case_full", "up")
	var sp: Vector2 = v._cam.unproject_position(Vector3(0, 0, 0))
	var mm := InputEventMouseMotion.new(); mm.position = sp; mm.global_position = sp; Input.parse_input_event(mm)
	await _frames(2)
	for down in [true, false]:
		var mb := InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_LEFT; mb.pressed = down; mb.position = sp; mb.global_position = sp
		Input.parse_input_event(mb); await _frames(2)
	print("after click: items=", v.stack.items.size(), " armed=", v._armed, " note=", v._note, " meshes=", v._items_node.get_child_count())
	await _frames(10)
	v.get_viewport().get_texture().get_image().save_png("user://packer_real.png")
	print("saved")
	quit()
