extends SceneTree
# Hose valve picker (user 12-08: "back to the old way"): the "Attach Hose —
# Fermentor" menu must be see-through, sit OFF the tank, and the hovered / pad-
# picked valve must glow on the real tank.
# Run: Godot --headless --path . --script res://scripts/tests/hose_picker_highlight_test.gd
# Windowed + `-- --shot=C:/path/out.png` saves a screenshot.
var fails := 0

func _frames(n: int) -> void:
	for i in n: await process_frame

func _ok(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		fails += 1

func _init() -> void:
	await process_frame
	var WPH = load("res://scripts/ui/world_pick_highlight.gd")
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	var scene := current_scene
	for l in root.find_children("*", "CanvasLayer", true, false):
		if l.get_script() != null and "naming" in l.get_script().resource_path:
			l.queue_free()
	var tank: Node2D = null
	for t in get_nodes_in_group("fermentor_tanks"):
		if t is Node2D and t.is_visible_in_tree():
			tank = t
			break
	_ok(tank != null, "found a fermentor")
	if tank == null:
		quit(1); return
	var player = scene.find_child("Player", true, false)
	if player is Node2D:
		player.global_position = tank.global_position + Vector2(0, 90)
	await _frames(90)

	var picker = load("res://scripts/brewing/hose_valve_picker.gd").new()
	scene.add_child(picker)
	picker.open_for_tank(tank, null)
	await _frames(10)
	var bg: ColorRect = picker.get_child(0)
	_ok(bg.color.a < 0.3, "backdrop is see-through (alpha %.2f)" % bg.color.a)
	var hl = picker._hl
	_ok(hl != null and is_instance_valid(hl), "tank glow exists")
	var panel: Control = picker.get_child(1)
	var pr: Rect2 = panel.get_global_rect()
	var tr: Rect2 = WPH.screen_rect(tank)
	print("      tank on screen %s   menu %s" % [tr, pr])
	_ok(not pr.intersects(tr), "menu doesn't cover the tank")
	_ok(hl.selected == -1, "nothing glows gold before a valve is hovered")
	var dg = picker._tank_drawing
	dg._hovered_valve = "racking_arm"
	dg.queue_redraw()
	await _frames(3)
	_ok(hl.selected == 1, "hover Racking Arm → it glows (selected %d)" % hl.selected)
	dg._hovered_valve = "blow_off"
	await _frames(3)
	_ok(hl.selected == 2, "hover Blow Off → it glows (selected %d)" % hl.selected)

	var shot := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot = arg.substr(7)
	if shot != "" and DisplayServer.get_name() != "headless":
		await _frames(20)
		root.get_texture().get_image().save_png(shot)
		print("shot → ", shot)

	picker._close()
	await _frames(3)
	_ok(not is_instance_valid(hl), "glow cleared when the menu closes")
	print("DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
