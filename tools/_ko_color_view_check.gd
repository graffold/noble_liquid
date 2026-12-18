# _ko_color_view_check.gd — READ-ONLY on Slot 6 (never saves; parts are only
# changed in memory). Where can the player SEE water → wort during a KO?
#   sight glass > drain hose > an open valve end > nowhere (temp only).
#   Godot --path . -s res://tools/_ko_color_view_check.gd -- <out_dir>
extends SceneTree

var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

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
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = 5
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	paused = false
	var parts: Dictionary = {}
	for p in get_nodes_in_group("connectable_parts"):
		parts[p.part_key] = parts.get(p.part_key, []) + [p]
	var bh = parts["brew_hose"][0]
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
	var drain = parts["drain_hose"][0]
	var drain_valve = null
	var drain_valve_port := -1
	for v in parts["butterfly_valve"]:
		for i in range(v.ports.size()):
			if v.ports[i].get("connected_to_part") == drain:
				drain_valve = v
				drain_valve_port = i
	var fv4 = null
	for n in get_nodes_in_group("fermentor_tanks"):
		if int(n.get("tank_id")) == 4:
			fv4 = n
	var fv_valve = null
	for c in fv4.get_children():
		if c.has_method("toggle_open") and str(c.get("valve_id")) == "bottom_cone":
			fv_valve = c

	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var vi = null
	for c in kettle.get_children():
		if c.has_method("_launch_knockout_minigame"):
			vi = c
	vi._launch_knockout_minigame(bm, kettle)
	await _frames(12)
	var ko = root.get_node_or_null("KnockoutMinigame")
	var pop = current_scene.find_child("ValveManagerPopup", true, false)
	var vis = null
	var status = null
	for n in pop.find_children("*", "", true, false):
		if n.has_method("is_ko_view"):
			vis = n
		if n.has_method("_draw_outlet"):
			status = n          # the SightGlassView
	var kv = kettle.get_node("OutputValve")
	if not kv.is_open:
		kv.toggle_open()
	if not drain_valve.is_open:
		drain_valve._toggle_valve()
	if not drain.is_open:
		drain._toggle_valve()
	if fv_valve.is_open:
		fv_valve.toggle_open()
	# the drain hose has no open/close of its own
	drain._toggle_valve()
	_ok(drain.is_open, "drain hose can't be shut (the valve in front of it decides)")
	var in_picker := false
	for it in ko._ko_valve_items():
		if it["node"] == drain:
			in_picker = true
	_ok(not in_picker, "drain hose isn't in the D-pad valve list")
	ko.set_dial("pump", 0.6)          # slow: a long push-out to look at
	ko.press_start()
	await create_timer(0.8).timeout

	# 1) sight glass on the path
	_ok(status.mode == "glass" and status.liquid.a > 0.0, "1) sight glass on the path → sight glass shows the colour")
	await _shot(out + "/cv_1_sight_glass.png")

	# 2) no sight glass (swapped for a plain pipe in memory) → the drain hose
	var sg = parts["sight_glass_part"][0]
	sg.part_key = "pipe_3ft"
	await create_timer(0.5).timeout
	print("   (2: mode=%s liquid_a=%.2f flowing=%s)" % [status.mode, status.liquid.a, str(status.flowing)])
	_ok(status.mode == "drain" and status.liquid.a > 0.0 and status.flowing,
		"2) no sight glass, drain hose open → water seen pouring out of the drain hose")
	_ok(vis.liquid_color.a == 0.0 and vis.spill_color.a > 0.0, "   pipes stay plain; the drain hose shows the stream")
	await _shot(out + "/cv_2_drain_hose.png")

	# 3) no drain hose either: take it off its valve → an open valve end pours
	drain_valve.disconnect_port(drain_valve_port)
	drain.queue_free()
	await _frames(3)
	vis._compute_flow()
	await create_timer(0.5).timeout
	_ok(status.mode == "open_end" and status.flowing, "3) open valve with nothing on it → seen pouring out of the valve")
	_ok(ko.ko_status()["to_drain"], "   …and it counts as a drain (water there isn't going into the FV)")
	await _shot(out + "/cv_3_open_valve.png")

	# 4) shut that valve, send it to the FV → nowhere to see it: temp only
	drain_valve._toggle_valve()
	fv_valve.toggle_open()
	await create_timer(0.5).timeout
	_ok(status.mode == "none", "4) no sight glass / drain / open end → 'can't see the line', temp only")
	var said := ""
	for l in pop.find_children("*", "Label", true, false):
		if "open the valve with nothing" in l.text:
			said = l.text
	_ok(said != "", "   …and it says to crack open the shut valve with nothing on it")
	await _shot(out + "/cv_4_no_view.png")

	# pump icon: faster pump → faster impeller
	ko.set_dial("pump", 0.4)      # 10 %
	await _frames(2)
	vis._pump_ang = 0.0
	vis._pump_last_ms = Time.get_ticks_msec()
	await create_timer(0.5).timeout
	var slow: float = vis._pump_ang
	ko.set_dial("pump", 3.6)      # 90 %
	await _frames(2)
	vis._pump_ang = 0.0
	vis._pump_last_ms = Time.get_ticks_msec()
	await create_timer(0.5).timeout
	var fast: float = vis._pump_ang
	_ok(fast > slow * 4.0, "pump impeller spins faster at 90%% than 10%% (%.1f vs %.1f rad in 0.5 s)" % [fast, slow])
	print("ko_color_view_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
