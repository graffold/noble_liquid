# pour_glass_pad_test.gd — on the pour screen a pad picks the glass with D-pad up / down
# (the keyboard's [G]), the hints say so, and the glass locks once beer is in it.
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
	_check(mg._instr_label.text.contains("[D-pad ▲/▼] change") and not mg._instr_label.text.contains("[G]"), "the hint shows the D-pad")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(mg._selected_glass_var() == "pilsner_glass", "down: next glass, skipping the one with none clean (%s)" % mg._selected_glass_var())
	_check(mg._instr_label.text.contains("Glass: Pilsner") and mg._title_label.text.contains("Pilsner"), "the screen names the new glass")
	await _pad(JOY_BUTTON_DPAD_UP)
	_check(mg._selected_glass_var() == "shaker_pint", "up: back again (%s)" % mg._selected_glass_var())
	await _pad(JOY_BUTTON_DPAD_UP)
	_check(mg._selected_glass_var() == "tulip_glass", "up from the first wraps to the last (%s)" % mg._selected_glass_var())
	var k := InputEventKey.new()
	k.keycode = KEY_G
	k.pressed = true
	Input.parse_input_event(k)
	await _frames(2)
	_check(mg._selected_glass_var() == "shaker_pint", "[G] still works (%s)" % mg._selected_glass_var())

	mg._has_poured = true
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(mg._selected_glass_var() == "shaker_pint" and mg._result_label.visible, "locked once beer is in it, and says so")
	_check(is_instance_valid(mg) and not mg._closed, "still on the pour screen")
	paused = false
	room.queue_free()
	await _frames(2)
	print("[GLASSPAD] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail else 0)
