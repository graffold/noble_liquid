extends SceneTree
# Pad prompts: key hints read A / X / B / stick on a controller and go back to
# E / Q / Esc / W-S on keyboard. "Open the Taproom?" is a real menu whose
# buttons take the highlight (Not Yet first, D-pad right → Open Taproom).
var fails := 0
var pad

func _frames(n: int) -> void:
	for i in n: await process_frame
func _press(b: int) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = true
	Input.parse_input_event(e); await _frames(2)
	var u := InputEventJoypadButton.new(); u.button_index = b; u.pressed = false
	Input.parse_input_event(u); await _frames(3)
func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1
func _same(src: String, want: String, extra := {}) -> void:
	var got: String = pad.pad_prompt(src, extra)
	_ok("'%s' -> '%s'" % [src, got], got == want)

func _init() -> void:
	await process_frame
	pad = root.get_node("/root/PadUI")
	print("=== wording")
	_same("HOLD [E] to rake. Release to rest your arms.", "HOLD [A] to rake. Release to rest your arms.")
	_same("Press E to talk", "Press A to talk")
	_same("Hold 'Pour' or E to pour — W to speed up, S to slow down", "Hold 'Pour' or A to pour — stick ▲ to speed up, stick ▼ to slow down")
	_same("Hold Q to clean", "Hold X to clean")
	_same("[Esc] leave", "[B] leave")
	_same("Start / Esc / B to resume", "Start / B to resume")
	_same("HOLD [E] pour  •  [A]/[D] tilt  •  [R] dump", "HOLD [A] pour  •  [stick ◀/▶] tilt  •  [X] dump", {"[R]": "[X]"})
	_same("Weigh 5 BBLS to the line", "Weigh 5 BBLS to the line")       # no stray S
	_same("Vitamin E-rich", "Vitamin E-rich")
	_same("(pad: hold A, stick ▲▼)  W ▲ / S ▼", "(pad: hold A, stick ▲▼)  W ▲ / S ▼")   # already explains the pad

	print("=== live swap")
	var s := Node.new(); root.add_child(s); current_scene = s
	var g = load("res://scripts/brewing/manual_grain_out_minigame.gd").new()
	s.add_child(g)
	g.start(200.0, "tote_275gal", 5, 0)
	g._on_open_manway()
	await _frames(2)
	pad.using_pad = true
	await _frames(3)
	_ok("grain-out hint says A on a pad ('%s')" % g._instruction_label.text, g._instruction_label.text.contains("[A]") and not g._instruction_label.text.contains("[E]"))
	g._instruction_label.text = "Fresh container. HOLD [E] to rake."   # the game rewrites its hint
	await _frames(2)
	_ok("a rewritten hint is swapped again ('%s')" % g._instruction_label.text, g._instruction_label.text == "Fresh container. HOLD [A] to rake.")
	var k := InputEventKey.new(); k.keycode = KEY_SHIFT; k.pressed = true
	Input.parse_input_event(k); await _frames(3)
	_ok("keyboard again: back to E ('%s')" % g._instruction_label.text, not pad.using_pad and g._instruction_label.text == "Fresh container. HOLD [E] to rake.")
	g._on_close(); await _frames(3)

	print("=== Open the Taproom?")
	pad.using_pad = true
	var ms = root.get_node("/root/MenuStack")
	var sign = load("res://scripts/taproom/taproom_sign.gd").new()
	s.add_child(sign)
	await _frames(2)
	sign._show_open_warning()
	await _frames(4)
	var w = root.find_child("TaproomOpenWarning", false, false)
	_ok("dialog opened as a menu (depth %d, paused %s)" % [ms._depth, paused], w != null and ms._depth == 1 and paused)
	var f = root.gui_get_focus_owner()
	_ok("highlight on 'Not Yet' (%s)" % (f.text if f is Button else "none"), f is Button and f.text == "Not Yet")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	f = root.gui_get_focus_owner()
	_ok("D-pad right -> first way to open, 'Open: Slow' (%s)" % (f.text if f is Button else "none"), f is Button and f.text.contains("Open: Slow"))   # Slow / Mid / Packed since the 12-13 day plan
	await _press(JOY_BUTTON_DPAD_LEFT)
	f = root.gui_get_focus_owner()
	_ok("D-pad left -> back to 'Not Yet'", f is Button and f.text == "Not Yet")
	await _press(JOY_BUTTON_B)
	await _frames(3)
	_ok("B = Not Yet: closed, menu count 0", not is_instance_valid(w) and ms._depth == 0)
	print("=== pad prompts: %d fail(s)" % fails)
	quit(fails)
