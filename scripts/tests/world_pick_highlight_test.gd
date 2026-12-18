extends SceneTree
# World-pick menus (user 12-08): the "Which vessel?" picker must sit OFF the
# tanks it asks about, not black out the screen, and the highlighted button's
# tank must glow (WorldPickHighlight.selected follows focus / hover).
# Run: Godot --headless --path . --script res://scripts/tests/world_pick_highlight_test.gd
# Add `-- --shot=C:/path/out.png` (and no --headless) to save a screenshot.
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
	# A fresh game opens the naming prompt — not part of this check.
	for l in root.find_children("*", "CanvasLayer", true, false):
		if "Nam" in String(l.name) or (l.get_script() != null and "naming" in l.get_script().resource_path):
			l.queue_free()
	var vim = root.get_node("/root/VesselInteractionManager")
	var tanks: Array = []
	for t in get_nodes_in_group("fermentor_tanks"):
		if t is Node2D and t.is_inside_tree() and t.is_visible_in_tree():
			tanks.append(t)
	_ok(tanks.size() >= 2, "brewery has 2+ fermentors (%d)" % tanks.size())
	if tanks.size() < 2:
		quit(1); return
	# Stand between the first two tanks so both are on screen.
	var a: Node2D = tanks[0]
	var b: Node2D = tanks[1]
	var player = scene.find_child("Player", true, false)
	if player is Node2D:
		player.global_position = (a.global_position + b.global_position) * 0.5
	await _frames(90)

	var ranked := [
		{"dist": 5.0, "entry": {"node": a, "owner": a, "label": "Tank A"}},
		{"dist": 12.0, "entry": {"node": b, "owner": b, "label": "Tank B"}},
	]
	vim._show_picker(ranked, Vector2.ZERO)
	await _frames(10)
	var layer = root.get_node_or_null("VesselPicker")
	_ok(layer != null, "picker opened")
	var bg: ColorRect = layer.get_child(0)
	var panel: Control = layer.get_child(1)
	_ok(bg.color.a < 0.3, "backdrop is see-through (alpha %.2f)" % bg.color.a)
	var hl = a.get_viewport().get_node_or_null("WorldPickHighlight")
	_ok(hl != null, "world highlight exists")
	var pr: Rect2 = panel.get_global_rect()
	var vs: Vector2 = panel.get_viewport_rect().size
	_ok(Rect2(Vector2.ZERO, vs).encloses(pr), "menu fully on screen %s in %s" % [pr, vs])
	for t in [a, b]:
		var sr: Rect2 = WPH.screen_rect(t)
		var on_screen: bool = sr.intersects(Rect2(Vector2.ZERO, vs))
		print("      %s screen rect %s  menu %s" % [t.name, sr, pr])
		if on_screen:
			_ok(not pr.intersects(sr) or panel.modulate.a < 1.0,
				"menu doesn't cover %s (or is see-through)" % t.name)
	# Highlight follows the pad focus / mouse hover.
	var btns: Array = []
	for c in panel.find_children("*", "Button", true, false):
		if (c as Button).text.begins_with("Tank"):
			btns.append(c)
	_ok(btns.size() == 2, "two tank buttons")
	(btns[1] as Button).grab_focus()
	await _frames(2)
	_ok(hl.selected == 1, "focus on Tank B → Tank B highlighted")
	(btns[0] as Button).mouse_entered.emit()
	await _frames(2)
	_ok(hl.selected == 0, "hover on Tank A → Tank A highlighted")

	var shot := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot = arg.substr(7)
	if shot != "" and DisplayServer.get_name() != "headless":
		await _frames(20)
		root.get_texture().get_image().save_png(shot)
		print("shot → ", shot)

	vim._close_picker(layer)
	await _frames(3)
	_ok(not is_instance_valid(hl), "highlight cleared when the menu closes")
	print("DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
