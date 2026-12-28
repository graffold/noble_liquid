# Screenshots of the 30+ tank floors in scripts/tests/_tank_layouts.gd (needs a window):
#   Godot --fixed-fps 60 --path . -s res://tools/_tank_rows_shot.gd -- <out_dir> [view=0|1|2] [layout … | guides]
extends SceneTree

const SIZE := Vector2i(2560, 1440)
var _dir := ""
var _scene: Node
var _cam: Camera2D

func _initialize() -> void:
	root.size = SIZE
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED      # full-size pictures
	_go()

func _go() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	_dir = a[0]
	var L = load("res://scripts/tests/_tank_layouts.gd")
	var which_ones: Array = Array(a.slice(1))
	if not which_ones.is_empty() and str(which_ones[0]).begins_with("view="):
		load("res://scripts/brewing/tank_view.gd").set_choice(int(str(which_ones.pop_front()).trim_prefix("view=")), false)
	else:
		load("res://scripts/brewing/tank_view.gd").set_choice(0, false)
	var view = load("res://scripts/brewing/tank_view.gd")
	view.lean = view.LEANS[view.stage()]          # no waiting for the tilt
	for which in which_ones if not which_ones.is_empty() else L.NAMES + ["guides"]:
		await _one(L, which)
	quit()

func _one(L, which: String) -> void:
	_scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(_scene)
	current_scene = _scene
	for i in 40:
		await process_frame
	for c in root.find_children("*", "CanvasLayer", true, false):
		c.hide()
	root.get_node("MenuStack")._depth = 0
	paused = false
	for c in _scene.get_node("World").get_children():      # daylight
		if c is ColorRect and c.z_index >= 99:
			c.hide()
	for c in root.find_children("*", "CanvasModulate", true, false):
		c.hide()
	var br := _scene.find_child("Brewery", true, false)
	L.clear_hall(br)
	await process_frame
	var vmm := root.get_node("VesselMoveManager")
	var floor_name := "neat_rows" if which == "guides" else which
	var built: Dictionary = L.build(floor_name, br, vmm)
	print("[layout] %s: %d tanks, refused %s" % [which, built["tanks"].size(), built["refused"]])
	var pl: Node2D = _scene.find_child("Player", true, false)
	pl.global_position = {"back_to_back": Vector2(420, 505), "neat_rows": Vector2(420, 545), "big_and_small": Vector2(470, 620),
		"tight_blocks": Vector2(470, 700), "lager_hall": Vector2(480, 455)}.get(which, Vector2(560, 1130))
	_cam = Camera2D.new()
	root.add_child(_cam)
	await _shot(which, Rect2(-240, 200, 1640, 922))
	if which != "guides":
		await _shot(which + "_close", Rect2(pl.global_position - Vector2(300, 190), Vector2(600, 337)))
	else:
		# holding one more tank at the end of the front row (stubby 50s, 28 px apart)
		var row: Rect2 = built["tanks"][30].footprint_rect_global()
		for i in [31, 32]:
			built["tanks"][i].free()
		var t = built["tanks"][20]
		var foot: Rect2 = t.footprint_rect_global()
		vmm.start_move(t)
		for step in [["guides_near", Vector2(40, 14)], ["guides_lined_up", Vector2(40, 2)], ["guides_tight", Vector2(12, 2)]]:
			vmm._update_ghost_position(t.global_position - foot.position + row.end + Vector2(0, -foot.size.y) + step[1])
			await _shot(step[0], Rect2(row.position + Vector2(-240, -190), Vector2(600, 337)))
		vmm.cancel_move()
	_cam.free()
	current_scene = null
	_scene.free()

func _shot(n: String, r: Rect2) -> void:
	root.size = SIZE                 # the game's own display settings may have changed it
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for c in root.find_children("*", "CanvasModulate", true, false):
		c.hide()
	for i in 24:
		# draw only the last frames before the picture (much faster; needs --fixed-fps)
		RenderingServer.render_loop_enabled = i >= 18
		_cam.global_position = r.get_center()
		_cam.zoom = Vector2.ONE * minf(root.get_visible_rect().size.x / r.size.x, root.get_visible_rect().size.y / r.size.y)
		_cam.make_current()
		_cam.reset_smoothing()
		await process_frame
	root.get_texture().get_image().save_png(_dir.path_join(n + ".png"))
	RenderingServer.render_loop_enabled = false
	print("[shot] ", n)
