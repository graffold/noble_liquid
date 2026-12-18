# tools/_tree_shot.gd — the forest's tree art: a medium view, and the player
# standing behind a tree (its canopy fades). Read-only.
#   godot --path . res://tools/_tree_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://tree_shot.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	get_node("/root/TrailState").reset()
	tree.change_scene_to_file("res://scenes/forest.tscn")
	for i in range(60):
		await tree.process_frame
	var forest := tree.current_scene
	var world := forest.get_node("World")
	var player := world.get_node("Player") as Node2D
	# the busiest-looking spot near the start: the tree with most neighbours
	var best: Node2D = null
	var best_n := -1
	for a in world.get_children():
		if not (a is TreeNode) or a.is_queued_for_deletion() or a.global_position.distance_to(Vector2(1500, 4600)) > 1600:
			continue
		var n := 0
		for b in world.get_children():
			if (b is TreeNode or b is RubberTreeNode) and b != a and b.global_position.distance_to(a.global_position) < 260:
				n += 1
		if n > best_n:
			best_n = n
			best = a
	var art: TreeArt = best.get_node("Art")
	player.global_position = best.global_position + Vector2(260, 160)
	var cam := get_viewport().get_camera_2d()
	if cam:
		cam.zoom = Vector2(0.9, 0.9)
	for i in range(40):
		await tree.process_frame
	await _shot(out)
	player.global_position = best.global_position + art.canopy_center() + Vector2(6, 10)
	for i in range(40):
		await tree.process_frame
	await _shot(out.replace(".png", "_behind.png"))
	get_tree().quit()
