# title_popups_smoke.gd — every New Game popup on the title screen fits on screen.
# Run:  Godot --headless --path . -s res://scripts/tests/title_popups_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _fits(what: String) -> void:
	for i in 5:
		await process_frame
	var screen := root.get_visible_rect()
	var n := 0
	for p in current_scene.find_children("*", "PanelContainer", true, false):
		if p.is_visible_in_tree():
			n += 1
			var ok := screen.encloses(p.get_global_rect())
			print("[POPUPS] %s %s %s" % ["ok  " if ok else "FAIL", what, p.get_global_rect()])
			fail += 0 if ok else 1
	if n == 0:
		print("[POPUPS] FAIL %s never opened" % what)
		fail += 1

func _run() -> void:
	change_scene_to_file("res://scenes/title_screen.tscn")
	for i in 10:
		await process_frame
	var t = current_scene
	t._on_new_game()
	await _fits("how do you want to start")
	t.setup_tier_picker._detailed_btn.pressed.emit()
	await _fits("save slots")
	t.slot_picker.visible = false
	t.setup_tier_picker.open()
	t.setup_tier_picker._medium_btn.pressed.emit()
	await _fits("quick essentials")
	t.medium_setup.visible = false
	t._open_settings()
	await _fits("settings")
	print("[POPUPS] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
