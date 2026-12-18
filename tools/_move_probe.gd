# tools/_move_probe.gd — why won't fixtures put down? Samples every spot in the room for
# each movable fixture and prints how many are valid + the top reject reasons, closed
# and turned. Then a REAL mouse click through VesselMoveManager._input.
#   godot --path . res://tools/_move_probe.tscn
extends Node

const SLOT := 4

func _probe(vmm, n: Node2D, tag: String) -> void:
	n.add_to_group("movable_fixtures")
	var start: Vector2 = n.global_position
	vmm.start_move(n, vmm.ROOM_BOUNDS)
	if not vmm.is_moving:
		print("[probe] ", tag, " ", n.name, " START FAILED")
		return
	var ok := 0
	var tot := 0
	var reasons: Dictionary = {}
	var y := 40.0
	while y < 1190.0:
		var x := 40.0
		while x < 2000.0:
			tot += 1
			if vmm._is_placement_valid(Vector2(x, y)):
				ok += 1
			else:
				var r: String = str(vmm._reject_reason)
				var key := r.substr(0, r.find(" ", 12) if r.find(" ", 12) > 0 else r.length())
				if r.begins_with("overlaps"):
					key = r.substr(0, r.find("(") if r.find("(") > 0 else r.length())
				reasons[key] = int(reasons.get(key, 0)) + 1
			x += 40.0
		y += 40.0
	var top: Array = reasons.keys()
	top.sort_custom(func(a, b): return reasons[a] > reasons[b])
	var near_ok := []
	for d in [Vector2(40, 0), Vector2(-40, 0), Vector2(0, 40), Vector2(0, -40)]:
		near_ok.append(vmm._is_placement_valid(start + d))
	print("[probe] %s %-18s at %s valid %d/%d  next-to-start %s  here=%s" % [tag, n.name, str(start), ok, tot, str(near_ok),
		str(vmm._is_placement_valid(start)) + " " + str(vmm._reject_reason)])
	for k in top.slice(0, 5):
		print("[probe]      ", reasons[k], "  ", k)
	vmm.cancel_move()

func _ready() -> void:
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	var vmm = get_node("/root/VesselMoveManager")
	var fm = get_node("/root/FixtureMover")
	var names: Array = fm.FIXTURE_NAMES
	for nm in names:
		var n = main.find_child(nm, true, false)
		if n is Node2D:
			_probe(vmm, n, "closed")
	var tv = get_node("/root/TaproomView")
	tv.set_turned(true, false)
	for i in range(10):
		await tree.process_frame
	for nm in ["GlassStorage", "Dishwasher"]:
		var n = main.find_child(nm, true, false)
		if n is Node2D:
			_probe(vmm, n, "turned")
	# real click: sink to a spot that tests valid
	var dw := main.find_child("Dishwasher", true, false) as Node2D
	vmm.start_move(dw, vmm.ROOM_BOUNDS)
	var tgt := Vector2.ZERO
	var y := 60.0
	while y < 1190.0 and tgt == Vector2.ZERO:
		var x := 1200.0
		while x < 2000.0:
			if vmm._is_placement_valid(Vector2(x, y)) and Vector2(x, y).distance_to(dw.global_position) > 100.0:
				tgt = Vector2(x, y)
				break
			x += 20.0
		y += 20.0
	var ct: Transform2D = main.get_viewport().get_canvas_transform()
	var scr: Vector2 = ct * tgt
	var mv := InputEventMouseMotion.new(); mv.position = scr
	vmm._input(mv)
	Input.parse_input_event(mv)
	for i in range(3):
		await tree.process_frame
	var ev := InputEventJoypadButton.new(); ev.button_index = JOY_BUTTON_A; ev.pressed = true
	Input.parse_input_event(ev)
	for i in range(6):
		await tree.process_frame
	var gcn = vmm._ghost_root
	print("[probe] catcher=", tree.root.get_node_or_null("MoveInputCatcher"), " ghost=", gcn.global_position if gcn else null, " act=", ev.is_action_pressed("interact"), " valid=", vmm._is_placement_valid(gcn.global_position) if gcn else null, " ", vmm._reject_reason)
	if vmm.is_moving:
		vmm._input(ev)
		print("[probe] direct _input -> moving=", vmm.is_moving)
	print("[probe] PAD-A target ", tgt, " moving=", vmm.is_moving, " sink now ", dw.global_position)
	if vmm.is_moving:
		vmm.cancel_move()
	tree.quit()
