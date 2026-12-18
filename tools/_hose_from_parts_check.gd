# _hose_from_parts_check.gd — READ-ONLY on the user's Slot 6: a hose started
# FROM the parts (brew hose's open port) and attached AT the Boil/Whirl, exactly
# like the player does (walk to the kettle, the game picks the nearby target,
# press Attach). Then: is Knock Out allowed? Never saves.
#   Godot --path . -s res://tools/_hose_from_parts_check.gd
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
	var bh = null
	for p in get_nodes_in_group("connectable_parts"):
		if p.part_key == "brew_hose":
			bh = p
	var port := -1
	for i in range(bh.ports.size()):
		if not bh.ports[i]["is_occupied"] and bh.ports[i].get("connected_to_part") == null:
			port = i
	_ok(port >= 0, "brew hose part has an open end (port %d)" % port)
	var kettle = null
	for v in get_nodes_in_group("vessels"):
		if str(v.vessel_key) == "boil_kettle":
			kettle = v
	var ov = kettle.get_node_or_null("OutputValve")
	print("   kettle OutputValve: %s  port_connected=%s" % [str(ov), str(ov.port_connected) if ov else "-"])
	var player = current_scene.find_child("Player", true, false)
	player.global_position = bh.global_position + Vector2(0, 20)
	await _frames(3)
	bh.start_hose_drag_from_port(port)
	await _frames(40)   # walk-to-valve tween etc.
	var drag = null
	for c in current_scene.get_children():
		if c.get_class() == "Node2D" and c.get("_is_dragging") == true:
			drag = c
	_ok(drag != null, "hose drag started from the part")
	if drag == null:
		quit(1)
		return
	# walk to the Boil/Whirl
	player.global_position = (ov.global_position if ov else kettle.global_position) + Vector2(0, 30)
	for i in range(10):
		await process_frame
	drag._update_nearby_target()
	var t: Dictionary = drag._nearby_target
	print("   nearby target at the kettle: type=%s node=%s" % [str(t.get("type", "-")), str(t.get("node").name) if t.get("node") else "-"])
	_ok(str(t.get("type", "")) == "vessel" and t.get("node") == kettle, "Attach would connect to the Boil/Whirl")
	drag._on_action_pressed()
	await _frames(10)
	for h in get_nodes_in_group("ground_hoses"):
		print("   hose: %s (%s) → %s (%s)" % [str(h.source_owner.name), str(h.source_valve.name) if h.source_valve else "-",
			str(h.target_owner.name), str(h.target_valve.name) if h.target_valve else "-"])
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var fmt = bm.get_hose_connected_fermentor()
	_ok(fmt != null, "parts → hose → kettle reaches a fermentor (FV %s)" % (str(fmt.tank_id) if fmt else "none"))
	var pr: String = bm.check_prereq(bm.BrewStep.KNOCKOUT)
	_ok(pr == "", "Knock Out allowed (prereq: '%s')" % pr)
	print("hose_from_parts_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
