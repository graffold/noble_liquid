extends SceneTree
# Controller-only menu checks: computer tabs (LB/RB, strip nav), B closes,
# A on a text field opens the on-screen keyboard, sticks drive valves + pours.
func _pad(btn: int, down := true) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = btn; e.pressed = down
	Input.parse_input_event(e)
func _tap(btn: int) -> void:
	_pad(btn, true); _pad(btn, false)
func _axis(ax: int, v: float) -> void:
	var e := InputEventJoypadMotion.new(); e.axis = ax; e.axis_value = v
	Input.parse_input_event(e)
func _act(a: String) -> void:
	var e := InputEventAction.new(); e.action = a; e.pressed = true
	Input.parse_input_event(e)
	var r := InputEventAction.new(); r.action = a; r.pressed = false
	Input.parse_input_event(r)
func _frames(n: int) -> void:
	for i in n: await process_frame
func _init() -> void:
	await process_frame
	var pad = root.get_node("/root/PadUI")
	var s := Node.new(); root.add_child(s); current_scene = s
	var m = load("res://scenes/computer_menu.tscn").instantiate()
	s.add_child(m)
	await _frames(3)
	pad.using_pad = true
	var bar = m.tabs.get_tab_bar()
	print("start tab=", m.tabs.current_tab, " focus_is_bar=", root.gui_get_focus_owner() == bar)
	_tap(JOY_BUTTON_RIGHT_SHOULDER); await _frames(1)
	print("after RB tab=", m.tabs.current_tab)
	_tap(JOY_BUTTON_LEFT_SHOULDER); _tap(JOY_BUTTON_LEFT_SHOULDER); await _frames(1)
	print("after LBx2 tab=", m.tabs.current_tab, " of ", m.tabs.get_tab_count())
	m.tabs.current_tab = 3; bar.grab_focus(); await _frames(1)
	_act("ui_right"); await _frames(1)
	print("after right tab=", m.tabs.current_tab)
	_act("ui_down"); await _frames(1)
	var f = root.gui_get_focus_owner()
	print("after down in page=", m.tabs.get_current_tab_control().is_ancestor_of(f) if f else false)
	_act("ui_up"); await _frames(1)
	print("after up focus_is_bar=", root.gui_get_focus_owner() == bar)

	# A on a LineEdit → keyboard; type 'Q', Start → written back
	var le := LineEdit.new(); le.placeholder_text = "Beer name"
	m.tabs.get_current_tab_control().add_child(le)
	await _frames(1); le.grab_focus(); await _frames(1)
	_tap(JOY_BUTTON_A); await _frames(3)
	var vk = null
	for c in root.get_children():
		if c.get_script() == load("res://scripts/ui/virtual_keyboard.gd"): vk = c
	print("keyboard opened=", vk != null)
	if vk:
		vk._type("Q"); vk._type("A")
		_tap(JOY_BUTTON_X)  # backspace
		_tap(JOY_BUTTON_START); await _frames(2)
	print("lineedit text=", le.text, " focus back=", root.gui_get_focus_owner() == le)

	# B closes the computer through its X Close button
	bar.grab_focus(); await _frames(1)
	_tap(JOY_BUTTON_B); await _frames(2)
	print("computer closed by B=", not is_instance_valid(m) or m.is_queued_for_deletion(), " menu depth=", root.get_node("/root/MenuStack")._depth)

	# Mash-in valves: left stick up → hot opens, right stick up → cold opens
	var mi = load("res://scripts/brewing/mash_in_minigame.gd").new(); s.add_child(mi)
	await _frames(2)
	_axis(JOY_AXIS_LEFT_Y, -1.0); _axis(JOY_AXIS_RIGHT_Y, -0.6)
	await create_timer(1.0, true).timeout
	print("hot=%.2f cold=%.2f  hot turns=%.2f cold turns=%.2f" % [mi._hot_valve, mi._cold_valve, mi._hot_wheel.current_turns, mi._cold_wheel.current_turns])
	_axis(JOY_AXIS_LEFT_Y, 0.0); _axis(JOY_AXIS_RIGHT_Y, 0.0)
	mi._on_close(); await _frames(2)

	# Weigh malt: left stick tilt pours, harder tilt = faster
	var wg = load("res://scripts/brewing/weigh_grain_minigame.gd").new(); s.add_child(wg)
	await _frames(2)
	wg._phase = wg.Phase.SCALE_POUR; wg._scale_target_lbs = 100.0
	_axis(JOY_AXIS_LEFT_X, 0.5); await _frames(10)
	var slow_speed = wg._current_pour_speed; var lbs1 = wg._bucket_lbs
	_axis(JOY_AXIS_LEFT_X, 1.0); await _frames(10)
	print("pour speed half=%.1f full=%.1f bucket %.2f -> %.2f" % [slow_speed, wg._current_pour_speed, lbs1, wg._bucket_lbs])
	_axis(JOY_AXIS_LEFT_X, 0.0); await _frames(2)
	var lbs2 = wg._bucket_lbs; await _frames(5)
	print("stopped when released=", is_equal_approx(lbs2, wg._bucket_lbs))
	# gameplay actions now have pad buttons
	var missing := []
	for a in ["place_support", "place_pipe", "switch_view", "toggle_cave_map", "show_path_to_exit", "rotate_pipe_part", "toggle_pipe_valve", "toggle_pipe_builder", "pipe_part_next", "alt_action"]:
		var has_pad := false
		for ev in InputMap.action_get_events(a):
			has_pad = has_pad or ev is InputEventJoypadButton
		if not has_pad: missing.append(a)
	print("actions missing pad buttons=", missing)
	_pad(JOY_BUTTON_X); await _frames(2)
	print("X holds alt_action=", Input.is_action_pressed("alt_action"))
	_pad(JOY_BUTTON_X, false)
	quit()
