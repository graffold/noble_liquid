# test_release_shortcut_smoke.gd — naming a new brewery "Test Release" sets up a release
# day you can play straight away (TestSetup._apply_release).
# Run:  Godot --headless --path . -s res://scripts/tests/test_release_shortcut_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	# Waits below count frames, so every frame is a tenth of a second of play.
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[SHORTCUT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var gm = root.get_node("/root/GameManager")
	root.get_node("/root/SaveSystem").active_slot = -1
	gm.is_new_game = true
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	var prompt = null
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			prompt = c
	_check(prompt != null, "new game asks for a name")
	if prompt == null:
		quit(1)
		return
	var edit: LineEdit = prompt.find_children("*", "LineEdit", true, false)[0]
	edit.text = "Test Release"
	edit.text_submitted.emit(edit.text)
	await _frames(10)
	_check(not paused, "straight into the game")
	var t = get_first_node_in_group("folding_table")
	var st = get_first_node_in_group("release_station")
	_check(t != null and t.find_pallet() != null, "table's out with a pallet behind it")
	_check(st != null and st.find_keg() != null, "serving station has its keg")
	_check(t.next_guide(), "someone can give tours")
	var RL = load("res://scripts/taproom/release_line.gd")
	var hits := []
	for r in RL.obstacles(self, t):
		if Rect2(t.global_position - Vector2(52, 15), Vector2(104, 30)).intersects(r):
			hits.append(r)
		if OS.get_cmdline_user_args().has("list"):
			print("OBS ", r)
	_check(hits.is_empty(), "table isn't standing in anything %s" % [hits])
	var q = t.queue
	q.start_editing()
	for off in [Vector2(0, 240), Vector2(96, 240), Vector2(96, 0)]:
		q.point_to(q.front_spot() + off + Vector2(0, 28))
		_check(q.add_corner(), "room for belts %s %s" % [off, q._why])
	q.stop_editing()
	_check(not q.blocked, "people can get in")
	_check(q.station_on_line(), "the line passes the serving station")
	_check(root.get_node("/root/DayPlan").can_open_taproom() == "", "taproom may open today")
	gm.enter_taproom()
	await _frames(5)
	var rd = get_first_node_in_group("release_day")
	_check(rd != null and rd.open_sales() == "", "sales open")
	if rd != null:
		for i in 400:
			await process_frame
			if rd.can_serve():
				break
		_check(rd.serve_next() > 0, "and the first bottle sells")
	print("[SHORTCUT] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
