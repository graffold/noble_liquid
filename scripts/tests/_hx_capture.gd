# _hx_capture.gd — loads the real brewery, frames the (compact) Heat Exchanger,
# then runs an IN-WORLD knockout and captures the brewery with the HUD strip and
# the HX close-up. Run WITHOUT --headless:
#   Godot --path <proj> -s res://scripts/tests/_hx_capture.gd -- <out_dir>
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _shot(path: String) -> void:
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [path, "OK" if img != null and img.save_png(path) == OK else "ERR"])

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	change_scene_to_file("res://scenes/main.tscn")
	await create_timer(2.5).timeout
	var scn := current_scene
	var hx = scn.find_child("HeatExchanger", true, false) if scn else null
	if hx == null:
		print("HX NOT FOUND"); quit(1); return
	print("HX at %s scale %s" % [str(hx.global_position), str(hx.scale)])
	for n in root.find_children("*", "CanvasLayer", true, false):
		var sc = n.get_script()
		if sc != null and "naming" in String(sc.resource_path):
			n.queue_free()
			var ms = root.get_node_or_null("MenuStack")
			if ms and ms.has_method("pop"):
				ms.pop()
	paused = false
	var player = scn.find_child("Player", true, false)
	if player:
		player.global_position = hx.global_position + Vector2(-30, 50)
	await process_frame
	var cam = root.get_viewport().get_camera_2d()
	if cam:
		cam.zoom = Vector2(2.0, 2.0)
		cam.global_position = hx.global_position + Vector2(-60, -30)
		cam.reset_smoothing()
	await create_timer(0.8).timeout
	_shot(out_dir + "/hx_idle.png")

	# Lay a real ground hose from the KO vessel's outlet to the first fermentor.
	var kov = load("res://scripts/brewing/heat_exchanger.gd").find_ko_vessel(self)
	var fv = null
	for f in get_nodes_in_group("fermentor_tanks"):
		fv = f
		break
	if fv == null:
		for n in scn.find_children("*", "StaticBody2D", true, false):
			if n.get_script() != null and "fermentor_tank" in String(n.get_script().resource_path):
				fv = n
				break
	if kov and fv:
		var hose = load("res://scripts/brewing/hose_ground.gd").new()
		hose.source_owner = kov
		hose.target_owner = fv
		hose.source_valve = kov.get_node_or_null("OutputValve")
		for c in fv.get_children():
			if c.get_script() != null and "tank_valve" in String(c.get_script().resource_path):
				hose.target_valve = c
				print("FV valve %s" % str(c.name))
				break
		var a: Vector2 = kov.global_position + Vector2(20, 50)
		var b: Vector2 = fv.global_position + Vector2(0, 40)
		hose.path_points = PackedVector2Array([a, Vector2(a.x, (a.y + b.y) * 0.5), Vector2(b.x, (a.y + b.y) * 0.5), b])
		scn.add_child(hose)
		print("hose %s -> %s" % [str(kov.name), str(fv.name)])
	var ko = load("res://scripts/brewing/knockout_minigame.gd").new()
	ko.name = "KnockoutMinigame"
	ko.world_mode = true
	root.add_child(ko)
	await process_frame
	ko.start({"yeast_name": "Pacific Hoppy", "style_name": "IPA", "recipe_name": "Capture",
		"boil_volume_bbl": 5.0, "wort_srm": 6.0, "bk_vessel": kov})
	if cam and kov and fv:
		cam.zoom = Vector2(1.4, 1.4)
		cam.global_position = (kov.global_position + fv.global_position) * 0.5
		cam.reset_smoothing()
	ko._on_start_pressed()
	ko._on_pump_wheel_turned(0.5)
	ko._on_cold_wheel_turned(1.0)
	ko._on_glycol_handle_turned(0.35)
	await create_timer(2.5).timeout
	_shot(out_dir + "/ko_world_closeup.png")
	ko.toggle_closeup()
	await create_timer(0.5).timeout
	_shot(out_dir + "/ko_world_hud.png")
	var fvv = null
	for h in get_nodes_in_group("ground_hoses"):
		if h.get("target_valve") != null:
			fvv = h.get("target_valve")
	if fvv and fvv.has_method("toggle_open"):
		fvv.toggle_open()          # player clicks the FV valve shut
		await create_timer(0.6).timeout
		_shot(out_dir + "/ko_world_valve_shut.png")
	print("paused during KO: %s" % str(paused))
	quit(0)
