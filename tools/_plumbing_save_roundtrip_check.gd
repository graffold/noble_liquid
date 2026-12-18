# _plumbing_save_roundtrip_check.gd — parts built on FV 4 with the real builder
# survive SAVE → LOAD still connected (part↔part ids + part↔tank link saved),
# using the hidden test slot (BOT_SLOT 9) — never a player slot.
#   Godot --headless --path . -s res://tools/_plumbing_save_roundtrip_check.gd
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

func _links() -> Dictionary:
	var hs = get_nodes_in_group("hose_system")[0]
	var out := {"joins": 0, "tank": 0, "saved_ids": 0}
	for p in get_nodes_in_group("connectable_parts"):
		for i in range(p.ports.size()):
			if p.ports[i].get("connected_to_part") != null:
				out["joins"] += 1
		for pi in hs.get_ports_for_owner(p):
			if pi.is_occupied and hs.ports.has(pi.connected_to) and not hs.ports[pi.connected_to].owner_node.has_method("connect_port"):
				out["tank"] += 1
	return out

func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = 5
	ss.load_game()                         # KO-test brewery as a base (read only)
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	paused = false
	var pi = root.get_node("/root/PartsInventory")
	pi.add("sight_glass_part", 4)
	pi.add("cross_fitting", 4)
	var fv = null
	for n in get_nodes_in_group("fermentor_tanks"):
		if int(n.get("tank_id")) == 1:
			fv = n
	var fi = null
	for c in fv.get_children():
		if c.has_method("_launch_parts_builder"):
			fi = c
	fi._launch_parts_builder("bottom_cone")
	var b = current_scene.find_child("PartsBuilder3D", true, false)
	await _frames(6)
	b._on_port_clicked(b._pad_ports()[0])
	await _frames(2)
	b._do_attach(load("res://scripts/brewing/parts_database.gd").get_part_by_key("cross_fitting"), 0)
	await _frames(2)
	b._on_port_clicked(b._pad_ports()[0])
	await _frames(2)
	b._do_attach(load("res://scripts/brewing/parts_database.gd").get_part_by_key("sight_glass_part"), 0)
	await _frames(2)
	b._on_confirm()
	await _frames(10)
	for p in get_nodes_in_group("connectable_parts"):
		print("     built %s #%d at %s" % [p.part_key, p.part_id, str(p.global_position)])
	var before := _links()
	print("   before save: %s" % str(before))
	_ok(before["joins"] >= 2 and before["tank"] >= 1, "built run is connected (part joins + tank link)")
	# Saved data now carries real ids + the tank link
	var saved_ok := false
	for p in get_nodes_in_group("connectable_parts"):
		var d: Dictionary = p.get_save_data()
		for c in d["connections"]:
			if int(c["connected_part_id"]) > 0:
				saved_ok = true
	_ok(saved_ok, "save data records which part each port connects to (non-zero ids)")
	var tl := 0
	for p in get_nodes_in_group("connectable_parts"):
		tl += p.get_save_data()["tank_links"].size()
	_ok(tl >= 1, "save data records the links into the tanks (%d tank links)" % tl)

	# SAVE to the hidden test slot, then LOAD it back
	ss.active_slot = ss.BOT_SLOT
	ss.save_game()
	await _frames(3)
	ss.load_game()
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	var after := _links()
	print("   after load:  %s" % str(after))
	for p in get_nodes_in_group("connectable_parts"):
		var ls: Array = []
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			ls.append("%s#%d" % [c.part_key, c.part_id] if c else "-")
		print("     %s #%d at %s → %s" % [p.part_key, p.part_id, str(p.global_position), str(ls)])
	_ok(after["joins"] == before["joins"] and after["tank"] == before["tank"], "after save → load the run is still connected")
	ss.delete_save(ss.BOT_SLOT)
	print("plumbing_save_roundtrip_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
