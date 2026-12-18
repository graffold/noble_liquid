# tools/_outside_overview_shot.gd — the whole outside map from above (layout
# checks: where the buildings and the farm sit). Never saves.
#   godot --path . res://tools/_outside_overview_shot.tscn -- <out.png>
extends Node

func _ready() -> void:
	var out := "user://outside_overview.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/outside.tscn")
	for i in 40:
		await tree.process_frame
	var sc := tree.current_scene
	var player := sc.find_child("Player", true, false) as Node2D
	if player:
		player.set_physics_process(false)
		player.global_position = Vector2(2000, 300)
	for cam in sc.find_children("*", "Camera2D", true, false):
		(cam as Camera2D).enabled = false
	var c := Camera2D.new()
	c.position = Vector2(2100, 250)
	c.zoom = Vector2(0.29, 0.29)
	sc.add_child(c)
	c.make_current()
	for i in 20:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	tree.quit()
