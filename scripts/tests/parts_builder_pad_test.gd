extends SceneTree
# Controller flow in the single-tank 3D parts builder:
#   RB selects an open port → A picks a part (ghost) → A again places it →
#   the new part's open end is auto-selected → B undoes parts → B with nothing
#   left asks "leave?" (Keep building / Yes, leave).
#   Also: RT/LT zoom, and the first port off the tank points DOWN (world dir).
var fails := 0
func _ok(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond: fails += 1
func _pad(btn: int, down := true) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = btn; e.pressed = down
	Input.parse_input_event(e)
func _tap(btn: int) -> void:
	_pad(btn, true); _pad(btn, false)
func _act(a: String) -> void:
	var e := InputEventAction.new(); e.action = a; e.pressed = true
	Input.parse_input_event(e)
	var r := InputEventAction.new(); r.action = a; r.pressed = false
	Input.parse_input_event(r)
func _frames(n: int) -> void:
	for i in n: await process_frame
func _btn(b, key: String) -> Button:
	for c in b._parts_palette.get_children():
		if c is Button and c.name == "Btn_%s" % key and not c.is_queued_for_deletion():
			return c
	return null

func _init() -> void:
	await process_frame
	var pad = root.get_node("/root/PadUI")
	var pi = root.get_node("/root/PartsInventory")
	pi.add("butterfly_valve", 3)
	pi.add("sight_glass_part", 3)
	var s := Node.new(); root.add_child(s); current_scene = s
	var b = load("res://scripts/ui/parts_builder_3d.gd").new()
	b.source_vessel_label = "FMT 1 (Bottom Cone)"
	s.add_child(b)
	await _frames(3)
	pad.using_pad = true

	var open: Array = b._pad_ports()
	_ok(open.size() == 1, "one open port at start (got %d)" % open.size())
	if open.size() > 0:
		_ok(open[0].port_direction.dot(Vector3.DOWN) > 0.9,
			"tank stub port points DOWN in world (%s)" % str(open[0].port_direction))

	_tap(JOY_BUTTON_RIGHT_SHOULDER); await _frames(2)
	_ok(b._selected_port != null, "RB selects the open port")
	var f = root.gui_get_focus_owner()
	_ok(f is Button and f.get_parent() == b._parts_palette, "palette gets controller focus")

	var models_before: int = b._placed_models.size()
	var vb := _btn(b, "butterfly_valve")
	_ok(vb != null, "butterfly valve button exists")
	vb.pressed.emit(); await _frames(1)
	_ok(b._has_preview(), "A on a part shows the ghost")
	vb.pressed.emit(); await _frames(3)
	_ok(not b._has_preview(), "A again on the same part places it")
	_ok(b._placed_models.size() == models_before + 1, "a model was added")
	var newm = b._placed_models[b._placed_models.size() - 1]
	_ok(b._selected_port != null and b._selected_port.get_parent() == newm,
		"next port auto-selected on the new part")
	if b._selected_port:
		_ok(b._selected_port.port_direction.dot(Vector3.DOWN) > 0.9,
			"auto-selected port continues the run downward")
	f = root.gui_get_focus_owner()
	_ok(f is Button and f.name == "Btn_butterfly_valve", "focus returns to the last part used")

	# Chain a sight glass: A, A.
	var sg := _btn(b, "sight_glass_part")
	_ok(sg != null, "sight glass button exists")
	if sg:
		sg.pressed.emit(); await _frames(1)
		sg.pressed.emit(); await _frames(3)
		_ok(b._placed_models.size() == models_before + 2, "sight glass chained on")

	# Zoom: hold RT.
	var d0: float = b._cam_distance
	var m := InputEventJoypadMotion.new(); m.axis = JOY_AXIS_TRIGGER_RIGHT; m.axis_value = 1.0
	Input.parse_input_event(m)
	await _frames(10)
	print("note: connected pads = ", Input.get_connected_joypads().size(), " (zoom reads real pads only)")
	m.axis_value = 0.0; Input.parse_input_event(m)

	# B: undo the last part each press; with nothing left, ASK before leaving.
	var vb_ready0: int = pi.get_count("butterfly_valve")
	var placed: int = b._placed_models.size()
	_act("ui_cancel"); await _frames(2)
	_ok(b._placed_models.size() == placed - 1, "B undoes the last part (sight glass)")
	_act("ui_cancel"); await _frames(2)
	_ok(b._placed_models.size() == placed - 2, "B again undoes the next one (valve)")
	_ok(pi.get_count("butterfly_valve") == vb_ready0 + 1, "undone valve goes back to inventory")
	_act("ui_cancel"); await _frames(2)
	_ok(is_instance_valid(b) and not b.is_queued_for_deletion(), "B with nothing to undo does NOT leave…")
	_ok(b._leave_popup != null and is_instance_valid(b._leave_popup), "…it asks 'leave and lose all progress?'")
	var f2 = root.gui_get_focus_owner()
	_ok(f2 is Button and f2.name == "KeepBuilding", "the safe choice (Keep building) has focus")
	_act("ui_cancel"); await _frames(2)
	_ok(is_instance_valid(b) and not b.is_queued_for_deletion() and b._leave_popup == null, "B on the window = keep building")
	b._ask_leave(); await _frames(2)
	(b._leave_popup.find_child("LeaveYes", true, false) as Button).pressed.emit(); await _frames(2)
	_ok(not is_instance_valid(b) or b.is_queued_for_deletion(), "Yes, leave → builder closes")

	print("RESULT: %s (%d fail)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
