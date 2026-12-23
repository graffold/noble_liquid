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

## A real mouse click (not pressed.emit(), which works even when the game's pause has
## switched the button off).
func _click(b: Button) -> void:
	var p: Vector2 = root.get_final_transform() * (b.get_global_transform_with_canvas() * (b.size / 2))
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	Input.parse_input_event(m)
	await _frames(2)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		e.global_position = p
		Input.parse_input_event(e)
		await _frames(2)

func _find(text: String, nth: int = 0) -> Button:
	for b in root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text.begins_with(text):
			if nth == 0:
				return b
			nth -= 1
	return null

func _run() -> void:
	var gm = root.get_node("/root/GameManager")
	var ss = root.get_node("/root/SaveSystem")
	ss.active_slot = 3
	# The "Test Release" button on the slot page.
	change_scene_to_file("res://scenes/title_screen.tscn")
	await _frames(10)
	current_scene.slot_picker.open("new")
	current_scene.slot_picker._test_btn.pressed.emit()
	for i in 1200:
		await process_frame
		if get_first_node_in_group("folding_table") != null:
			break
	await _frames(15)
	_check(ss.active_slot == -1, "no save slot in use")
	_check(not paused and get_first_node_in_group("folding_table") != null and get_first_node_in_group("folding_table").find_pallet() != null, "button: straight into a release day")
	var tbl = get_first_node_in_group("folding_table")
	if tbl != null:
		tbl.open_menu()
		await _frames(3)
		var was: int = tbl.price()
		await _click(_find("+"))
		_check(tbl.price() == was + 1, "clicking + raises the price")
		was = tbl.limit()
		await _click(_find("−", 1))
		_check(tbl.limit() == was - 1, "clicking − lowers the limit")
		await _click(_find("Tour guide"))
		_check(tbl.guide() != null, "clicking picks a tour guide")
		await _click(_find("Set up the line"))
		_check(tbl.queue.editing and not paused, "clicking starts the line editor")
		var ql = tbl.queue
		for off in [Vector2(0, 200), Vector2(96, 200)]:
			ql.point_to(ql.front_spot() + off + Vector2(0, 28))
			ql.add_corner()
		var n: int = ql.corners().size()
		await _click(_find("Undo last rope"))
		_check(n == 3 and ql.corners().size() == 2, "clicking Undo takes back one rope and places none (%d → %d)" % [n, ql.corners().size()])
		await _click(_find("Undo last rope"))
		_check(ql.corners().size() == 1 and _find("Undo last rope").disabled, "again: none left, nothing to undo")
		ql.stop_editing()
		await _frames(2)
		_check(_find("Undo last rope") == null, "the button goes away when you're done")
		# Controller: the D-pad gets to every price and limit button.
		tbl.open_menu()
		await _frames(3)
		_find("−").grab_focus()
		for step in [["ui_right", "+", 0], ["ui_down", "+", 1], ["ui_left", "−", 1], ["ui_up", "−", 0]]:
			for down in [true, false]:
				var e := InputEventAction.new()
				e.action = step[0]
				e.pressed = down
				Input.parse_input_event(e)
				await _frames(1)
			_check(root.gui_get_focus_owner() == _find(step[1], step[2]), "%s reaches %s" % [step[0], step[1]])
		tbl.close_menu()
		var insp = root.get_node("/root/InspectionState")
		insp.schedule_visit(["health"], 1, 0)
		await _frames(20)
		_check(not insp.is_running(), "no inspector on a release day")
		insp.visits.clear()
		tbl.open_menu()
		await _frames(3)
		var opener := _find("Open the taproom")
		_check(opener != null, "the table's menu can open the taproom")
		if opener != null:
			await _click(opener)
			var card = root.get_node_or_null("TaproomOpenWarning")
			_check(card != null, "it asks first, like the sign")
			if card != null:
				card.queue_free()
		await _frames(3)
	root.get_node("/root/TaproomEventsState").bottle_release = {}
	# Typing it as the brewery's name works too, either way round.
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
	edit.text = "Release Test"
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
	_check(rd != null and rd.selling, "sales open with the taproom")
	if rd != null:
		for i in 400:
			await process_frame
			if rd.can_serve():
				break
		_check(rd.serve_next() > 0, "and the first bottle sells")
	print("[SHORTCUT] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
