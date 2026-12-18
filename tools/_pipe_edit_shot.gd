# _pipe_edit_shot.gd — plumbing mode edits in the REAL brewery (needs a window).
# KO-test slot (never saved): lay a header on 3 FVs, then with REAL clicks open
# the part menu on a header pipe (shot), add a valve there, a valve on FV 1's
# drop, swap FV 2's T to a Cross; shot the result.
#   Godot --path . -s res://tools/_pipe_edit_shot.gd -- out=<dir>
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

func _screen(wp: Vector2) -> Vector2:
	return root.get_canvas_transform() * wp

func _shot(name: String) -> void:
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [name, "OK" if img and img.save_png(OUT + name) == OK else "ERR"])

## Click a spot, then pick the menu line that starts with `text`.
func _menu_pick(pm, at_world: Vector2, text: String, shot: String = "") -> bool:
	await _click(_screen(at_world))
	await _frames(4)
	if not pm._menu.visible:
		print("     no menu at %s" % at_world)
		return false
	if shot != "":
		await _frames(4)
		_shot(shot)
	for i in range(pm._menu.item_count):
		if pm._menu.get_item_text(i).begins_with(text) and not pm._menu.is_item_disabled(i):
			var id: int = pm._menu.get_item_id(i)
			pm._menu.hide()
			pm._menu.id_pressed.emit(id)
			await _frames(6)
			return true
	print("     no enabled '%s' in menu" % text)
	pm._menu.hide()
	return false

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
	var inv = root.get_node("PartsInventory")
	inv.add("butterfly_valve", 3)
	inv.add("sight_glass_part", 2)
	inv.add("cross_fitting", 1)

	var R = load("res://scripts/brewing/header_router.gd")
	var fvs: Array = []
	for e in R.pickable_equipment(self):
		var v = R.default_valve(e)
		if v != null and not R.valve_in_use(v) and e.is_in_group("fermentor_tanks"):
			fvs.append(e)
	fvs = fvs.slice(0, 3)
	var plan: Dictionary = R.plan(fvs.map(func(e): return R.default_valve(e)))
	_ok(plan.get("ok", false), "header plan: %s" % plan.get("msg", ""))
	var built: Array = R.build(plan, current_scene)
	await _frames(5)

	var cam := Camera2D.new()
	current_scene.add_child(cam)
	cam.global_position = (fvs[0].global_position + fvs[2].global_position) * 0.5 + Vector2(0, 50)
	cam.zoom = Vector2(2.6, 2.6)
	cam.make_current()
	await _frames(5)
	var PM = load("res://scripts/ui/plumbing_mode.gd")
	var pm = PM.open(self, null)
	await _frames(5)

	var ts: Array = built.filter(func(p): return p.part_key == "t_fitting")
	ts.sort_custom(func(x, y): return x.global_position.x < y.global_position.x)
	var t1 = ts[0]
	var t2 = ts[1]
	var t3 = ts[2]
	var t2_pos: Vector2 = t2.global_position
	# 1) header pipe between FV2 and FV3 → Add Valve
	var spot: Vector2 = (t2.global_position + t3.global_position) * 0.5
	_ok(await _menu_pick(pm, spot, "Add Valve", "pipe_menu.png"), "real click on a header pipe → menu → Add Valve")
	# 2) FV 1's drop valve (built in, open) → Close
	var drop = t1.ports[2].get("connected_to_part")
	_ok(drop.part_key == "butterfly_valve" and drop.is_open, "FV 1's drop is an open valve")
	_ok(await _menu_pick(pm, drop.global_position, "Close"), "click FV 1's drop valve → Close")
	_ok(not drop.is_open, "FV 1's drop valve is shut")
	# 3) FV 2's T → Swap to Cross
	_ok(await _menu_pick(pm, t2.global_position + Vector2(6, 0), "Swap to Cross"), "click FV 2's T → Swap to Cross")
	await _frames(40)

	var valves := 0
	var crosses := 0
	for p in get_nodes_in_group("connectable_parts"):
		if p.is_queued_for_deletion(): continue
		if p.part_key == "butterfly_valve" and p.free_part == false: valves += 1
		if p.part_key == "cross_fitting": crosses += 1
	_ok(valves >= 1 and crosses >= 1, "a bought valve + a cross in the brewery (valves %d, crosses %d)" % [valves, crosses])
	var worst := 0.0
	for p in get_nodes_in_group("connectable_parts"):
		if p.is_queued_for_deletion(): continue
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			if c != null:
				var a: Vector2 = p.to_global(p._get_port_positions()[i])
				var b: Vector2 = c.to_global(c._get_port_positions()[p.ports[i]["connected_to_port_index"]])
				worst = maxf(worst, a.distance_to(b))
	_ok(worst < 0.5, "every link still lines up (worst %.2f px)" % worst)
	cam.make_current()
	var mv := InputEventMouseMotion.new()
	mv.position = _screen(t2_pos + Vector2(0, 2))
	Input.parse_input_event(mv)
	await _frames(10)
	_shot("pipe_edited.png")
	pm.close()
	print("RESULT: %s (%d fail)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails else 0)
