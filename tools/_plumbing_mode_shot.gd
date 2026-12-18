# _plumbing_mode_shot.gd — floor plumbing mode in the REAL brewery (needs a window
# for the toon art). Loads the KO-test slot (never saves), opens plumbing mode,
# picks free tanks with REAL mouse clicks, shots the ghost, clicks Connect, shots
# the built header.
#   Godot --path . -s res://tools/_plumbing_mode_shot.gd -- out=<dir>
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

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): OUT = a.substr(4)
	root.size = Vector2i(1600, 900)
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

	# Free fermentors / brites (nothing on their main valve yet)
	var R = load("res://scripts/brewing/header_router.gd")
	var free_eq: Array = []
	for e in R.pickable_equipment(self):
		var v = R.default_valve(e)
		if v != null and not R.valve_in_use(v) and (e.is_in_group("fermentor_tanks") or e.is_in_group("bright_tanks")):
			free_eq.append(e)
	print("free tanks: ", free_eq.map(func(e): return "%s@%s" % [R.display_name(e), e.global_position]))
	_ok(free_eq.size() >= 3, "at least 3 free tanks in the KO-test brewery (%d)" % free_eq.size())
	if free_eq.size() < 2:
		quit(1); return
	var pick: Array = free_eq.slice(0, mini(4, free_eq.size()))

	# Frame the camera on them
	var bb := Rect2(pick[0].global_position, Vector2.ZERO)
	for e in pick:
		bb = bb.expand(e.global_position)
	bb = bb.grow(140)
	var cam := Camera2D.new()
	current_scene.add_child(cam)
	cam.global_position = bb.get_center()
	var z: float = minf(1600.0 / bb.size.x, 900.0 / bb.size.y)
	cam.zoom = Vector2(clampf(z, 0.4, 2.0), clampf(z, 0.4, 2.0))
	cam.make_current()
	await _frames(5)

	var PM = load("res://scripts/ui/plumbing_mode.gd")
	var pm = PM.open(self, null)
	await _frames(5)
	for e in pick:
		# click the tank BODY (not the valve) — mode picks its main valve
		await _click(_screen(e.global_position))
		await _frames(2)
	_ok(pm._picked.size() == pick.size(), "real clicks picked %d tanks (got %d)" % [pick.size(), pm._picked.size()])
	_ok(pm._plan.get("ok", false), "ghost plan ok: %s" % pm._plan.get("msg", ""))
	await _frames(10)
	_shot("plumbing_ghost.png")

	var before: int = get_nodes_in_group("connectable_parts").size()
	await _click(pm._connect_btn.get_global_rect().get_center())
	await _frames(60)        # wiring + toon bakes
	var after: int = get_nodes_in_group("connectable_parts").size()
	_ok(after > before, "Connect built parts (%d → %d)" % [before, after])
	var linked := 0
	for e in pick:
		if R.valve_in_use(R.default_valve(e)):
			linked += 1
	_ok(linked == pick.size(), "every picked tank's valve now plumbed (%d/%d)" % [linked, pick.size()])
	cam.make_current()
	cam.zoom *= 1.6
	cam.global_position = bb.get_center() + Vector2(0, -40)
	await _frames(30)
	_shot("plumbing_built.png")
	pm.close()
	print("RESULT: %s (%d fail)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails else 0)
