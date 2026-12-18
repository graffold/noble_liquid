# _forest_map_shot.gd — screenshots of the forest's zoomed-in view on a lookout (with
# the map hint) and the hand-drawn map (whole forest + Oak filter close-up).
# Run WINDOWED:  Godot --path . --resolution 1280x720 -s res://tools/_forest_map_shot.gd -- --out=C:/path/dir
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _shot(dir: String, nm: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(nm))
	print("[SHOT] ", dir.path_join(nm))

func _run() -> void:
	var dir := OS.get_user_data_dir()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			dir = a.substr(6)
	for i in 3:
		await process_frame
	paused = false
	var st = root.get_node("/root/ForestMapState")
	st.reset()
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	paused = false
	await create_timer(0.6).timeout
	var world: Node = forest.find_child("World", false, false)
	var player := world.get_node("Player") as Node2D
	# the overlook first (zoomed-in view + the hint)
	player.global_position = Vector2(2240, 540)
	await create_timer(1.0).timeout
	await _shot(dir, "forest_lookout_hint.png")
	player.global_position = Vector2(1000, 4760)   # the north summit
	await create_timer(0.5).timeout
	var view = forest.open_map()
	await create_timer(0.3).timeout
	await _shot(dir, "forest_map_whole.png")
	view.set_filter("Oak")
	view.set_close_up(true)
	await create_timer(0.2).timeout
	await _shot(dir, "forest_map_oak_closeup.png")
	view.set_filter("water")
	view.set_close_up(false)
	await create_timer(0.2).timeout
	await _shot(dir, "forest_map_water.png")
	view.close()
	forest.queue_free()
	await process_frame
	st.reset()
	quit(0)
