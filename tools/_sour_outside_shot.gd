# _sour_outside_shot.gd — the sour warehouse from outside (via change_scene, like walking out).
# Run (needs a window):  Godot --path . -s res://tools/_sour_outside_shot.gd -- <out_dir> [steam|cave]
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	var mode: String = args[1] if args.size() > 1 else ""
	DisplayServer.window_set_size(Vector2i(1600, 1000))
	var tm = root.get_node("/root/TimeManager")
	tm.month = 5; tm.day = 10; tm.hour = 13; tm.minute_of_day = 13 * 60.0
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(12)
	var scene := current_scene
	var ext = scene.get_node_or_null("World/SourWarehouse/Exterior")
	if ext and mode != "":
		ext.smoke_override = 1 if mode == "steam" else 0
		if mode == "cave":
			ext.smoke_override = -1
			var al = root.get_node("/root/CaveAirline")
			al._log.append({"note_key": "funky_peach", "tier": 2, "day_started": tm.total_day_count(), "day_ended": -1})
	var player := scene.find_child("Player", true, false) as Node2D
	var pm = root.get_node_or_null("/root/PlayerMover")
	var cam: Camera2D = pm.camera if pm and pm.camera else null
	for i in 3:
		if player:
			player.global_position = Vector2(3300, 260)
		await _frames(40)
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("sour_outside%s.png" % ("_" + mode if mode != "" else "")))
	print("[shot] outside done cam=", cam.zoom if cam else "none")
	quit()
