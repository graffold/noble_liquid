# _valve_control_capture.gd — READ-ONLY on the user's Slot 6 (never saves):
# opens FV 4's Valve Control (1) with no kettle hose, (2) with the kettle hosed
# to the brew hose, and screenshots both. Checks the kettle shows as the source,
# the tank as the destination, and the cross's side valves go one UP, one DOWN.
#   Godot --path . -s res://tools/_valve_control_capture.gd -- <out_dir>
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

func _open(fi, fv) -> Node:
	var all_parts: Array = fi._find_all_parts_on_fmt()
	var valves: Array = []
	for p in all_parts:
		var pdef = load("res://scripts/brewing/parts_database.gd").get_part_by_key(p.part_key)
		if pdef and (pdef.can_open_close or pdef.is_drain):
			valves.append(p)
	fi._open_valve_manager(all_parts, valves)
	await _frames(6)
	return current_scene.find_child("ValveManagerPopup", true, false)

func _close(layer) -> void:
	var ms = root.get_node_or_null("MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()
	await _frames(3)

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
	var fv = null
	for n in get_nodes_in_group("fermentor_tanks"):
		if int(n.get("tank_id")) == 4:
			fv = n
	var fi = null
	for c in fv.get_children():
		if c.has_method("_open_valve_manager"):
			fi = c

	# (1) no kettle hose: FMT on the left, cross side valves up + down
	var layer = await _open(fi, fv)
	var vis = layer.find_child("*", true, false) if layer else null
	for n in layer.find_children("*", "", true, false):
		if n.has_method("is_ko_view"):
			vis = n
	_ok(vis != null and not vis.is_ko_view(), "no kettle hose → plain tank view")
	var ys: Dictionary = {}
	for node in vis._layout_nodes:
		ys[node["part"].part_key + "_%d" % node["part"].get_instance_id()] = node["y"]
	var cross_y := 0.0
	var valve_ys: Array = []
	for node in vis._layout_nodes:
		if node["part"].part_key == "cross_fitting":
			cross_y = node["y"]
	for node in vis._layout_nodes:
		if node["part"].part_key == "butterfly_valve":
			valve_ys.append(node["y"])
	var above := 0
	var below := 0
	for y in valve_ys:
		if y < cross_y - 1.0:
			above += 1
		elif y > cross_y + 1.0:
			below += 1
	_ok(above == 1 and below == 1, "cross side valves: %d above, %d below" % [above, below])
	await create_timer(0.4).timeout
	await _shot(out + "/valve_control_1_tank_only.png")
	await _close(layer)

	# (2) hose the kettle to the brew hose's open end, like the player does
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

	layer = await _open(fi, fv)
	vis = null
	for n in layer.find_children("*", "", true, false):
		if n.has_method("is_ko_view"):
			vis = n
	_ok(vis != null and vis.is_ko_view(), "kettle hose → KO view (kettle on the left)")
	_ok(vis != null and vis._root_part == bh, "diagram starts at the brew hose the kettle feeds")
	_ok(vis != null and vis._dest_placed, "the FMT is drawn as where the beer goes")
	await create_timer(0.4).timeout
	await _shot(out + "/valve_control_2_from_kettle.png")
	# open the path: kettle valve + tank valve open → FILLING
	if vis:
		if not vis._vessel_valve.is_open:
			vis._toggle_tank_valve(vis._vessel_valve)
		if vis._dest_valve and not vis._dest_valve.is_open:
			vis._toggle_tank_valve(vis._dest_valve)
		vis._compute_flow()
		vis.queue_redraw()
		_ok(vis._dest_reached(), "beer reaches the tank with the straight path open")
	await create_timer(0.4).timeout
	await _shot(out + "/valve_control_3_filling.png")

	# (4) pump / water / glycol on the same page — set them BEFORE the KO
	var hx = null
	for n in layer.find_children("*", "", true, false):
		if n.has_method("_changed") and n.get("_dials") != null:
			hx = n
	_ok(hx != null, "pump + HX controls are on the Valve Control page")
	var KM = load("res://scripts/brewing/knockout_minigame.gd")
	KM.dial_preset.clear()
	if hx:
		var plus = null
		for b in hx.find_children("*", "Button", true, false):
			if b.get("dial") == hx._dials["pump"] and b.get("dir") == 1:
				plus = b
		for i in 25:
			plus.button_down.emit()          # 25 taps on the pump's +
		hx._dials["cold"].nudge(1)
		for i in 20:
			hx._dials["cold"].nudge(1)
		hx._dials["glycol"].nudge(1)
		await _frames(3)
	var want_pump: float = float(KM.dial_preset.get("pump", 0.0))
	_ok(want_pump > 0.5, "pump set ahead on this page (%.2f turns)" % want_pump)
	await _shot(out + "/valve_control_4_dials_set.png")
	await _close(layer)
	# start the in-world KO the real way
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var vi = null
	for c in kettle.get_children():
		if c.has_method("_launch_knockout_minigame"):
			vi = c
	vi._launch_knockout_minigame(bm, kettle)
	await _frames(10)
	var ko = root.get_node_or_null("KnockoutMinigame")
	_ok(ko != null and absf(ko.dial_raw("pump") - want_pump) < 0.01,
		"the KO starts with the pump set on the Valve Control page (%.2f)" % (ko.dial_raw("pump") if ko else -1.0))
	if ko:
		ko._on_start_pressed()
	await create_timer(4.0).timeout
	# reopen Valve Control DURING the KO and turn glycol from there
	layer = await _open(fi, fv)
	hx = null
	for n in layer.find_children("*", "", true, false):
		if n.has_method("_changed") and n.get("_dials") != null:
			hx = n
	var g0: float = ko.dial_raw("glycol") if ko else 0.0
	if hx:
		for i in 5:
			hx._dials["glycol"].nudge(1)
	await _frames(3)
	_ok(ko != null and ko.dial_raw("glycol") > g0 + 1.0, "turning glycol here turns the KO's glycol (%.0f° → %.0f°)" % [g0, ko.dial_raw("glycol") if ko else -1.0])
	await create_timer(2.0).timeout
	await _shot(out + "/valve_control_5_during_ko.png")
	print("valve_control_capture: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
