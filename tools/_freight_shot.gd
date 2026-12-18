# tools/_freight_shot.gd — Band 3 cold storage shots: the steel bridge with the
# forklift + a keg pallet, the Freight Lift at the cave mouth, a gallery. Never saves.
#   godot --path . res://tools/_freight_shot.tscn -- <out_dir>
extends Node

func _shot(path: String) -> void:
	for i in 25:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func _wait(path: String) -> void:
	var tree := get_tree()
	for i in 300:
		if tree.current_scene and String(tree.current_scene.scene_file_path) == path:
			break
		await tree.process_frame
	for i in 14:
		await tree.process_frame
	tree.paused = false

func _ready() -> void:
	var out := "user://"
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	var tree := get_tree()
	var cf = get_node("/root/CaveFreight")
	var cs = get_node("/root/CaveState")
	var pm = get_node("/root/PlayerMover")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	cf.reset()
	cf.bridge_upgraded = true
	cf.freight_lift_built = true
	await tree.process_frame
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file(cf.BREWERY)
	await _wait(cf.BREWERY)
	var fl = tree.current_scene.find_child("Forklift1", true, false)
	var pal = tree.current_scene.find_child("HalfBBLPallet", true, false)
	pm._enter_forklift(fl)
	fl._attach(pal)
	cf._cooldown = 0.0
	cf._on_brewery_door(fl)
	await _wait(cf.OUTSIDE)
	var tf = tree.current_scene.find_child("TravelForklift", true, false)
	tf.global_position = Vector2(4110, 725)
	tf.rotation = PI / 2.0
	for c in tf.get_children():
		if c is Camera2D:
			c.reset_smoothing()
	await _shot(out.path_join("freight_bridge.png"))
	cf._cooldown = 0.0
	cf._on_outside_cave_door(tf)
	await _wait(cf.CAVE)
	tf = tree.current_scene.find_child("TravelForklift", true, false)
	var lift = tree.current_scene.find_child("FreightLift", true, false)
	tf.global_position = lift.global_position + Vector2(-20, 40)
	tf.rotation = 0.0
	await _shot(out.path_join("freight_lift.png"))
	# a gallery on Lower Level 21 with some pallets
	cs._level_unlocked = 3
	var row: int = cs.row_of_floor(22)
	cs.note_floor_reached(row)
	var r: Rect2i = cs.floor_rect(row)
	var c0 := Vector3i(r.position.x + r.size.x / 2 - 3, row, r.position.y + r.size.y / 2 - 1)
	for dz in 3:
		for dx in 6:
			var c := c0 + Vector3i(dx, 0, dz)
			cs.force_hollow(c)
			cs._modified[c]["dist"] = 1
	cf.forklift_at_lift = true
	cf.send_down(row)
	for i in 9:
		cf.stored[row].append({"pallet": {"cargo_var": "cases_can", "cargo_qty": 60}, "kegs": [], "label": "60 cases"})
	pm._exit_forklift()
	await get_tree().process_frame
	tree.current_scene._set_floor(row, c0 + Vector3i(2, 0, 1))
	await _shot(out.path_join("freight_gallery.png"))
	print("saved freight shots to ", out)
	tree.quit()
