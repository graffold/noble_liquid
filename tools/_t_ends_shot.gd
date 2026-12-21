# _t_ends_shot.gd — windowed: a T hung by C, A and B under a "valve" (user 12-18).
# Run: godot --path <project> --script tools/_t_ends_shot.gd -- <out.png>
extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	await process_frame
	var TF = load("res://scripts/brewing/t_fitting.gd")
	var s := Node2D.new(); root.add_child(s); current_scene = s
	var bg := ColorRect.new(); bg.color = Color(0.72, 0.74, 0.76); bg.size = Vector2(800, 400); bg.position = Vector2(-400, -200); bg.z_index = -5; s.add_child(bg)
	var cam := Camera2D.new(); cam.zoom = Vector2(4, 4); s.add_child(cam); cam.make_current()
	var ends := [2, 0, 1]
	var picks := [0, 0, 1]
	for i in 3:
		var valve := Vector2(-60 + i * 60, -20)
		var tank := ColorRect.new(); tank.color = Color(0.5, 0.55, 0.6); tank.size = Vector2(30, 14); tank.position = valve - Vector2(15, 14); s.add_child(tank)
		var t = TF.new()
		t.orientation = TF.orientation_facing(ends[i], Vector2.UP, picks[i])
		s.add_child(t)
		var pp: Array = t._get_port_positions()
		t.global_position = valve - pp[ends[i]]
		var l := Label.new(); l.text = "by %s" % ["A", "B", "C"][ends[i]]; l.add_theme_font_size_override("font_size", 6); l.position = valve + Vector2(-8, 30); l.add_theme_color_override("font_color", Color.BLACK); s.add_child(l)
	for _f in 90:
		await process_frame
	var out: String = OS.get_cmdline_user_args()[0]
	root.get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
