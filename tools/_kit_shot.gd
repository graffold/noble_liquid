# Screenshots of the brewery's kit (needs a window): the brewhouses, the swing panels and the
# roof tanks with things standing under them.
#   Godot --fixed-fps 60 --path . -s res://tools/_kit_shot.gd -- <out_dir> [brewhouse=5|15|30|50|100|250 | panels | roof] …
extends SceneTree

const SIZE := Vector2i(1920, 1080)
var _dir := ""
var _scene: Node
var _cam: Camera2D

func _initialize() -> void:
	_go()

func _go() -> void:
	await process_frame
	var a := Array(OS.get_cmdline_user_args())
	_dir = a.pop_front()
	for what in a:
		await _one(str(what))
	quit()

func _one(what: String) -> void:
	_scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(_scene)
	current_scene = _scene
	RenderingServer.render_loop_enabled = false          # draw only for the pictures (needs --fixed-fps)
	for i in 30:
		await process_frame
	for c in root.find_children("*", "CanvasLayer", true, false):
		c.hide()
	root.get_node("MenuStack")._depth = 0
	paused = false
	for c in _scene.get_node("World").get_children():      # daylight
		if c is ColorRect and c.z_index >= 99:
			c.hide()
	var br := _scene.find_child("Brewery", true, false)
	_cam = Camera2D.new()
	root.add_child(_cam)
	var pl: Node2D = _scene.find_child("Player", true, false)
	if what == "panels":
		await _shot(what, Rect2(20, 620, 480, 270))
	else:
		load("res://scripts/tests/_tank_layouts.gd").clear_hall(br)
		await process_frame
		if what == "roof":
			await _roof(br, pl)
		else:
			var site = load("res://scripts/brewing/brewhouse_site.gd").new()
			site.size_bbl = int(what.get_slice("=", 1))
			site.position = Vector2(700, 650)
			br.add_child(site)
			for i in 10:
				await process_frame
			pl.global_position = Vector2(700, 860)
			var r: Rect2 = site.pick_rect().grow(50)
			r.position.y -= 60
			r.size.y += 90
			await _shot(what.replace("=", "_"), r)
	_cam.free()
	current_scene = null
	_scene.free()
	RenderingServer.render_loop_enabled = true

func _roof(br: Node, pl: Node2D) -> void:
	var F = load("res://scripts/brewing/vessel_factory.gd")
	var id := 900
	for t in [["fv", 400, Vector2(200, 420)], ["fv", 1000, Vector2(520, 380)], ["bbt", 500, Vector2(850, 420)]]:
		var d: Dictionary = F.fermentor_dims(t[1], "upright") if t[0] == "fv" else F.bright_tank_dims(t[1])
		br.add_child(F.create_fermentor(id, t[1], t[2], d) if t[0] == "fv" else F.create_bright_tank(id, t[1], t[2], d))
		id += 1
	for x in [160, 240]:
		br.add_child(F.create_fermentor(id, 15, Vector2(x, 560), F.fermentor_dims(15, "upright")))
		id += 1
	pl.global_position = Vector2(1100, 700)
	await _shot("roof", Rect2(20, 200, 1120, 630))
	pl.global_position = Vector2(520, 470)
	await _shot("roof_under", Rect2(20, 200, 1120, 630))

func _shot(n: String, r: Rect2) -> void:
	root.size = SIZE                 # the game's own display settings may have changed it
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for c in root.find_children("*", "CanvasModulate", true, false):
		c.hide()
	for i in 40:
		RenderingServer.render_loop_enabled = i >= 35
		_cam.global_position = r.get_center()
		_cam.zoom = Vector2.ONE * minf(root.get_visible_rect().size.x / r.size.x, root.get_visible_rect().size.y / r.size.y)
		_cam.make_current()
		_cam.reset_smoothing()
		await process_frame
	root.get_texture().get_image().save_png(_dir.path_join(n + ".png"))
	print("saved ", n)
