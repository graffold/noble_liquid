# tools/_cave_back_exit_shot.gd — the cave's back exit beside the hidden still, in
# the forest. Never saves.
#   godot --fixed-fps 60 --path . res://tools/_cave_back_exit_shot.tscn -- <out_dir>
extends Node

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := "user://" if args.is_empty() else args[0]
	get_node("/root/CaveState")._spring_found = true
	get_node("/root/TimeManager").hour = 12
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	RenderingServer.render_loop_enabled = false   # nothing drawn while it settles (needs --fixed-fps)
	tree.change_scene_to_file("res://scenes/forest.tscn")
	for i in 40:
		await tree.process_frame
	var door := tree.get_first_node_in_group("cave_back_exit") as Node2D
	for cam in tree.current_scene.find_children("*", "Camera2D", true, false):
		(cam as Camera2D).enabled = false
	var c := Camera2D.new()
	tree.current_scene.add_child(c)
	c.position = door.global_position
	c.zoom = Vector2(1.6, 1.6)
	c.make_current()
	RenderingServer.render_loop_enabled = true
	for i in 5:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("back_exit_forest.png"))
	print("saved shots to ", out)
	tree.quit()
