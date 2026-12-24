# pour_glass_pad_test.gd — on the pour screen a pad picks the glass with D-pad left / right
# (the keyboard's [G]) without tilting it, the left stick tilts, the hints say so, and the glass locks once beer is in it.
# Run:  Godot --headless --path . -s res://scripts/tests/pour_glass_pad_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[GLASSPAD] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _pad(button: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(2)

func _run() -> void:
	await process_frame
	root.get_node("/root/PadUI").using_pad = true
	var room := Node.new()
	root.add_child(room)
	current_scene = room
	var mg = load("res://scripts/taproom/pour_minigame.gd").new()
	room.add_child(mg)
	mg.start("Test Ale", Color(0.9, 0.6, 0.2), 500.0, 5, [
		{"var": "shaker_pint", "name": "Shaker Pint", "count": 4},
		{"var": "nonic_pint", "name": "Nonic Pint", "count": 0},
		{"var": "pilsner_glass", "name": "Pilsner", "count": 2},
		{"var": "tulip_glass", "name": "Tulip", "count": 3}])
	await _frames(5)
	_check(mg._instr_label.text.contains("[D-pad ◀/▶] or [X] change") and not mg._instr_label.text.contains("[G]"), "the hint shows the D-pad")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(mg._selected_glass_var() == "pilsner_glass", "right: next glass, skipping the one with none clean (%s)" % mg._selected_glass_var())
	_check(mg._instr_label.text.contains("Glass: Pilsner") and mg._title_label.text.contains("Pilsner"), "the screen names the new glass")
	await _pad(JOY_BUTTON_DPAD_LEFT)
	_check(mg._selected_glass_var() == "shaker_pint", "left: back again (%s)" % mg._selected_glass_var())
	await _pad(JOY_BUTTON_DPAD_LEFT)
	_check(mg._selected_glass_var() == "tulip_glass", "left from the first wraps to the last (%s)" % mg._selected_glass_var())
	var k := InputEventKey.new()
	k.keycode = KEY_G
	k.pressed = true
	Input.parse_input_event(k)
	await _frames(2)
	_check(mg._selected_glass_var() == "shaker_pint", "[G] still works (%s)" % mg._selected_glass_var())

	# D-pad held: the glass changes but doesn't tilt. The stick tilts and doesn't change it.
	mg._tilt_deg = 20.0
	var e := InputEventJoypadButton.new()
	e.button_index = JOY_BUTTON_DPAD_RIGHT
	e.pressed = true
	Input.parse_input_event(e)
	await _frames(15)
	_check(mg._tilt_deg == 20.0, "holding the D-pad doesn't tilt it")
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	await _pad(JOY_BUTTON_DPAD_LEFT)
	for dir in [-1.0, 1.0]:
		mg._tilt_deg = 20.0
		var held: String = mg._selected_glass_var()
		var m := InputEventJoypadMotion.new()
		m.axis = JOY_AXIS_LEFT_X
		m.axis_value = dir
		Input.parse_input_event(m)
		await _frames(15)
		_check((mg._tilt_deg - 20.0) * dir > 0.0 and mg._selected_glass_var() == held, "left stick %s tilts it (%.1f)" % ["left" if dir < 0 else "right", mg._tilt_deg])
		m = m.duplicate()
		m.axis_value = 0.0
		Input.parse_input_event(m)
		await _frames(2)

	# X: changes an empty glass, dumps one with beer in it.
	var dumps := [0]
	mg.pour_dumped.connect(func(_oz): dumps[0] += 1)
	await _pad(JOY_BUTTON_X)
	_check(mg._selected_glass_var() == "pilsner_glass" and dumps[0] == 0, "X changes an empty glass (%s)" % mg._selected_glass_var())
	mg._has_poured = true
	mg._liquid_oz = 5.0
	await _pad(JOY_BUTTON_X)
	_check(dumps[0] == 1 and not mg._has_poured, "X dumps one with beer in it")
	_check(mg._selected_glass_var() == "pilsner_glass", "and keeps the same kind of glass")
	await _pad(JOY_BUTTON_DPAD_LEFT)

	mg._has_poured = true
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(mg._selected_glass_var() == "shaker_pint" and mg._result_label.visible, "locked once beer is in it, and says so")
	_check(is_instance_valid(mg) and not mg._closed, "still on the pour screen")
	paused = false
	room.queue_free()
	await _frames(2)
	print("[GLASSPAD] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail else 0)
