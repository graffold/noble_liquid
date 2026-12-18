# tools/_cave_map_shot.gd — the cave's corner cube map with the limestone
# spring, the old pipe and the back exit marked (user 11-26). Never saves.
#   godot --path . res://tools/_cave_map_shot.tscn -- <out.png>
extends Node

func _ready() -> void:
	var out := "user://cave_map_shot.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var cs = get_node("/root/CaveState")
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242})
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await tree.process_frame
	if not OS.get_cmdline_user_args().has("--unfound"):
		cs.discover_spring()
	var ctrl = tree.get_first_node_in_group("pad_right_stick_camera")
	var cmap = ctrl.get("_cave_map")
	cmap.set("_cam_yaw", -35.0)
	cmap.set("_cam_pitch", -20.0)
	for i in 20:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	tree.quit()
