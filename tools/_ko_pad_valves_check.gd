# _ko_pad_valves_check.gd — READ-ONLY on Slot 6 (never saves). Opens the KO
# valve view the real way, then uses ONLY real controller presses to work the
# valves: D-pad left/right picks, A (and up/down) opens / shuts.
#   Godot --path . -s res://tools/_ko_pad_valves_check.gd -- <out_dir>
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

func _pad(btn: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = btn
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await process_frame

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
	var vi = null
	for c in kettle.get_children():
		if c.has_method("_launch_knockout_minigame"):
			vi = c
	vi._launch_knockout_minigame(bm, kettle)
	await _frames(15)
	var ko = root.get_node_or_null("KnockoutMinigame")
	var pop = current_scene.find_child("ValveManagerPopup", true, false)
	_ok(ko != null and pop != null, "KO valve view is open")
	var vis = null
	for n in pop.find_children("*", "", true, false):
		if n.has_method("is_ko_view"):
			vis = n
	var fo = root.get_viewport().gui_get_focus_owner()
	print("   focus at start: %s" % (fo.name + " '" + str(fo.get("text")) + "'" if fo else "none"))

	# collect every butterfly valve on the path + their states
	var valves: Array = []
	for p in get_nodes_in_group("connectable_parts"):
		if p.part_key == "butterfly_valve":
			valves.append(p)
	var before: Array = []
	for v in valves:
		before.append(v.is_open)

	# D-pad right until a butterfly valve is picked, then A
	var picked_valve = null
	for i in 10:
		await _pad(JOY_BUTTON_DPAD_RIGHT)
		var pk = ko.picked_node()
		print("   D-pad right → picked %s" % (str(pk.get("part_key")) if pk and pk.get("part_key") else (pk.name if pk else "none")))
		if pk != null and pk in valves:
			picked_valve = pk
			break
	_ok(picked_valve != null, "D-pad right reaches a butterfly valve")
	_ok(vis != null and vis.picked == picked_valve, "the valve view rings the picked valve")
	await _shot(out + "/pad_1_picked.png")
	if picked_valve:
		var was: bool = picked_valve.is_open
		await _pad(JOY_BUTTON_A)
		await _frames(2)
		_ok(picked_valve.is_open != was, "A flips the picked valve (%s → %s)" % [str(was), str(picked_valve.is_open)])
		var others_same := true
		for i in valves.size():
			if valves[i] != picked_valve and valves[i].is_open != before[i]:
				others_same = false
		_ok(others_same, "no other valve changed (Open All not pressed by A)")
		await _pad(JOY_BUTTON_A)
		await _frames(2)
		_ok(picked_valve.is_open == was, "A again flips it back")
		await _pad(JOY_BUTTON_DPAD_UP)
		await _frames(2)
		_ok(picked_valve.is_open, "D-pad up opens it")
		await _pad(JOY_BUTTON_DPAD_DOWN)
		await _frames(2)
		_ok(not picked_valve.is_open, "D-pad down shuts it")
	await _shot(out + "/pad_2_after.png")
	print("ko_pad_valves_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
