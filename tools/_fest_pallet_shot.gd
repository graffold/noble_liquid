# _fest_pallet_shot.gd — windowed: the Comp Entry square with a fest pallet
# (cases at the back, kegs riding the front) + a loose keg beside it (user 12-18).
# Run: godot --path <project> --script tools/_fest_pallet_shot.gd -- <out.png>
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var tm = root.get_node_or_null("TimeManager")
	if tm:
		tm.set("minute_of_day", 720)
	var BK = load("res://scripts/brewing/beer_keg.gd")
	var PL = load("res://scripts/logistics/pallet.gd")
	var CZ = load("res://scripts/brewing/competition_entry_zone.gd")
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var floor_layer := Node2D.new()
	floor_layer.z_index = -1                     # like BreweryBuild's floor layer
	scene.add_child(floor_layer)
	var fl := ColorRect.new()
	fl.color = Color(0.70, 0.72, 0.74)
	fl.size = Vector2(600, 300)
	fl.position = Vector2(-300, -150)
	floor_layer.add_child(fl)
	var cam := Camera2D.new()
	cam.zoom = Vector2(3, 3)
	scene.add_child(cam)
	cam.make_current()
	var zone = CZ.new()
	scene.add_child(zone)
	zone.global_position = Vector2(-40, 0)
	var pal = PL.new()
	pal.name = "CompEntryPallet_shot"
	scene.add_child(pal)
	pal.global_position = zone.global_position
	pal.set_meta("packaged_beer_data", { "recipe_name": "Shot Pale", "label_color": "2e7d32", "total_score": 80.0 })
	pal.load_cargo("can_cases_full", 4)
	for i in 2:
		var k = BK.new()
		k.keg_size = 0
		scene.add_child(k)
		k.global_position = Vector2(-40, 0) + Vector2(-12 + i * 24, 30)
		k.ride_pallet(pal, Vector2(-40, 0))
	var loose = BK.new()             # a full keg standing on the floor beside the square
	loose.keg_size = 1
	scene.add_child(loose)
	loose.global_position = Vector2(60, 10)
	for _f in 20:
		await process_frame
	for k in get_nodes_in_group("beer_kegs"):
		k.fill_with_beer({ "recipe_name": "Shot Pale", "label_color": "2e7d32" }, 999.0, "", 80.0, 80.0, true)
	for _f in 90:
		await process_frame
	for k in get_nodes_in_group("beer_kegs"):
		print("KEG ", k.name, " pos ", k.global_position, " home ", k.home_pallet, " off ", k.pallet_offset, " size ", k.keg_size)
	print("PAL ", pal.global_position, " rot ", pal.rotation)
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://fest_pallet.png"
	root.get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
