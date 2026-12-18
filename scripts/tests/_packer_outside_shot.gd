extends SceneTree
# Renders the real pallet packer (not headless), drops a case and a keg with
# simulated mouse clicks, and saves what the packer's viewport shows.
func _frames(n: int) -> void:
	for i in n: await process_frame
func _init() -> void:
	await process_frame
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(20)
	var s = current_scene
	var ov = load("res://scripts/ui/pallet_pack_overlay.gd").new()
	s.add_child(ov)
	ov.open([], {"Moonbeam Pale Ale": {"can_case_full": 3, "keg_half_full": 2}}, "Car", 1, "LOAD", "Done")
	await _frames(10)
	var v = ov._view
	for pick in [["can_case_full", "up", Vector3(-0.2, 0, -0.2)], ["keg_half_full", "up", Vector3(0.25, 0, 0.25)]]:
		v._select(pick[0], pick[1])
		var sp: Vector2 = v._cam.unproject_position(pick[2])
		var mm := InputEventMouseMotion.new(); mm.position = sp; mm.global_position = sp; Input.parse_input_event(mm)
		await _frames(2)
		for down in [true, false]:
			var mb := InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_LEFT; mb.pressed = down; mb.position = sp
			mb.global_position = sp; Input.parse_input_event(mb); await _frames(2)
		await _frames(3)
		print("after click on ", pick[0], ": items=", v.stack.items.size(), " armed=", v._armed, " grab=", v._grab)
	print("handled-by trace done")
	print("items in model=", v.stack.items.size(), "  meshes under _items_node=", v._items_node.get_child_count())
	for c in v._items_node.get_children():
		print("  mesh ", c.get_class(), " pos=", c.position if c is Node3D else "-", " visible=", c.is_visible_in_tree() if c is Node3D else "-")
	await _frames(10)
	var img: Image = v.get_viewport().get_texture().get_image()
	img.save_png("user://packer_shot_outside.png")
	print("saved ", ProjectSettings.globalize_path("user://packer_shot_outside.png"))
	quit()
