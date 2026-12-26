# settings_menu_smoke.gd — Settings opens from the title screen and fits 1280x720.
# Run: godot --headless --path . --script res://scripts/tests/settings_menu_smoke.gd
extends SceneTree

var fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print("[SETTINGS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	change_scene_to_file("res://scenes/title_screen.tscn")
	await _frames(12)
	var title = current_scene
	var btn: Button = title.find_child("SettingsButton", true, false)
	_check(btn != null, "title screen has a Settings button")
	if btn:
		btn.pressed.emit()
	await _frames(6)
	var menu = title.find_child("SettingsMenu", true, false)
	_check(menu != null, "Settings opens from the title screen")
	var screen := root.get_visible_rect()
	if menu:
		for p in menu.find_children("*", "PanelContainer", true, false):
			if p.is_visible_in_tree():
				var ok := screen.encloses(p.get_global_rect())
				_check(ok, "settings panel fits the screen %s" % p.get_global_rect())
		var close: Button = null
		for b in menu.find_children("*", "Button", true, false):
			if b.text == "Close":
				close = b
		_check(close != null, "Settings has a Close button for pad play")
		var auto := false
		var check := false
		for b in menu.find_children("*", "Button", true, false):
			if b.text == "Auto-update" or (b is CheckButton and "Auto-update" in b.text):
				auto = true
			if b.text == "Check for updates":
				check = true
		_check(auto, "Settings has an Auto-update toggle")
		_check(check, "Settings has Check for updates")
		var smooth := false
		for b in menu.find_children("*", "Button", true, false):
			if b.text == "Smooth motion" or (b is CheckButton and "Smooth motion" in b.text):
				smooth = true
		_check(smooth, "Settings has a Smooth motion toggle")
		var brew_hint := false
		for lab in menu.find_children("*", "Label", true, false):
			if "brew update && brew upgrade --cask noble-liquid" in lab.text:
				brew_hint = true
				if OS.get_name() == "macOS":
					_check(lab.visible, "Mac Settings shows the Homebrew update hint")
				else:
					_check(not lab.visible, "non-Mac Settings keeps the Homebrew hint hidden")
		_check(brew_hint, "Settings mentions the Homebrew update command")
		if close:
			close.pressed.emit()
		await _frames(4)
		_check(title.find_child("SettingsMenu", true, false) == null, "Close dismisses Settings")

	print("[SETTINGS] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
