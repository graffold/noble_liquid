# cave_map_pad_smoke.gd — the cave's cube map + controller (user 11-26).
# Checks: the spring / old pipe / back exit are NOT on the map before the
# spring is found, and ARE after; the right stick turns the small corner map
# (and PadUI's pointer leaves it alone in the cave); tap B goes down a floor,
# hold B goes up;
# the status hints say B and right stick on a pad.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_map_pad_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CAVEMAPPAD] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _axis(axis: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = v
	Input.parse_input_event(e)

func _pad(b: int, down: bool = true) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = down
	Input.parse_input_event(e)

func _markers(cmap) -> Array:
	var out: Array = []
	for m in cmap.get("_spring_visuals"):
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			out.append(m)
	return out

func _run() -> void:
	var cs = root.get_node("/root/CaveState")
	var lr = root.get_node("/root/LessonRunner")
	var pu = root.get_node("/root/PadUI")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242})
	change_scene_to_file("res://scenes/cave.tscn")
	await _frames(30)
	var cave = get_first_node_in_group("pad_right_stick_camera")
	_check(cave != null, "the cave controller is up")
	if cave == null:
		quit(1); return
	var cmap = cave.get("_cave_map")
	_check(cmap != null, "the cave has its cube map")
	if cmap == null:
		quit(1); return

	# ── map markers ─────────────────────────────────────────────────────────
	var pre: Array = _markers(cmap).map(func(m): return String(m.get_meta("marker", "")))
	_check(pre == ["spring"], "before it is found: ONLY the spring shows on the map (no pipe, no exit) — %s" % [pre])
	var lbl0: Label = cave.get("_status_label")
	cave.call("_update_status_label")
	_check(lbl0.text.contains("Spring (blue on map): Col %d, Depth %d" % [cs.SPRING_CELL.x, cs.SPRING_CELL.z]), "status text says where the spring is")
	cs.discover_spring()
	await _frames(3)
	var ms_list := _markers(cmap)
	var names: Array = ms_list.map(func(m): return String(m.get_meta("marker", "")))
	_check(names.has("spring"), "the spring shows on the map once found")
	_check(names.has("back_exit"), "the back exit shows on the map once found")
	_check(ms_list.size() == 2 + cs.spring_pipe_route().size() - 1, "the old pipe is drawn cell by cell (%d pieces)" % ms_list.size())
	var sp = ms_list.filter(func(m): return String(m.get_meta("marker", "")) == "spring")[0]
	_check(sp.position.is_equal_approx(cmap._normalized(cs.SPRING_CELL, cs)), "the spring marker sits at the spring cell")

	# ── right stick turns the corner map ────────────────────────────────────
	_check(cave.is_in_group("pad_right_stick_camera"), "the cave claims the right stick")
	_check(not pu._cursor_enabled(), "PadUI's pointer stays off the right stick in the cave")
	var yaw0: float = cmap.get("_cam_yaw")
	var pitch0: float = cmap.get("_cam_pitch")
	_axis(JOY_AXIS_RIGHT_X, 1.0); _axis(JOY_AXIS_RIGHT_Y, -1.0)
	await _frames(20)
	_axis(JOY_AXIS_RIGHT_X, 0.0); _axis(JOY_AXIS_RIGHT_Y, 0.0)
	await _frames(2)
	var yaw1: float = cmap.get("_cam_yaw")
	var pitch1: float = cmap.get("_cam_pitch")
	_check(yaw1 < yaw0 - 5.0, "right stick swings the map round (yaw %.1f → %.1f)" % [yaw0, yaw1])
	_check(pitch1 > pitch0 + 3.0, "right stick tilts the map (pitch %.1f → %.1f)" % [pitch0, pitch1])
	await _frames(10)
	_check(is_equal_approx(float(cmap.get("_cam_yaw")), yaw1), "map holds still when the stick is let go")

	# ── RT zooms in, LT zooms out ───────────────────────────────────────────
	var d0: float = cmap.get("_cam_distance")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0); await _frames(15); _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0); await _frames(2)
	var d1: float = cmap.get("_cam_distance")
	_check(d1 < d0 - 0.05, "RT zooms the map in (%.2f → %.2f)" % [d0, d1])
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0); await _frames(30); _axis(JOY_AXIS_TRIGGER_LEFT, 0.0); await _frames(2)
	var d2: float = cmap.get("_cam_distance")
	_check(d2 > d1 + 0.05, "LT zooms the map out (%.2f → %.2f)" % [d1, d2])
	var lb_use := false
	var l3_place := false
	for ev in InputMap.action_get_events("use_air_keg"):
		lb_use = lb_use or (ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_LEFT_SHOULDER)
	for ev in InputMap.action_get_events("place_air_keg"):
		l3_place = l3_place or (ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_LEFT_STICK)
	_check(lb_use and l3_place, "air kegs moved to LB (crack) / L3 (place)")
	var l3_switch := false
	for ev in InputMap.action_get_events("switch_view"):
		l3_switch = l3_switch or (ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_LEFT_STICK)
	_check(not l3_switch, "L3 no longer also switches view")

	# -- tap B = down a floor, hold B = up --------------------------------------
	# out in the middle of the floor (right under the mouth the floor below is solid mountain)
	var here := Vector3i(cs.F1X + 20, cs.ENTRY_ROW, cs.F1Z + 16)
	for dx in 10:
		if cs.in_floor(here + Vector3i(dx, 1, 0)):
			here += Vector3i(dx, 0, 0)
			break
	cs.force_hollow(here)
	cs.force_hollow(here + Vector3i(0, 1, 0))   # an open shaft below
	var pl = current_scene.find_child("Player", true, false)
	pl.global_position = cave.uv_to_world_center(cave._uv_of(here))
	await _frames(3)
	var f0: int = cave.current_floor()
	_pad(JOY_BUTTON_B); await _frames(2); _pad(JOY_BUTTON_B, false)
	await _wait_transition(cave)
	_check(cave.current_floor() == f0 + 1, "tapping B climbs DOWN the shaft (floor %d -> %d)" % [f0, cave.current_floor()])
	_pad(JOY_BUTTON_B)
	await create_timer(0.7).timeout   # held past PAD_HOLD_UP_SEC (real time)
	_pad(JOY_BUTTON_B, false)
	await _wait_transition(cave)
	_check(cave.current_floor() == f0, "holding B climbs back UP (floor %d)" % cave.current_floor())

	# ── pad hints ───────────────────────────────────────────────────────────
	var lbl: Label = cave.get("_status_label")
	var pads: Dictionary = lbl.get_meta("pad_prompts", {})
	var pad_text: String = pu.pad_prompt(lbl.text, pads)
	_check(pad_text.contains("B: down · hold B: up"), "pad hint says tap B = down, hold B = up")
	_check(pad_text.contains("right stick turns it"), "pad hint says the right stick turns the map")
	_check(lbl.text.contains("Q: down · Z: up") and lbl.text.contains("Tab: map"), "keyboard hints say Q down, Z up, Tab map")

	print("[CAVEMAPPAD] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)

func _wait_transition(cave) -> void:
	await create_timer(0.1).timeout   # let the press land + the fade start
	var t := 0
	while bool(cave.get("_view_transitioning")) and t < 400:
		await create_timer(0.02).timeout
		t += 1
	await _frames(2)
