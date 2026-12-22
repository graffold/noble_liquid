# Bottle release in the real brewery: folding table, pallet behind it, a line of
# guests, and the table menu. Needs a window:
#   Godot --path . -s res://tools/_bottle_release_shot.gd -- out=<dir>/
extends SceneTree

var OUT := "user://"

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	_run.call_deferred()

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT + "release_%s.png" % tag)
	print("[shot] release_", tag)

func _run() -> void:
	var tes = root.get_node("/root/TaproomEventsState")
	var gm = root.get_node("/root/GameManager")
	root.get_node("/root/SaveSystem").active_slot = -1
	tes.bottle_release = {"style": "stout", "day": root.get_node("/root/TimeManager").total_day_count()}
	change_scene_to_file("res://scenes/main.tscn")
	for i in 20:
		await process_frame
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("/root/MenuStack")._depth = 0
	paused = false
	var t = get_first_node_in_group("folding_table")
	print("[shot] default table spot ", t.global_position)
	t.global_position = Vector2(900, 760)
	var p = load("res://scripts/logistics/pallet.gd").new()
	p.name = "RelShot"
	p.position = Vector2(900, 620)
	current_scene.get_node("World/Brewery").add_child(p)
	p.load_cargo("bottle_cases_full", 30)
	p.set_meta("packaged_beer_data", {"recipe_name": "Midnight Stout", "target_style": "stout", "total_score": 82.0, "label_color": "#7a3fb0", "cases_count": 30})
	var pl = get_first_node_in_group("player")
	pl.global_position = Vector2(930, 712)
	print("[shot] release ", tes.bottle_release, " today ", root.get_node("/root/TimeManager").total_day_count(), " state ", gm.current_state)
	tes.bottle_release["day"] = root.get_node("/root/TimeManager").total_day_count()
	gm.current_state = gm.GameState.PLAYING
	gm.enter_taproom()
	for i in 30:
		await process_frame
	var rd = get_first_node_in_group("release_day")
	t.open_menu()
	for i in 5:
		await process_frame
	await _shot("menu")
	t.close_menu()
	print("[shot] open: '", rd.open_sales(), "'")
	for i in 150:
		await process_frame
	await _shot("line")
	print("[shot] camera ", root.get_camera_2d().global_position, " turned ", root.get_node("/root/TaproomView").turned)
	quit()
