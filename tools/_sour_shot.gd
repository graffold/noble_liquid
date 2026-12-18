# _sour_shot.gd — screenshots of the sour warehouse with its equipment in action.
# Run (needs a window):  Godot --path . -s res://tools/_sour_shot.gd -- <out_dir> [hot|blend|cond|behind]
extends SceneTree

var out_dir := ""
var hot := false
var blend := false
var cond := false
var behind := false

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else OS.get_user_data_dir()
	hot = args.size() > 1 and args[1] == "hot"
	blend = args.size() > 1 and args[1] == "blend"
	cond = args.size() > 1 and args[1] == "cond"
	behind = args.size() > 1 and args[1] == "behind"
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1600, 1000))
	var tm = root.get_node("/root/TimeManager")
	var day0 := 200                       # late spring, year 1, midday: daylight
	tm.year = (day0 - 1) / 364 + 1
	tm.month = posmod(day0 - 1, 364) / 28 + 1
	tm.day = posmod(day0 - 1, 364) % 28 + 1
	tm.hour = 13
	tm.minute_of_day = 13 * 60.0
	tm._day_timer = 13.0 / 24.0 * tm.REAL_SECONDS_PER_DAY
	var today: int = tm.total_day_count()
	change_scene_to_file("res://scenes/sour_warehouse.tscn")
	await _frames(10)
	var scene := current_scene
	var cs = get_nodes_in_group("coolships")[0]
	cs.current_batch = {"recipe_name": "Cave Lambic", "flavor_profile": {"malty": 0.3}}
	cs.cool_start_day = today if hot else today - 1
	cs._refresh()
	var fs := get_nodes_in_group("foeders")
	fs[0].receive_batch({"recipe_name": "Cave Lambic", "bbl": 5.0})
	fs[0].souring_start_day = today - 8
	fs[1].receive_batch({"recipe_name": "Wild Red", "bbl": 5.0})
	fs[1].souring_start_day = today - 130
	for f in fs:
		f._update_label()
	var flow = scene.find_child("CaveAirFlow", true, false)
	if flow:
		flow.activity_override = 1.0
		flow._refresh()
	var ia = scene.find_child("AirIntakeManifold", true, false)
	if ia and ia.get_node_or_null("SourArt"):
		ia.get_node("SourArt").force_state = "run"
	var pm = root.get_node_or_null("/root/PlayerMover")
	var player := scene.find_child("Player", true, false) as Node2D
	var cam: Camera2D = pm.camera if pm and pm.camera else null
	if cam == null:
		cam = Camera2D.new(); scene.add_child(cam); cam.make_current()
	var aim := func(p: Vector2, z: float) -> void:
		if player:
			player.global_position = p
		cam.global_position = p
		cam.zoom = Vector2(z, z)
	aim.call(Vector2(800, 560), 1.08)
	await _frames(90)
	aim.call(Vector2(800, 560), 1.08)
	await _frames(3)
	if behind:
		await _behind_shots(scene, player, cam)
		print("[shot] done")
		quit()
		return
	if cond:
		await _cond_shots(scene, aim)
		print("[shot] done")
		quit()
		return
	if blend:
		await _blend_shots(scene, fs, aim)
		print("[shot] done")
		quit()
		return
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join("sour_room%s.png" % ("_hot" if hot else "")))
	# close-up on the coolship + intake
	aim.call(Vector2(500, 260), 2.2)
	await _frames(30)
	aim.call(Vector2(500, 260), 2.2)
	await _frames(3)
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("sour_coolship%s.png" % ("_hot" if hot else "")))
	print("[shot] done")
	quit()

## The Blending Tank marrying a blend, then the bench trial with two beers tasted.
func _blend_shots(scene: Node, fs: Array, aim: Callable) -> void:
	fs[2].receive_batch({"recipe_name": "Old Oud", "bbl": 5.0,
		"flavor_profile": {"bready": 0.2}, "sour_start_day": 1})
	fs[2].souring_start_day = 1
	fs[2]._update_label()
	var bt = get_nodes_in_group("sour_blend_tanks")[0]
	var tm = root.get_node("/root/TimeManager")
	bt.parts = [{"label": "Foeder 2", "gal": 180.0, "flavor": {"tart": 0.5, "yogurt": 0.2}, "age": 130.0, "stage": "tart", "sugar": 0.8, "start_day": 0},
		{"label": "Rack 1 · barrel 1", "gal": 120.0, "flavor": {"tart": 0.6, "barnyard": 0.35, "wood": 0.4}, "age": 520.0, "stage": "mature", "sugar": 0.1, "start_day": 0}]
	bt.base_batch = {"recipe_name": "Cave Lambic"}
	bt.blend_day = tm.total_day_count() - 3
	bt._update_label()
	var art = scene.find_child("BlendTankArt", true, false)
	aim.call(Vector2(900, 640), 2.0)
	await _frames(40)
	aim.call(Vector2(900, 640), 2.0)
	await _frames(3)
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("sour_blend_tank.png"))
	aim.call(Vector2(800, 560), 1.08)
	await _frames(20)
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("sour_room_blend.png"))
	bt.open_blend_panel()
	await _frames(5)
	var panel = scene.find_child("BlendPanel", true, false)
	var sliders: Array = panel.find_children("*", "HSlider", true, false)
	for i in sliders.size():
		sliders[i].value = [0.0, 60.0, 40.0][i] if i < 3 else 0.0
	for b in panel.find_children("*", "Button", true, false):
		if b.text == "Taste the blend":
			b.pressed.emit()
	await _frames(4)
	sliders[1].value = 30.0          # then shift the shares: the chart moves, the taste stays dashed
	sliders[2].value = 90.0
	await _frames(10)
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("sour_blend_panel.png"))

## Gueuze bottles conditioning on a pallet by the Sealed Bottles hatch.
func _cond_shots(scene: Node, aim: Callable) -> void:
	var tm = root.get_node("/root/TimeManager")
	var today: int = tm.total_day_count()
	var mk := func(nm: String, at: Vector2, start_ago: int, sugar: float) -> void:
		var p := Pallet.new()
		p.name = nm
		scene.add_child(p)
		p.sync_to_physics = false
		p.global_position = at
		p.cargo_var = "bottle750_cases_full"
		p.cargo_qty = 40
		var d := {"recipe_name": "Cave Lambic Gueuze-style Blend", "total_score": 82.0, "blended": true,
			"residual_sugar": sugar, "flavor_profile": {"tart": 0.5}, "package_type": "bottle"}
		BottleConditioning.start(d, today - start_ago, 82.0)
		p.set_meta("packaged_beer_data", d)
		p._refresh_label()
	mk.call("GueuzeA", Vector2(980, 790), 60, 0.17)
	mk.call("GueuzeB", Vector2(590, 945), 150, 0.9)
	aim.call(Vector2(820, 860), 1.7)
	await _frames(40)
	aim.call(Vector2(820, 860), 1.7)
	await _frames(3)
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("sour_conditioning.png"))

## The player walking behind a foeder, then behind a tall barrel stack.
func _behind_shots(scene: Node, player: Node2D, cam: Camera2D) -> void:
	var f2 = get_nodes_in_group("foeders")[1]
	var spots := [["sour_behind_foeder.png", f2.global_position + Vector2(10, -50), f2.global_position + Vector2(0, -20)]]
	var tall = null
	for r in get_nodes_in_group("barrel_pallets"):
		if tall == null or int(r.stack_count) > int(tall.stack_count):
			tall = r
	if tall:
		spots.append(["sour_behind_barrels.png", tall.global_position + Vector2(-8, -42), tall.global_position + Vector2(0, -40)])
	for sp in spots:
		for i in 45:
			player.global_position = sp[1]
			cam.global_position = sp[2]
			cam.zoom = Vector2(2.2, 2.2)
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(sp[0]))
