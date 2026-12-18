# _ko_cross_root_check.gd — the user's layout: a CROSS hung by its branch
# (port 2, the builder's default for T/cross) on FV 2's bottom cone, a sight
# glass on cross port 0, and the kettle hose on the sight glass's free end.
# Is the FV reachable / KO allowed? KO-test slot, never saves.
#   Godot --path . -s res://tools/_ko_cross_root_check.gd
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
	pi.add("cross_fitting", 2)
	var PDB = load("res://scripts/brewing/parts_database.gd")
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
	b._on_port_clicked(b._pad_ports()[0])
	await _frames(2)
	b._do_attach(PDB.get_part_by_key("cross_fitting"), 2)   # hung by its branch
	await _frames(2)
	var p0 = null
	for pp in b._pad_ports():
		if pp.port_index == 0:
			p0 = pp
	_ok(p0 != null, "cross port 0 ring is offered")
	if p0 == null:
		quit(1)
		return
	b._on_port_clicked(p0)
	await _frames(2)
	b._do_attach(PDB.get_part_by_key("sight_glass_part"), 0)
	await _frames(2)
	b._on_confirm()
	await _frames(10)
	var cross = null
	var glass = null
	for p in get_nodes_in_group("connectable_parts"):
		if p in before:
			continue
		if p.part_key == "cross_fitting":
			cross = p
		elif p.part_key == "sight_glass_part":
			glass = p
	_ok(cross != null and glass != null, "builder spawned the cross + sight glass")
	if cross == null or glass == null:
		quit(1)
		return
	var hs = get_nodes_in_group("hose_system")[0]
	for p in [cross, glass]:
		var links: Array = []
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			links.append("%d:%s%s" % [i, str(c.name) if c else "-", "(occ)" if p.ports[i]["is_occupied"] else ""])
		var tank_links: Array = []
		for port_info in hs.get_ports_for_owner(p):
			if port_info.is_occupied and hs.ports.has(port_info.connected_to):
				var o = hs.ports[port_info.connected_to].owner_node
				tank_links.append("%s→%s" % [port_info.valve_id, str(o.name)])
		print("   %s: %s  hose-system %s" % [p.part_key, str(links), str(tank_links)])
	_ok(cross.ports[0].get("connected_to_part") == glass, "sight glass is linked on cross port 0")
	var tank_port := ""
	for port_info in hs.get_ports_for_owner(cross):
		if port_info.is_occupied:
			tank_port = port_info.valve_id
	_ok(tank_port == "port_2", "the tank link is on the cross's branch (got '%s')" % tank_port)

	var free_port := -1
	for i in range(glass.ports.size()):
		if not glass.ports[i]["is_occupied"]:
			free_port = i
	_ok(free_port >= 0, "sight glass has a free end")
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
	glass._connect_hose_to_port(drag, free_port)
	await _frames(5)
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var fmt = bm.get_hose_connected_fermentor()
	_ok(fmt == fv, "kettle → hose → glass → cross → FV 2 reachable (got %s)" % (str(fmt.tank_id) if fmt else "none"))
	var pr: String = bm.check_prereq(bm.BrewStep.KNOCKOUT)
	_ok(pr == "", "Knock Out allowed (prereq: '%s')" % pr)
	print("ko_cross_root_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
