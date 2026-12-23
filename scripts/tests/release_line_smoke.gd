# release_line_smoke.gd — belt barriers for the bottle release line: laying corners
# by pointing, what's refused, undo, saving, guests following the belts round the
# corners, the "waiting outside" overflow, a blocked entrance, and moving the table.
# Run:  Godot --headless --path . -s res://scripts/tests/release_line_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	# Waits below count frames, so every frame is a tenth of a second of play.
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[LINE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

## Point at the floor `off` from the line's front spot, and click.
func _click(q, off: Vector2) -> bool:
	q.point_to(q.front_spot() + off + Vector2(0, 28))
	return q.add_corner()

func _run() -> void:
	var gm = root.get_node("/root/GameManager")
	var tes = root.get_node("/root/TaproomEventsState")
	var tm = root.get_node("/root/TimeManager")
	var vmm = root.get_node("/root/VesselMoveManager")
	root.get_node("/root/SaveSystem").active_slot = -1
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			root.get_node("/root/MenuStack").pop()
	paused = false
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count()}
	tes.events_changed.emit()
	await _frames(3)
	var t = get_first_node_in_group("folding_table")
	# Open floor for the test: everything loose out of the way.
	for g in ["pallets", "packaging_lines", "fermentor_tanks", "bright_tanks", "filters", "swing_panels"]:
		for n in get_nodes_in_group(g):
			if n is Node2D:
				n.global_position = Vector2(-5000, -5000)
	for i in 4:
		await physics_frame
	t.global_position = Vector2(600, 500)
	await _frames(2)
	var q = t.queue
	var plain: int = q.capacity()
	_check(not q.has_belts() and plain > 3, "no belts: the line trails to the door (%d fit)" % plain)
	_check(q.point_at(0.0).distance_to(q.front_spot()) < 1.0 and q.point_at(q.total()).distance_to(q.door()) < 1.0, "path runs table → door")

	# ── Laying belts ──
	q.start_editing()
	_check(not _click(q, Vector2(0, 20)), "too short is refused")
	_check(_click(q, Vector2(6, 150)), "first run, snapped straight")
	_check(q.corners()[1] == q.front_spot() + Vector2(0, 144), "corner snapped to the grid (%s)" % (q.corners()[1] - q.front_spot()))
	_check(_click(q, Vector2(0, 240)) and q.corners().size() == 2, "carrying straight on stretches the run")
	_check(not _click(q, Vector2(0, 100)), "can't double back")
	_check(_click(q, Vector2(48, 240)), "turn")
	_check(_click(q, Vector2(48, 0)), "back up beside it, sharing a belt")
	_check(not _click(q, Vector2(-60, 0)), "can't cross the line")
	_check(_click(q, Vector2(96, 0)) and _click(q, Vector2(96, 240)), "third row")
	_check(not _click(q, Vector2(96, 900)), "can't go through the wall")
	var n: int = q.corners().size()
	# Real mouse buttons through the input path: right-click takes a corner back.
	var rc := InputEventMouseButton.new()
	rc.button_index = MOUSE_BUTTON_RIGHT
	rc.pressed = true
	Input.parse_input_event(rc)
	await _frames(3)
	_check(q.corners().size() == n - 1, "right-click undoes the last corner")
	_check(_click(q, Vector2(96, 240)), "and it goes back")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	await _frames(3)
	_check(not q.editing and not paused, "Esc finishes (and doesn't open the pause menu)")
	_check(q.capacity() > plain, "belts fit more people (%d → %d)" % [plain, q.capacity()])
	_check(not q.blocked, "way in is clear")

	# ── Save round trip ──
	var before: PackedVector2Array = q.corners()
	tes.load_save_data(JSON.parse_string(JSON.stringify(tes.get_save_data())))
	await _frames(2)
	_check(q.corners() == before and q.has_belts(), "belts survive a save")

	# ── Guests follow the belts ──
	var p = load("res://scripts/logistics/pallet.gd").new()
	p.name = "LinePallet"
	p.position = Vector2(600, 390)
	current_scene.get_node("World/Brewery").add_child(p)
	p.load_cargo("bottle_cases_full", 40)
	p.set_meta("packaged_beer_data", {"recipe_name": "Test Stout", "target_style": "stout", "total_score": 60.0})
	gm.current_state = gm.GameState.PLAYING
	gm.enter_taproom()
	await _frames(5)
	var rd = get_first_node_in_group("release_day")
	if rd != null:
		rd.finished.disconnect(current_scene._show_release_recap)     # no recap card in the way
	t.set_price(1)     # nobody walks off over the price
	_check(rd.selling, "sales open with the taproom")
	rd.pace = 1000.0
	for g in rd.line:                 # (start the count from an empty line)
		g.queue_free()
	rd.line.clear()
	rd._arrivals.clear()
	for i in q.capacity() + 6:
		rd._arrivals.append(i * 0.6)
	var off_path := 0
	var seen_turn := false
	for i in 1200:
		await process_frame
		for g in rd.line:
			var best := INF
			for k in range(1, q._pts.size()):
				best = minf(best, Geometry2D.get_closest_point_to_segment(g.global_position, q._pts[k - 1], q._pts[k]).distance_to(g.global_position))
			if best > 1.0 and g._detour.is_empty():     # (stepping round a delivery is fine)
				off_path += 1
			if g.global_position.distance_to(before[2]) < 12.0:
				seen_turn = true
		if rd.line.size() == rd.room_in_line() and rd.line.all(func(g): return g.at_spot()):
			break
	await _frames(60)     # let the last few turn up outside
	_check(rd.line.size() == rd.room_in_line(), "line fills up (%d people)" % rd.line.size())
	_check(off_path == 0 and seen_turn, "everybody stayed on the path, round the corners")
	_check(rd.outside() == 6 and rd._outside_lbl.visible, "the rest wait outside (%d)" % rd.outside())
	var gap_ok := true
	for i in range(1, rd.line.size()):
		gap_ok = gap_ok and is_equal_approx(rd.line[i].line_d - rd.line[i - 1].line_d, 46.0)
	_check(gap_ok, "evenly spaced")
	var g0 = rd.line[1]
	rd.line[0].wants = 1
	rd.serve_next()
	_check(rd.line[0] == g0, "serving moves everyone up")
	await _frames(20)
	_check(g0.at_spot() and rd.outside() == 5, "next one steps up and someone comes in from outside")
	rd.close_sales()
	_check(int(tes.bottle_release["missed"]) >= rd.room_in_line(), "people outside count as missed (%d)" % int(tes.bottle_release["missed"]))
	await _frames(300)
	_check(get_nodes_in_group("release_guests").is_empty(), "everyone found the way out")
	gm.leave_taproom()
	await _frames(3)

	# ── Test walk ──
	t.test_walk()
	var walked := false
	for i in 600:
		await process_frame
		var tw = get_first_node_in_group("release_test_walk")
		if tw != null and tw.global_position.distance_to(q.front_spot()) < 12.0:
			walked = true
		if tw == null and walked:
			break
	_check(walked and get_first_node_in_group("release_test_walk") == null, "test walk reaches the table and goes home")

	# ── Boxed in ──
	q.clear_belts()
	q.start_editing()
	for off in [Vector2(0, 240), Vector2(240, 240), Vector2(240, 0), Vector2(48, 0), Vector2(48, 120), Vector2(144, 120)]:
		_check(_click(q, off), "spiral corner %s" % off)
	q.stop_editing()
	_check(q.blocked, "a line that ends inside its own belts is flagged")

	# ── Moving the table takes the belts down ──
	t.global_position += Vector2(80, 0)
	vmm.vessel_moved.emit(t)
	_check(not q.has_belts() and not tes.bottle_release.has("belts"), "moving the table takes the belts down")

	print("[LINE] %s" % ("PASS" if fail == 0 else "FAIL — %d problem(s)" % fail))
	quit(1 if fail else 0)
