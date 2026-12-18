# _ko_hose_parts_check.gd — reproduces "Connect a hose from the boil kettle outlet
# to a fermentor first" when the kettle IS hosed to parts built on an FV:
#   KO-test slot → build parts on FV 4's bottom valve with the REAL builder →
#   hose from the kettle outlet to the free end → is FV 4 reachable / KO allowed?
# Doesn't save.   Godot --headless --path . -s res://tools/_ko_hose_parts_check.gd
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
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	paused = false
	var pi = root.get_node("/root/PartsInventory")
	pi.add("sight_glass_part", 4)
	pi.add("pipe_3ft", 4)
	var fv = null
	for n in get_nodes_in_group("fermentor_tanks"):
		if int(n.get("tank_id")) == 2:
			fv = n
	var fi = null
	for c in fv.get_children():
		if c.has_method("_launch_parts_builder"):
			fi = c
	var before: Array = get_nodes_in_group("connectable_parts").duplicate()
	fi._launch_parts_builder("bottom_cone")
	var b = current_scene.find_child("PartsBuilder3D", true, false)
	await _frames(6)
	var ports: Array = b._pad_ports()
	b._on_port_clicked(ports[0])
	await _frames(2)
	b._do_attach(load("res://scripts/brewing/parts_database.gd").get_part_by_key("sight_glass_part"), 0)
	await _frames(2)
	var p2: Array = b._pad_ports()
	if p2.size() > 0:
		b._on_port_clicked(p2[0])
		await _frames(2)
		b._do_attach(load("res://scripts/brewing/parts_database.gd").get_part_by_key("pipe_3ft"), 0)
	await _frames(2)
	b._on_confirm()
	await _frames(10)
	var new_parts: Array = []
	for p in get_nodes_in_group("connectable_parts"):
		if p not in before:
			new_parts.append(p)
	_ok(new_parts.size() >= 2, "builder spawned %d parts on FV 2" % new_parts.size())

	# How are they linked to the tank?
	var hs = get_nodes_in_group("hose_system")[0]
	for p in new_parts:
		var links: Array = []
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			links.append(str(c.name) if c else "-")
		var hs_owners: Array = []
		for port_info in hs.get_ports_for_owner(p):
			if port_info.is_occupied and hs.ports.has(port_info.connected_to):
				var o = hs.ports[port_info.connected_to].owner_node
				hs_owners.append("%s(%s)" % [str(o.name), o.get_class() if o else "-"])
		print("   part %s: ports→%s  hose-system→%s  attached_to=%s" % [p.part_key, str(links), str(hs_owners),
			str(p.get_meta("attached_to").name) if p.has_meta("attached_to") else "-"])

	# Hose the kettle outlet to the free end of the run
	var free_part = null
	var free_port := -1
	for p in new_parts:
		for i in range(p.ports.size()):
			if not p.ports[i]["is_occupied"]:
				free_part = p
				free_port = i
	_ok(free_part != null, "the run has a free end")
	var kettle = null
	for v in get_nodes_in_group("vessels"):
		if str(v.vessel_key) == "boil_kettle":
			kettle = v
	var drag = load("res://scripts/brewing/hose_drag.gd").new()
	drag.source_valve = kettle.get_node("OutputValve")
	drag.source_owner = kettle
	current_scene.add_child(drag)
	await process_frame
	drag._is_dragging = true          # as start_drag() leaves it
	drag.waypoints = [drag.source_valve.global_position]
	free_part._connect_hose_to_port(drag, free_port)
	await _frames(5)
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var bk_bm = bm._find_vessel_node("boil_kettle")
	var all_bk: Array = []
	for v in get_nodes_in_group("vessels"):
		if str(v.vessel_key) == "boil_kettle":
			all_bk.append("%s visible=%s" % [str(v.get_path()), str(v.is_visible_in_tree())])
	print("   boil kettles: %s" % str(all_bk))
	print("   manager uses: %s   hose from: %s" % [str(bk_bm.get_path()) if bk_bm else "none", str(kettle.get_path())])
	for h in get_nodes_in_group("ground_hoses"):
		print("   hose %s -> %s" % [str(h.get("source_owner").name) if h.get("source_owner") else "-", str(h.get("target_owner").name) if h.get("target_owner") else "-"])
	var fmt = bm.get_hose_connected_fermentor()
	_ok(fmt == fv, "kettle → hose → parts → FV 2 is reachable (got %s)" % (str(fmt.tank_id) if fmt else "none"))
	var pr: String = bm.check_prereq(bm.BrewStep.KNOCKOUT)
	_ok(pr == "", "Knock Out allowed (prereq: '%s')" % pr)
	# A hose still being dragged from the kettle → the hint says to finish attaching it
	for h in get_nodes_in_group("ground_hoses"):
		h.remove_from_group("ground_hoses")
	var d2 = load("res://scripts/brewing/hose_drag.gd").new()
	d2.source_valve = kettle.get_node("OutputValve")
	d2.source_owner = kettle
	current_scene.add_child(d2)
	await process_frame
	d2._is_dragging = true
	var pr2: String = bm._ko_hose_hint()
	_ok("Finish attaching" in pr2, "unfinished hose → hint: '%s'" % pr2)
	print("ko_hose_parts_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
