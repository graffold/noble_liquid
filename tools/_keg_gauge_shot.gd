# _keg_gauge_shot.gd — windowed: kegs mid-fill (see-through + beer gauge), user 12-17.
# Run: godot --path <project> --script tools/_keg_gauge_shot.gd -- <out.png>
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var BK = load("res://scripts/brewing/beer_keg.gd")
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var bg := ColorRect.new()
	bg.color = Color(0.82, 0.83, 0.85)
	bg.size = Vector2(800, 400)
	bg.position = Vector2(-400, -200)
	bg.z_index = -10
	scene.add_child(bg)
	var cam := Camera2D.new()
	cam.zoom = Vector2(4, 4)
	scene.add_child(cam)
	cam.make_current()
	var kegs: Array = []
	var fracs := [0.15, 0.5, 0.85]
	for i in 3:
		var k = BK.new()
		k.keg_size = 1 if i != 1 else 0
		k.is_clean = true
		k.position = Vector2(-40 + i * 40, 30)
		k.set_meta("on_pallet", i != 2)
		scene.add_child(k)
		kegs.append(k)
	var full = BK.new()
	full.keg_size = 1
	full.position = Vector2(80, 30)
	scene.add_child(full)
	for _f in 30:
		await process_frame
	var srm := [4.0, 10.0, 30.0]
	for i in 3:
		kegs[i].fill_with_beer({ "recipe_name": "T", "actual_srm": srm[i], "label_color": "2e7d32" }, 999.0, "", 80.0, 80.0)
	full.fill_with_beer({ "recipe_name": "T", "label_color": "2e7d32" }, 999.0, "", 80.0, 80.0, true)
	for _f in 60:     # let the keg art bake
		await process_frame
	for i in 3:
		kegs[i]._fill_elapsed = kegs[i]._fill_duration * fracs[i]
		kegs[i]._update_visual()
	for _f in 10:
		await process_frame
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://keg_gauge.png"
	root.get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
