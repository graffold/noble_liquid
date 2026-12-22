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
	t.global_position = Vector2(600, 560)
	var p = load("res://scripts/logistics/pallet.gd").new()
	p.name = "RelShot"
	p.position = Vector2(600, 420)
	current_scene.get_node("World/Brewery").add_child(p)
	p.load_cargo("bottle_cases_full", 30)
	p.set_meta("packaged_beer_data", {"recipe_name": "Midnight Stout", "target_style": "stout", "total_score": 82.0, "label_color": "#7a3fb0", "cases_count": 30})
	var pl = get_first_node_in_group("player")
	pl.global_position = Vector2(630, 512)
	print("[shot] release ", tes.bottle_release, " today ", root.get_node("/root/TimeManager").total_day_count(), " state ", gm.current_state)
	tes.bottle_release["day"] = root.get_node("/root/TimeManager").total_day_count()
	gm.current_state = gm.GameState.PLAYING
	gm.enter_taproom()
	for i in 30:
		await process_frame
	var rd = get_first_node_in_group("release_day")
	# Lay a folded line of belts, and snap it half done with the preview showing.
	for g in ["packaging_lines"]:
		for n in get_nodes_in_group(g):
			n.global_position = Vector2(-5000, -5000)
	var q = t.queue
	q.start_editing()
	pl.global_position = Vector2(760, 700)
	for off in [Vector2(0, 240), Vector2(96, 240), Vector2(96, 0)]:
		q.point_to(q.front_spot() + off + Vector2(0, 28))
		print("[shot] corner ", off, " ", q.add_corner())
	q.point_to(q.front_spot() + Vector2(336, 28))
	for i in 5:
		await process_frame
	await _shot("editing")
	q.add_corner()
	q.stop_editing()
	pl.global_position = Vector2(630, 512)
	t.open_menu()
	for i in 5:
		await process_frame
	await _shot("menu")
	t.close_menu()
	# Step 3: serving station with a keg beside the belts, and a guide.
	var st = get_first_node_in_group("release_station")
	st.global_position = q.point_at(130.0) + Vector2(-80, 0)
	for k in get_nodes_in_group("beer_kegs"):
		k.empty_keg()
		k.is_clean = true
		k.fill_with_beer({"recipe_name": "Line Lager"}, 200.0, "", 70.0, 70.0, true)
		k.global_position = st.global_position + Vector2(-50, 0)
		break
	var e = load("res://scripts/employees/employee.gd").new()
	e.employee_name = "Sam"
	root.get_node("/root/StaffRoster").hire(e)
	t.next_guide()
	t.open_menu()
	for i in 5:
		await process_frame
	await _shot("menu_perks")
	t.close_menu()
	print("[shot] open: '", rd.open_sales(), "'")
	pl.global_position = Vector2(760, 700)
	for i in 180:
		await process_frame
	await _shot("line")
	# Step 4: moving belts with people waiting, then the sign.
	q.start_editing(true)
	q.undo_corner()
	q.undo_corner()
	q.point_to(q.front_spot() + Vector2(240, 240 + 28))
	q.add_corner()
	q.point_to(q.front_spot() + Vector2(240, 60))
	for i in 3:
		await process_frame
	await _shot("move_belts")
	q.stop_editing()
	for i in 90:
		await process_frame
	q.start_sign()
	q.point_to(rd.line[mini(5, rd.line.size() - 1)].global_position)
	await process_frame
	await _shot("sign_pick")
	q.place_sign()
	for i in 12:
		await process_frame
	await _shot("sign")
	t.open_menu()
	for i in 5:
		await process_frame
	await _shot("menu_selling")
	t.close_menu()
	print("[shot] camera ", root.get_camera_2d().global_position, " turned ", root.get_node("/root/TaproomView").turned)
	quit()
