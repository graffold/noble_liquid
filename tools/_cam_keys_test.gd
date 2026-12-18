# Chase-view stepping check (windowed): Godot --path . -s res://tools/_cam_keys_test.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/c4f36b05-29cc-4bf4-a0d1-a4fe7de536ce/scratchpad/cam/"
var _s = null

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n:
		await process_frame

func _key(k: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = k; e.pressed = true
	Input.parse_input_event(e)
	await _wait(2)
	e = e.duplicate(); e.pressed = false
	Input.parse_input_event(e)
	await _wait(2)

func _pad(b: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b; e.pressed = true
	Input.parse_input_event(e)
	await _wait(2)
	e = e.duplicate(); e.pressed = false
	Input.parse_input_event(e)
	await _wait(2)

func _shot(name: String) -> void:
	await _wait(90)
	root.get_texture().get_image().save_png(OUT + name + ".png")
	var v = _s._van
	print("[keys] %s view=%d vehicle=%d dist=%.2f h=%.2f" % [name, v.cam_view, _s._vehicle_index, v.cam_dist, v.cam_height])

func _run() -> void:
	await _wait(5)
	_s._on_pack_cancelled()
	_s._pack_view.queue_free()
	await _wait(30)
	await _shot("K0_default")
	await _key(KEY_MINUS); await _key(KEY_MINUS)
	await _shot("K1_minus_x2")
	await _pad(JOY_BUTTON_DPAD_UP); await _pad(JOY_BUTTON_DPAD_UP); await _pad(JOY_BUTTON_DPAD_UP); await _pad(JOY_BUTTON_DPAD_UP)
	await _shot("K2_dpad_up_x4")
	await _key(KEY_EQUAL)
	await _shot("K3_equal_clamped")
	quit()
