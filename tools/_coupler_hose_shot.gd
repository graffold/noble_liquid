# _coupler_hose_shot.gd — windowed: 2 keg couplers clamped onto kegs on a pallet,
# hoses to the REAL kegs, kegs filling (no fake keg under the couplers). User 12-18.
# Run: godot --path <project> --script tools/_coupler_hose_shot.gd -- <out.png>
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var BK = load("res://scripts/brewing/beer_keg.gd")
	var PL = load("res://scripts/logistics/pallet.gd")
	var KC = load("res://scripts/brewing/keg_coupler.gd")
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var bg := ColorRect.new()
	bg.color = Color(0.70, 0.72, 0.74)
	bg.size = Vector2(600, 300)
	bg.position = Vector2(-300, -150)
	bg.z_index = -1
	scene.add_child(bg)
	var cam := Camera2D.new()
	cam.zoom = Vector2(3, 3)
	scene.add_child(cam)
	cam.make_current()
	var pal = PL.new()
	scene.add_child(pal)
	pal.global_position = Vector2(0, 30)
	var kegs: Array = []
	for i in 6:
		var k = BK.new()
		k.keg_size = 0
		k.is_clean = true
		scene.add_child(k)
		k.global_position = Vector2(0, 30) + Vector2(-20 + (i % 3) * 20, 30 if i < 3 else 12)
		k.ride_pallet(pal, Vector2(0, 30))
		kegs.append(k)
	var cpls: Array = []
	for i in 2:
		var c = KC.new()
		scene.add_child(c)
		c.global_position = Vector2(-40 + i * 30, -45)
		cpls.append(c)
	for _f in 20:
		await process_frame
	for i in 2:
		cpls[i].attach_to_keg(kegs[i])
		kegs[i].fill_with_beer({ "recipe_name": "T", "actual_srm": 6.0 }, 999.0, "", 80.0, 80.0)
	for _f in 90:
		await process_frame
	for i in 2:
		kegs[i]._fill_elapsed = kegs[i]._fill_duration * (0.35 + 0.3 * i)
		kegs[i]._update_visual()
	for _f in 10:
		await process_frame
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://coupler_hose.png"
	root.get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
