# _ko_slot6_capture.gd â€” READ-ONLY: the user's Slot 6 exactly as they play it.
# Hoses the kettle to the brew hose, starts the in-world KO through the REAL
# launch path, and screenshots at the game's own camera zoom. Never saves.
#   Godot --path . -s res://tools/_ko_slot6_capture.gd -- <out_dir> [tag]
extends SceneTree

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [path, "OK" if img != null and img.save_png(path) == OK else "ERR"])

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	var tag: String = args[1] if args.size() > 1 else "now"
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = 5
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	paused = false
	var bh = null
	for p in get_nodes_in_group("connectable_parts"):
		if p.part_key == "brew_hose":
			bh = p
	var free_port := -1
	for i in range(bh.ports.size()):
		if not bh.ports[i]["is_occupied"] and bh.ports[i].get("connected_to_part") == null:
			free_port = i
	var kettle = null
	for v in get_nodes_in_group("vessels"):
		if str(v.vessel_key) == "boil_kettle":
			kettle = v
	var drag = load("res://scripts/brewing/hose_drag.gd").new()
	drag.source_valve = kettle.get_node("OutputValve")
	drag.source_owner = kettle
	current_scene.add_child(drag)
	await process_frame
	drag._is_dragging = true
	drag.waypoints = [drag.source_valve.global_position]
	bh._connect_hose_to_port(drag, free_port)
	await _frames(5)
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var player = current_scene.find_child("Player", true, false)
	player.global_position = kettle.global_position + Vector2(60, 90)
	await _frames(20)
	var vi = null
	for c in kettle.get_children():
		if c.has_method("_launch_knockout_minigame"):
			vi = c
	if vi == null:
		print("no VesselInteraction on the kettle"); quit(1); return
	vi._launch_knockout_minigame(bm, kettle)
	await _frames(10)
	var ko = root.get_node_or_null("KnockoutMinigame")
	print("KO running: %s" % str(ko))
	await create_timer(0.5).timeout
	print("focus %s free %s bk %s parts %d links %d" % [str(ko._ko_focus_rect()), str(ko._ko_free_rect()), str(ko._bk_vessel.global_position), ko._pathway_parts.size(), ko._fv_links.size()])
	for l in ko._fv_links: print("  link fv %s at %s" % [str(l.get("fmt").name), str(l.get("fmt").global_position)])
	var cam = root.get_viewport().get_camera_2d()
	print("camera zoom %s at %s, window %s" % [str(cam.zoom) if cam else "-", str(cam.global_position) if cam else "-", str(root.size)])
	await create_timer(0.6).timeout
	await _shot(out + "/s6_%s_0_start.png" % tag)
	if ko:
		ko._on_start_pressed()
		await create_timer(0.3).timeout
	# â”€â”€ Controller only, real D-pad events â”€â”€
	var ov = kettle.get_node("OutputValve")
	var fails := 0
	if ov and ov.is_open:
		ov.toggle_open()                        # start shut so the D-pad has to open it
	await _dpad(JOY_BUTTON_DPAD_UP, 12)         # pump (picked first)
	var pump_pct: float = ko._pump_wheel.get_open_pct()
	print("  %s pump after 12Ã— D-pad up: %.0f%%" % ["ok  " if pump_pct > 0.1 else "FAIL", pump_pct * 100.0])
	fails += 0 if pump_pct > 0.1 else 1
	await _dpad(JOY_BUTTON_DPAD_RIGHT, 1)       # cold water
	await _dpad(JOY_BUTTON_DPAD_UP, 8)
	var picked := ""
	for i in range(8):                          # walk right to the kettle outlet
		await _dpad(JOY_BUTTON_DPAD_RIGHT, 1)
		picked = str(ko._sel_items[ko._sel_idx]["name"])
		if picked == "Kettle outlet":
			break
	print("  %s D-pad reached '%s'" % ["ok  " if picked == "Kettle outlet" else "FAIL", picked])
	fails += 0 if picked == "Kettle outlet" else 1
	await _dpad(JOY_BUTTON_DPAD_UP, 1)
	print("  %s kettle outlet opened by D-pad up: %s" % ["ok  " if ov.is_open else "FAIL", str(ov.is_open)])
	fails += 0 if ov.is_open else 1
	var names: Array = []
	for it in ko._sel_items:
		names.append(it["name"])
	print("  D-pad picks: %s" % str(names))
	await create_timer(3.0).timeout
	await _shot(out + "/s6_%s_1_flowing.png" % tag)
	# walk to the FV valve and show its ring
	for i in range(8):
		await _dpad(JOY_BUTTON_DPAD_RIGHT, 1)
		if "FV" in str(ko._sel_items[ko._sel_idx]["name"]):
			break
	await create_timer(0.6).timeout
	await _shot(out + "/s6_%s_2_fv_valve_picked.png" % tag)
	ko.toggle_closeup()
	await create_timer(0.8).timeout
	await _shot(out + "/s6_%s_3_panel_closed.png" % tag)
	print("ko_slot6_capture: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)

func _dpad(btn: int, n: int) -> void:
	for i in n:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = btn
		e.pressed = true
		Input.parse_input_event(e)
		await process_frame
		var u := InputEventJoypadButton.new()
		u.device = 0
		u.button_index = btn
		u.pressed = false
		Input.parse_input_event(u)
		await process_frame
