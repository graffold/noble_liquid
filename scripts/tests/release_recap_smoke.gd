# release_recap_smoke.gd — bottle release step 5: the recap card, the hype it earns, a
# no-show, last time's layout, and that it all saves.
# Run:  Godot --headless --path . -s res://scripts/tests/release_recap_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	# Waits below count frames, so every frame is a tenth of a second of play.
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[RECAP] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	seed(5)
	var gm = root.get_node("/root/GameManager")
	var tes = root.get_node("/root/TaproomEventsState")
	var tm = root.get_node("/root/TimeManager")
	var ms = root.get_node("/root/MenuStack")
	root.get_node("/root/SaveSystem").active_slot = -1
	var H = load("res://scripts/taproom/release_hype.gd")

	# ── The rules ──
	_check(is_equal_approx(H.crowd_mult(25.0), 1.0) and H.crowd_mult(100.0) > 1.7 and H.crowd_mult(0.0) < 0.8, "hype 25 = usual crowd, more brings more")
	_check(H.crowd_mult(25.0, 50.0) > 1.1, "social media hype helps")
	var good := {"buyers": 24, "sold": 48, "sold_out": true, "liked": 20, "wait_sum": 480.0, "quality": 80.0}
	var bad := {"buyers": 5, "sold": 9, "missed": 9, "gave_up": 12, "wait_sum": 500.0, "quality": 40.0, "wrong_style": true}
	var cans: Dictionary = good.duplicate()
	cans["cans"] = true
	var g: int = H.total(H.judge(good))
	var c: int = H.total(H.judge(cans))
	_check(g > 15 and g < 30 and H.total(H.judge(bad)) == H.WORST, "good release %+d, bad one %+d" % [g, H.total(H.judge(bad))])
	_check(c > 0 and c < g, "cans earn less (%+d)" % c)
	_check(H.judge({}).is_empty(), "nobody came: nothing said")
	_check(H.drift(60.0) < 60.0 and H.drift(10.0) > 10.0 and H.drift(25.0) == 25.0, "drifts back to ordinary")

	# ── A real release, start to recap ──
	gm.is_new_game = true
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	for n in current_scene.get_children():
		if n is CanvasLayer and n.get_script() and String(n.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			var e: LineEdit = n.find_children("*", "LineEdit", true, false)[0]
			e.text = "Test Release"
			e.text_submitted.emit(e.text)
	await _frames(10)
	var t = get_first_node_in_group("folding_table")
	var q = t.queue
	_check(not q.has_layout(), "no layout to reuse yet")
	q.start_editing()
	for off in [Vector2(0, 240), Vector2(96, 240), Vector2(96, 0)]:
		q.point_to(q.front_spot() + off + Vector2(0, 28))
		q.add_corner()
	q.stop_editing()
	var belts: PackedVector2Array = q.corners()
	t.next_guide()
	gm.enter_taproom()
	await _frames(5)
	var rd = get_first_node_in_group("release_day")
	_check(rd.selling, "sales open with the taproom")
	rd.pace = 0.5
	var far = current_scene.find_child("TestReleaseB", true, false)
	for i in 3000:
		await process_frame
		if not rd.selling:
			break
		if rd._pallet_live() == false and far != null and is_instance_valid(far) and not t.in_reach(far):
			for p in get_nodes_in_group("pallets"):
				if p.name == "TestReleaseA":
					p.global_position = Vector2(-3000, -3000)
			far.global_position = t.global_position + Vector2(0, -110)
		if rd.case_behind():
			rd.put_out_case()        # (only takes one once there's room)
	var st: Dictionary = tes.last_release
	_check(not rd.selling and int(st.get("sold", 0)) > 10, "release over: %s" % st)
	_check(int(st["sold"]) == int(tes.bottle_release["sold"]) and bool(tes.bottle_release["done"]), "record kept")
	_check(float(st["wait_sum"]) > 0.0 and int(st.get("liked", 0)) > 0 and not H.best_part(st).is_empty(), "average wait %s, best part %s" % [H.clock(H.average_wait(st)), H.best_part(st)])
	_check(is_equal_approx(tes.release_hype, clampf(25.0 + H.total(st["reasons"]), 0.0, 100.0)), "hype moved by exactly the reasons shown (→ %.0f)" % tes.release_hype)
	_check(current_scene.get_node_or_null("ReleaseRecap") == null, "a beat before the card")
	await _frames(25)
	var card = current_scene.get_node_or_null("ReleaseRecap")
	_check(card != null and paused and ms.is_open(), "recap card up, game paused")
	if card != null:
		var panel = card.find_children("*", "PanelContainer", true, false)[0]
		_check(root.get_visible_rect().encloses(panel.get_global_rect()), "it fits the screen %s" % panel.get_global_rect())
		var esc := InputEventAction.new()
		esc.action = "ui_cancel"
		esc.pressed = true
		Input.parse_input_event(esc)
		await _frames(4)
	_check(current_scene.get_node_or_null("ReleaseRecap") == null and not paused, "Esc closes it and play goes on")

	# The longest card there can be.
	var full: Dictionary = good.duplicate()
	full.merge({"missed": 9, "gave_up": 12, "too_dear": 9, "wrong_style": true, "to_taproom": 3, "line_pints": 9, "liked_tour": 9})
	full["reasons"] = H.judge(full)
	card = load("res://scripts/taproom/release_recap.gd").open(current_scene, full)
	await _frames(4)
	var tall: Rect2 = card.find_children("*", "PanelContainer", true, false)[0].get_global_rect()
	_check(root.get_visible_rect().encloses(tall), "the longest card fits too (%d reasons, %s)" % [full["reasons"].size(), tall])
	card.close()
	await _frames(3)

	# ── Saves ──
	var hype: float = tes.release_hype
	var data = JSON.parse_string(JSON.stringify(tes.get_save_data()))
	tes.release_hype = 0.0
	tes.load_save_data(data)
	_check(is_equal_approx(tes.release_hype, hype) and int(tes.last_release["sold"]) == int(st["sold"]) and tes.release_layout.size() == 3, "hype, recap and layout survive a save")
	tes.load_save_data({})
	_check(tes.release_hype == 25.0 and tes.last_release.is_empty(), "older saves start at ordinary hype")
	tes.load_save_data(data)

	# ── Next release: layout back, turned and moved ──
	gm.leave_taproom()
	await _frames(3)
	for p in get_nodes_in_group("pallets"):
		if p.name.begins_with("TestRelease"):
			p.global_position = Vector2(-3000, -3000)
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count() + 7}
	await _frames(5)
	_check(not q.has_belts() and q.has_layout(), "new booking: bare floor, layout remembered")
	_check(q.use_layout() and q.corners() == belts, "same line goes straight back up")
	t.set_facing("east")
	await _frames(3)
	q.use_layout()
	_check(q.corners().size() > 1 and is_equal_approx(q.corners()[1].y, q.corners()[0].y) and q.corners()[1].x > q.corners()[0].x, "turned table: the line turns with it")
	t.set_facing("south")
	t.global_position = Vector2(640, 700)
	await _frames(3)
	_check(not q.use_layout(), "no room: it says so instead of laying belts through things")

	# ── Booked it, never opened ──
	tes.release_hype = 50.0
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count() - 1}
	tes._drop_past_events()
	_check(tes.bottle_release.is_empty() and tes.release_hype < 36.0, "a no-show costs hype (%.1f)" % tes.release_hype)
	tes.release_hype = 50.0
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count() - 1, "done": true}
	tes._drop_past_events()
	_check(tes.release_hype > 49.0, "one you ran doesn't")
	print("[RECAP] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
