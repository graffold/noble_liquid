extends SceneTree
# Controller on the title screen + save-slot page (real joypad events):
#   • a title button has the highlight on open; D-pad left/right moves along the
#     row of tap handles (the title menu is a row since 12-08)
#   • A on "Load Game" opens the slot page with a slot highlighted (with no
#     saves on the machine, Load Game is greyed out, the D-pad skips it, and
#     the slot walk below runs on the New Game slot page instead)
#   • D-pad walks the slots (incl. Slot 6) and Back; B closes the slot page
#   • A on "New Game" opens the Fast / Medium / Detailed chooser; Detailed opens the slot page
# Doesn't load or modify any save.
# Run: godot --headless --path <project> --script scripts/tests/title_pad_test.gd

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
	await process_frame

func _focus_name() -> String:
	var f = root.gui_get_focus_owner()
	return str(f.name) + " '" + (str(f.text).split("\n")[0] if f is Button else "") + "'" if f else "<none>"

## D-pad down through the open slot page: reaches Slot 6 and Back, and never
## escapes to the title buttons behind it.
func _walk_slots() -> void:
	var seen: Dictionary = {}
	for i in range(9):
		await _pad(JOY_BUTTON_DPAD_DOWN)
		var g = root.gui_get_focus_owner()
		if g:
			seen[str(g.name)] = true
	_ok(seen.has("Slot5"), "D-pad reaches Slot 6 (seen %s)" % str(seen.keys()))
	_ok(seen.has("TestRelease"), "D-pad reaches Test Release")
	_ok(seen.has("BackButton"), "D-pad reaches Back")
	_ok(not seen.has("NewGameButton") and not seen.has("LoadGameButton"),
		"D-pad stays inside the slot page (never lands on the title buttons behind it)")

func _init() -> void:
	await process_frame
	change_scene_to_file("res://scenes/title_screen.tscn")
	await _frames(15)
	root.get_node("/root/PadUI").using_pad = true
	var ts = current_scene
	var picker = ts.find_child("SlotPicker", true, false)
	_ok(root.gui_get_focus_owner() != null, "title has a highlighted button on open: %s" % _focus_name())
	var start = root.gui_get_focus_owner()
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_ok(root.gui_get_focus_owner() != start and root.gui_get_focus_owner() != null, "D-pad right moves the highlight: %s" % _focus_name())
	await _pad(JOY_BUTTON_DPAD_LEFT)
	_ok(root.gui_get_focus_owner() == start, "D-pad left moves it back: %s" % _focus_name())

	# Go to Load Game and press A
	var load_btn: Button = ts.find_child("LoadGameButton", true, false)
	if load_btn == null:
		for bt in ts.find_children("*", "Button", true, false):
			if "Load" in bt.text:
				load_btn = bt
	var guard := 0
	var walked := false
	if load_btn.disabled:
		# No save files on this machine (e.g. a fresh CI runner): Load Game is
		# rightly greyed out, and every slot on the Load page would be too. The
		# slot-page walk runs on the New Game slot page below instead.
		var saves = root.get_node("/root/SaveSystem")
		var any_save := false
		for i in int(saves.MAX_SLOTS):
			if saves.slot_exists(i):
				any_save = true
		_ok(not any_save, "Load Game is greyed out only when there are no saves")
		# the D-pad walks the whole row without ever highlighting it
		var landed := false
		for i in 6:
			await _pad(JOY_BUTTON_DPAD_RIGHT)
			landed = landed or root.gui_get_focus_owner() == load_btn
		_ok(not landed and root.gui_get_focus_owner() != null,
			"D-pad skips the greyed-out Load Game: %s" % _focus_name())
	else:
		while root.gui_get_focus_owner() != load_btn and guard < 6:
			await _pad(JOY_BUTTON_DPAD_RIGHT)
			guard += 1
		_ok(root.gui_get_focus_owner() == load_btn, "D-pad reaches Load Game")
	if not load_btn.disabled:
		await _pad(JOY_BUTTON_A)
		await _frames(3)
		_ok(picker.visible, "A on Load Game opens the save slots")
		var f = root.gui_get_focus_owner()
		_ok(f != null and picker.is_ancestor_of(f), "a slot is highlighted: %s" % _focus_name())
		await _walk_slots()
		walked = true
		await _pad(JOY_BUTTON_B)
		await _frames(2)
		_ok(not picker.visible, "B closes the save slots")
		_ok(root.gui_get_focus_owner() != null and not picker.is_ancestor_of(root.gui_get_focus_owner()),
			"highlight is back on the title: %s" % _focus_name())

	# New Game opens the slots too
	var new_btn: Button = null
	for bt in ts.find_children("*", "Button", true, false):
		if bt.text.begins_with("New"):
			new_btn = bt
	guard = 0
	while root.gui_get_focus_owner() != new_btn and guard < 6:
		await _pad(JOY_BUTTON_DPAD_LEFT)
		guard += 1
	await _pad(JOY_BUTTON_A)
	await _frames(3)
	# New Game opens the Fast / Medium / Detailed chooser first (Quick Start update),
	# Fast highlighted. Detailed goes on to the slot page; Fast would start a real
	# game and write a save, so the test takes Detailed.
	var tiers = ts.setup_tier_picker
	_ok(tiers.visible and root.gui_get_focus_owner() == tiers._fast_btn,
		"A on New Game opens the setup chooser with Fast highlighted: %s" % _focus_name())
	tiers._detailed_btn.grab_focus()
	await _pad(JOY_BUTTON_A)
	await _frames(3)
	_ok(picker.visible and root.gui_get_focus_owner() != null and picker.is_ancestor_of(root.gui_get_focus_owner()),
		"Detailed opens the slots with one highlighted: %s" % _focus_name())
	if not walked:
		await _walk_slots()
	# An occupied slot asks to overwrite — the safe answer is highlighted
	var occupied: Button = null
	for bt in picker.slot_buttons:
		if not ("Empty" in bt.text):
			occupied = bt
			break
	if occupied:
		occupied.grab_focus()
		await _pad(JOY_BUTTON_A)
		await _frames(3)
		var cp = picker.confirm_popup
		_ok(cp.visible, "A on an occupied slot asks to overwrite")
		_ok(root.gui_get_focus_owner() == picker.confirm_no, "…with NO highlighted (safe): %s" % _focus_name())
		await _pad(JOY_BUTTON_DPAD_DOWN)
		_ok(root.gui_get_focus_owner() == picker.confirm_yes, "D-pad moves to Yes (stays in the question)")
		await _pad(JOY_BUTTON_B)
		await _frames(2)
		_ok(not cp.visible and picker.visible, "B cancels the question, slot page stays open")
	print("RESULT: %s (%d fail)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
