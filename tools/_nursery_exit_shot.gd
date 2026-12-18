# tools/_nursery_exit_shot.gd — leaving the forest drops you by the forest
# entrance outside (user 11-26), not up by the brewery. Never saves.
extends Node

func _ready() -> void:
	var out := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://nursery_exit.png"
	await get_tree().process_frame
	var tree := get_tree()
	var pm = get_node("/root/PlayerMover")
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	pm.go_to("res://scenes/outside.tscn", Vector2(2500, 1200), true)
	for i in 40:
		await tree.process_frame
	var pl = tree.current_scene.find_child("Player", true, false)
	print("player at ", pl.global_position if pl else "none")
	# walk down a bit: is the player free to move (not wedged in a wall)?
	var start: Vector2 = pl.global_position
	pl.velocity = Vector2(0, 120)
	for i in 10:
		pl.move_and_slide()
		await tree.physics_frame
	print("moved ", (pl.global_position - start).length())
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	tree.quit()
