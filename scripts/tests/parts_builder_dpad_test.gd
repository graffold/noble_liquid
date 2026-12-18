extends SceneTree
# D-pad in the 3D parts builder's parts list (real joypad events):
#   • the list is browsable even before a port is picked (not disabled)
#   • D-pad down walks every part and SCROLLS the list to the bottom, then wraps
#   • D-pad up from the top wraps to the last part
#   • mid-preview, D-pad to a different part + A switches the preview to it;
#     A again places it
# Run: godot --headless --path <project> --script scripts/tests/parts_builder_dpad_test.gd

var fails := 0

func _ok(c: bool, m: String) -> void:
	print(("PASS  " if c else "FAIL  ") + m)
	if not c:
		fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _pad(btn: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = btn
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame

func _init() -> void:
	await process_frame
	var pad = root.get_node("/root/PadUI")
	var pi = root.get_node("/root/PartsInventory")
	pi.add("butterfly_valve", 3)
	pi.add("sight_glass_part", 3)
	var s := Node.new(); root.add_child(s); current_scene = s
	var b = load("res://scripts/ui/parts_builder_3d.gd").new()
	b.source_vessel_label = "FV 1 (Bottom Cone)"
	s.add_child(b)
	await _frames(4)
	pad.using_pad = true
	var btns: Array = b._palette_buttons()
	_ok(btns.size() >= 8, "parts list has %d buttons" % btns.size())
	var any_disabled := false
	for x in btns:
		if x.disabled:
			any_disabled = true
	_ok(not any_disabled, "list is browsable before a port is picked (no disabled buttons)")

	# Walk the whole list with D-pad down
	var sc: ScrollContainer = b._parts_palette.get_parent()
	var seen: Dictionary = {}
	for i in range(btns.size()):
		await _pad(JOY_BUTTON_DPAD_DOWN)
		var f = root.gui_get_focus_owner()
		if f != null:
			seen[f.name] = true
	await _frames(2)
	var last: Button = btns[btns.size() - 1]
	_ok(root.gui_get_focus_owner() == last, "D-pad down reaches the LAST part ('%s')" % last.text.split("\n")[0])
	_ok(seen.size() == btns.size(), "every part was highlighted on the way (%d/%d)" % [seen.size(), btns.size()])
	_ok(sc.get_v_scroll_bar().max_value <= sc.size.y + 1 or sc.scroll_vertical > 0,
		"list scrolled down to show it (scroll %d)" % sc.scroll_vertical)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_ok(root.gui_get_focus_owner() == btns[0], "down again wraps to the first part")
	_ok(sc.scroll_vertical == 0, "…and scrolls back to the top")
	await _pad(JOY_BUTTON_DPAD_UP)
	_ok(root.gui_get_focus_owner() == last, "up from the top wraps to the last part")

	# Pick a port, preview a valve, D-pad to the sight glass, A switches
	b._pad_step_port(1)
	await _frames(2)
	var vb: Button = b._parts_palette.find_child("Btn_butterfly_valve", false, false)
	vb.grab_focus()
	await _pad(JOY_BUTTON_A)
	await _frames(2)
	_ok(b._has_preview() and b._preview_part_def.inventory_key == "butterfly_valve", "A previews the butterfly valve")
	var n0: int = b._placed_models.size()
	var target: Button = b._parts_palette.find_child("Btn_sight_glass_part", false, false)
	var guard := 0
	while root.gui_get_focus_owner() != target and guard < 30:
		await _pad(JOY_BUTTON_DPAD_DOWN)
		guard += 1
	_ok(root.gui_get_focus_owner() == target, "D-pad moved to the sight glass")
	await _pad(JOY_BUTTON_A)
	await _frames(2)
	_ok(b._has_preview() and b._preview_part_def.inventory_key == "sight_glass_part" and b._placed_models.size() == n0,
		"A on a different part switches the preview (nothing placed)")
	await _pad(JOY_BUTTON_A)
	await _frames(3)
	_ok(not b._has_preview() and b._placed_models.size() == n0 + 1, "A again places the sight glass")

	print("RESULT: %s (%d fail)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
