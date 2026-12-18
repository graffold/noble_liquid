# _user_slot6_plumbing_check.gd — READ-ONLY: loads Slot 6 (the user's KO-test
# save), lets SaveSystem relink the plumbing, prints every part's links, then
# hoses the kettle outlet to the sight glass's open end (as the game does) and
# checks Knock Out is allowed. Never saves.
#   Godot --headless --path . -s res://tools/_user_slot6_plumbing_check.gd
extends SceneTree

var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = 5
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	paused = false
	var hs = get_nodes_in_group("hose_system")[0]
	var parts: Array = get_nodes_in_group("connectable_parts")
	print("   %d parts loaded" % parts.size())
	for p in parts:
		var links: Array = []
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			links.append(c.part_key if c else ("TANK" if p.ports[i].get("is_occupied", false) else "-"))
		var tanks: Array = []
		for pi in hs.get_ports_for_owner(p):
			if pi.is_occupied and hs.ports.has(pi.connected_to):
				var o = hs.ports[pi.connected_to].owner_node
				if not o.has_method("connect_port"):
					tanks.append("%s.%s" % [str(o.name), str(hs.ports[pi.connected_to].valve_id)])
		print("   %-16s at %s  ports→%s  tank→%s" % [p.part_key, str(p.global_position), str(links), str(tanks)])
	var sg = null
	for p in parts:
		if p.part_key == "brew_hose":
			sg = p
	_ok(sg != null, "brew hose part found (end of the run)")
	var free_port := -1
	for i in range(sg.ports.size()):
		if not sg.ports[i]["is_occupied"] and sg.ports[i].get("connected_to_part") == null:
			free_port = i
	_ok(free_port >= 0, "the run has an open end for the kettle hose (port %d)" % free_port)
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
	sg._connect_hose_to_port(drag, free_port)
	await _frames(5)
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var fmt = bm.get_hose_connected_fermentor()
	_ok(fmt != null, "kettle → hose → brew hose → sight glass → cross → FV reaches a fermentor (FV %s)" % (str(fmt.tank_id) if fmt else "none"))
	var pr: String = bm.check_prereq(bm.BrewStep.KNOCKOUT)
	_ok(pr == "", "Knock Out allowed (prereq: '%s')" % pr)
	print("user_slot6_plumbing_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
