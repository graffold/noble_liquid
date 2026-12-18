# _step3_shot.gd — plumbing step 3 in the REAL brewery (needs a window).
# KO-test slot (never saved): lay a header on 3 FVs (shut butterfly valve on each
# line end), then with REAL clicks pick FV 1 + FV 2 again → ghost of a 2nd header
# (their Ts → Crosses), Enter builds it; a hose being dragged sees the line-end
# valve as a target; moving FV 3 disconnects it. Shots at each stage.
#   Godot --path . -s res://tools/_step3_shot.gd -- out=<dir>
extends SceneTree

var OUT := "user://"
var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _click(pos: Vector2) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	Input.parse_input_event(mv)
	await process_frame
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = pos
		e.global_position = pos
		Input.parse_input_event(e)
		await process_frame

func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame

func _screen(wp: Vector2) -> Vector2:
	return root.get_canvas_transform() * wp

func _shot(name: String) -> void:
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [name, "OK" if img and img.save_png(OUT + name) == OK else "ERR"])

func _live(key: String) -> Array:
	return get_nodes_in_group("connectable_parts").filter(
		func(p): return p.part_key == key and not p.is_queued_for_deletion())

func _worst_gap() -> float:
	var worst := 0.0
	for p in get_nodes_in_group("connectable_parts"):
		if p.is_queued_for_deletion(): continue
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			if c != null:
				var a: Vector2 = p.to_global(p._get_port_positions()[i])
				var b: Vector2 = c.to_global(c._get_port_positions()[p.ports[i]["connected_to_port_index"]])
				worst = maxf(worst, a.distance_to(b))
	return worst

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): OUT = a.substr(4)
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	var ms = root.get_node_or_null("MenuStack")
	if ms: ms._depth = 0
	paused = false
	# Connect takes parts out of the inventory now (11-26) — stock the shelf.
	var _inv = root.get_node("PartsInventory")
	for _k in ["t_fitting", "butterfly_valve", "elbow_90", "cross_fitting"]:
		_inv.add(_k, 20)
	_inv.add("pipe_9ft", 60)

	var R = load("res://scripts/brewing/header_router.gd")
	var fvs: Array = []
	for e in R.pickable_equipment(self):
		var v = R.default_valve(e)
		if v != null and not R.valve_in_use(v) and e.is_in_group("fermentor_tanks"):
			fvs.append(e)
	fvs = fvs.slice(0, 3)
	fvs.sort_custom(func(x, y): return x.global_position.x < y.global_position.x)
	var plan: Dictionary = R.plan(fvs.map(func(e): return R.default_valve(e)))
	_ok(plan.get("ok", false) and plan.get("end_valves", 0) == 2, "header 1: %s" % plan.get("msg", ""))
	var shut0: int = _live("butterfly_valve").filter(func(v): return not v.is_open and not v.has_meta("attached_to")).size()   # the KO save has its own
	var built1: Array = R.build(plan, current_scene)
	await _frames(6)
	var ends: Array = built1.filter(func(v): return v.part_key == "butterfly_valve" and not v.is_open and not v.has_meta("attached_to"))
	_ok(ends.size() == 2 and ends.all(func(v): return not v.is_open), "2 shut line-end valves (%d)" % ends.size())

	var cam := Camera2D.new()
	current_scene.add_child(cam)
	cam.global_position = (fvs[0].global_position + fvs[2].global_position) * 0.5 + Vector2(0, 90)
	cam.zoom = Vector2(2.2, 2.2)
	cam.make_current()
	await _frames(5)
	var PM = load("res://scripts/ui/plumbing_mode.gd")
	var pm = PM.open(self, null)
	await _frames(5)

	# Real clicks on FV 1's and FV 2's valves (they're on header 1 now).
	for i in [0, 1]:
		await _click(_screen(R.default_valve(fvs[i]).global_position))
		await _frames(3)
	_ok(pm._picked.size() == 2, "both header tanks picked (%d)" % pm._picked.size())
	_ok(pm._plan.get("ok", false) and "Cross" in str(pm._plan.get("msg", "")), "ghost: %s" % pm._plan.get("msg", ""))
	var mv := InputEventMouseMotion.new()
	mv.position = _screen(R.default_valve(fvs[0]).global_position)
	Input.parse_input_event(mv)
	await _frames(8)
	_shot("second_header_ghost.png")
	var x0: int = _live("cross_fitting").size()     # the KO save may already own one
	await _key(KEY_ENTER)
	await _frames(20)
	_ok(_live("cross_fitting").size() == x0 + 2, "Enter built it: FV 1 / FV 2 Ts are Crosses (+%d)" % (_live("cross_fitting").size() - x0))
	_ok(_live("butterfly_valve").filter(func(v): return not v.is_open and not v.has_meta("attached_to")).size() == shut0 + 4, "4 line-end valves now")
	_ok(_worst_gap() < 0.5, "every link lines up (worst %.2f px)" % _worst_gap())
	_ok(R.valve_in_use(R.default_valve(fvs[0])) and R.valve_in_use(R.default_valve(fvs[1])), "FV 1 / FV 2 still plugged in")
	await _frames(5)
	_shot("second_header_built.png")

	# A hose being dragged: standing on a line-end valve, it's the target.
	var player = get_first_node_in_group("player")
	var HD = load("res://scripts/brewing/hose_drag.gd")
	var hd = HD.new()
	current_scene.add_child(hd)
	hd._player = player
	var ev = ends[0]
	if player != null:
		player.global_position = ev.global_position
		hd._update_nearby_target()
		_ok(hd._nearby_target.get("type", "") == "part_port" and hd._nearby_target.get("node") == ev,
			"hose sees the line-end valve: %s" % hd._nearby_target.get("label", "(nothing)"))
	else:
		_ok(false, "no player to test the hose with")
	hd._player = null
	hd.queue_free()

	# Move FV 3 → it comes off the header.
	pm.close()
	await _frames(3)
	var vmm = root.get_node("VesselMoveManager")
	var fv3 = fvs[2]
	var v3 = R.default_valve(fv3)
	_ok(R.valve_in_use(v3), "FV 3 plugged in before the move")
	vmm.start_move(fv3)
	await _frames(3)
	vmm.confirm_move(fv3.global_position + Vector2(0, -40))
	await _frames(10)
	_ok(not R.valve_in_use(v3), "moving FV 3 disconnected it")
	_ok(R.join_blocker(v3) == "", "FV 3 can be reconnected")
	_ok(R.valve_in_use(R.default_valve(fvs[0])), "FV 1 untouched")
	pm = PM.open(self, null)
	cam.make_current()
	await _frames(10)
	_shot("fv3_moved.png")
	pm.close()
	print("RESULT: %s (%d fail)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails else 0)
