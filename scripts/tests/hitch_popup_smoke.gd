# hitch_popup_smoke.gd — sustained hitching offers Smooth motion once, and stays dismissed.
# Run: Godot --headless --path . --script res://scripts/tests/hitch_popup_smoke.gd
extends SceneTree

var fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print("[HITCH] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	await _frames(4)
	var gs = root.get_node_or_null("/root/GraphicsSettings")
	_check(gs != null, "GraphicsSettings autoload is present")
	if gs == null:
		print("[HITCH] 1 FAILED")
		quit(1)
		return

	gs.reset_for_test()
	gs.set_smooth_motion(false)
	_check(gs.find_popup() == null, "no hitch popup before any stutter")

	for i in 90:
		gs.note_frame_ms(48.0)
	await _frames(2)
	var popup = gs.find_popup()
	_check(popup != null, "sustained hitching shows the Smooth motion popup")
	if popup:
		var screen := root.get_visible_rect()
		for p in popup.find_children("*", "PanelContainer", true, false):
			if p.is_visible_in_tree():
				_check(screen.encloses(p.get_global_rect()), "hitch popup fits the screen %s" % p.get_global_rect())
		var enable: Button = null
		var dismiss: Button = null
		for b in popup.find_children("*", "Button", true, false):
			if "Smooth motion" in b.text:
				enable = b
			if b.text == "Not now" or b.text == "Close":
				dismiss = b
		_check(enable != null, "popup offers to turn Smooth motion on")
		_check(dismiss != null, "popup can be dismissed")
		if enable:
			enable.pressed.emit()
		await _frames(3)
		_check(bool(gs.smooth_motion), "accepting the popup turns Smooth motion on")
		_check(gs.find_popup() == null, "accepting the popup closes it")

	gs.reset_for_test()
	gs.set_smooth_motion(false)
	for i in 90:
		gs.note_frame_ms(48.0)
	await _frames(2)
	popup = gs.find_popup()
	_check(popup != null, "popup can show again after a test reset")
	if popup:
		for b in popup.find_children("*", "Button", true, false):
			if b.text == "Not now" or b.text == "Close":
				b.pressed.emit()
				break
		await _frames(3)
	_check(gs.find_popup() == null, "Not now closes the popup")
	_check(bool(gs.hitch_popup_dismissed), "dismissing remembers the choice")
	for i in 90:
		gs.note_frame_ms(48.0)
	await _frames(2)
	_check(gs.find_popup() == null, "dismissed popup does not nag again")
	gs.reset_for_test()

	print("[HITCH] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail else 0)
