extends SceneTree
# Pad check (12-11, user: "xbox controller, tank reads can not click diacetyl trend").
# Loads the brewery, fills an FV, opens Tank Reads, then drives ONLY joypad
# events: D-pad to "Diacetyl Trend", A, then checks the trend pop-up opened.
var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c: _fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _pad_btn(b: int) -> void:
	for p in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = p
		e.device = 0
		Input.parse_input_event(e)
		await process_frame
		await process_frame

func _initialize() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(30)
	var tank: Node = null
	for n in get_nodes_in_group("fermentors"):
		tank = n; break
	if tank == null:
		var st: Array = [root]
		while not st.is_empty() and tank == null:
			var c: Node = st.pop_back()
			if c.get_script() and str(c.get_script().resource_path).ends_with("fermentor_tank.gd"):
				tank = c
			st.append_array(c.get_children())
	_ok(tank != null, "found a fermentor")
	if tank == null:
		quit(1); return
	tank.start_fermentation({"name": "Pad Porter", "style": "Robust Porter", "abv": 6.0})
	tank.batch_data["tank_reads"] = [
		{"day": 1, "hour": 2, "plato": 12.0, "diacetyl": 0.1, "acetaldehyde": 0.1},
		{"day": 2, "hour": 30, "plato": 8.0, "diacetyl": 0.3, "acetaldehyde": 0.2},
		{"day": 3, "hour": 54, "plato": 4.0, "diacetyl": 0.2, "acetaldehyde": 0.1}]
	var fi: Node = null
	for c in tank.get_children():
		if c.has_method("_show_tank_reads"):
			fi = c
	if fi == null:
		for n in root.find_children("*", "", true, false):
			if n.has_method("_show_tank_reads") and n.get("_tank") == tank:
				fi = n
	_ok(fi != null, "found FermentorInteraction")
	var pad = root.get_node("/root/PadUI")
	pad.using_pad = true
	fi._show_tank_reads()
	await _frames(8)
	var vp := root.get_viewport()
	var f: Control = vp.gui_get_focus_owner()
	print("focus after open: ", f, " ", f.get("text") if f else "")
	var hit := false
	for i in 12:
		f = vp.gui_get_focus_owner()
		if f is Button and String(f.text) == "Diacetyl Trend":
			hit = true; break
		await _pad_btn(JOY_BUTTON_DPAD_UP if i < 6 else JOY_BUTTON_DPAD_DOWN)
		if i == 5:
			# wrap direction: also try right
			await _pad_btn(JOY_BUTTON_DPAD_RIGHT)
		f = vp.gui_get_focus_owner()
		print("  focus: ", f.get("text") if f else "<none>")
	_ok(hit, "D-pad reached Diacetyl Trend")
	if hit:
		await _pad_btn(JOY_BUTTON_A)
		await _frames(6)
		_ok(current_scene.get_node_or_null("DiacetylTrendPopup") != null, "A opened the Diacetyl Trend pop-up")
		f = vp.gui_get_focus_owner()
		print("focus in trend: ", f.get("text") if f else "<none>")
		await _pad_btn(JOY_BUTTON_B)
		await _frames(6)
		_ok(current_scene.get_node_or_null("DiacetylTrendPopup") == null or current_scene.get_node("DiacetylTrendPopup").is_queued_for_deletion(), "B closed the trend")
	print("RESULT fails=", _fails)
	quit(_fails)
