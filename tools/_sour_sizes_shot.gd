# _sour_sizes_shot.gd — the Sour Warehouse with its coolship + foeders at a
# given size (user 12-21: real-size vessels; does the biggest fit?).
# Run (needs a window):
#   Godot --path . --resolution 1600x1000 -s res://tools/_sour_sizes_shot.gd -- <out_dir> <coolship_bbl> <foeder_bbl...>
# e.g. "-- out 250 250 250 250" or "-- out 5 5 5 5" (starter room);
# TANK_BBL=250 in the environment also builds the blending tank that size.
extends SceneTree

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	var cool_bbl: int = int(args[1]) if args.size() > 1 else 250
	var foeder_bbl: Array = []
	for i in range(2, args.size()):
		foeder_bbl.append(int(args[i]))
	DisplayServer.window_set_size(Vector2i(1600, 1000))
	var tm = root.get_node("/root/TimeManager")
	var day0 := 200
	tm.year = 1; tm.month = posmod(day0 - 1, 364) / 28 + 1; tm.day = posmod(day0 - 1, 364) % 28 + 1
	tm.hour = 13; tm.minute_of_day = 13 * 60.0
	tm._day_timer = 13.0 / 24.0 * tm.REAL_SECONDS_PER_DAY
	root.get_node("/root/BrewhouseLoadout").size_bbl = 250
	change_scene_to_file("res://scenes/sour_warehouse.tscn")
	await _frames(10)
	var SVS = load("res://scripts/data/sour_vessel_spec.gd")
	if cool_bbl > 5:
		print("[shot] coolship: ", SVS.build(self, "coolship", cool_bbl))
	for b in foeder_bbl:
		if b > 5:
			print("[shot] foeder: ", SVS.build(self, "foeder", b))
	var tank_bbl: int = int(OS.get_environment("TANK_BBL")) if OS.get_environment("TANK_BBL") != "" else 0
	if tank_bbl > 15:
		print("[shot] blend tank: ", SVS.build(self, "blend_tank", tank_bbl))
	var scene := current_scene
	var cs = get_nodes_in_group("coolships")[0]
	cs.current_batch = {"recipe_name": "Cave Lambic", "bbl": float(cool_bbl)}
	cs.cool_start_day = tm.total_day_count() - 1
	cs._refresh()
	var fs := get_nodes_in_group("foeders")
	fs[0].receive_batch({"recipe_name": "Cave Lambic", "bbl": float(fs[0].capacity_bbl)})
	fs[0].souring_start_day = tm.total_day_count() - 8
	for f in fs:
		f._update_label()
	var pm = root.get_node_or_null("/root/PlayerMover")
	var player := scene.find_child("Player", true, false) as Node2D
	var cam: Camera2D = pm.camera if pm and pm.camera else null
	if cam == null:
		cam = Camera2D.new(); scene.add_child(cam); cam.make_current()
	for k in 2:
		if player:
			player.global_position = Vector2(800, 930)
		cam.global_position = Vector2(800, 545)
		cam.zoom = Vector2(0.92, 0.92)   # the whole room
		await _frames(60)
	var name := "sour_sizes_%d_%s.png" % [cool_bbl, "-".join(foeder_bbl.map(func(x): return str(x)))]
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name))
	print("[shot] wrote ", name)
	quit()
