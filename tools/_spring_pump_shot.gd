# tools/_spring_pump_shot.gd — the OG's hand pump at the cave spring (user 11-26):
# broken, then fixed with its menu open. Never saves.
extends Node

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://spring_pump.png"
	var cs = get_node("/root/CaveState")
	var ms = get_node("/root/MoonshineState")
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242})
	cs.discover_spring()
	ms.reset()
	ms.still_found = true; ms.still_fixed = true; ms.cave_water_piped = true
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await tree.process_frame
	var ctrl = tree.get_first_node_in_group("pad_right_stick_camera")
	ctrl.set("_fixed_depth", cs.SPRING_CELL.z)
	ctrl._paint_all()
	ctrl._refresh_spring_features()
	var pl = tree.current_scene.find_child("Player", true, false)
	var pump = ctrl.get("_spring_pump")
	pl.global_position = pump.global_position + Vector2(-40, 10)
	for i in 15:
		await tree.process_frame
	await _shot(out.replace(".png", "_broken.png"))
	ms.hand_pump_fixed = true
	ms.still_water = 1
	ms.changed.emit()
	pump.open_menu()
	for i in 8:
		await tree.process_frame
	await _shot(out.replace(".png", "_menu.png"))
	tree.quit()
