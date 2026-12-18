# tools/_glass_loop_shot.gd — the taproom glass loop, end to end, with screenshots:
#   1 drinking  — 3 customers (bar stool + 2 at Table 2) with their pints draining
#   2 left      — glasses left behind (one half-full: "Not for me…")
#   3 carrying  — player picked them up (E at a glass → LooseGlassesView)
#   4 sink      — glass sink popup after tipping them in (beer dumped, dirty count)
# Read-only (never saves). Windowed:
#   godot --path . res://tools/_glass_loop_shot.tscn -- <out_dir>
extends Node

func _shot(dir: String, n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(n))
	print("saved ", n)

func _ready() -> void:
	var dir := "user://"
	if OS.get_cmdline_user_args().size() > 0:
		dir = OS.get_cmdline_user_args()[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 4
	ss.load_game()
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	if main.has_method("_apply_mode_lighting"):
		main._apply_mode_lighting(true)
	var fi = get_node("/root/FloorInventory")
	fi.loose_glasses.clear()
	fi.carried_glasses.clear()
	var dirty0: int = fi.total_dirty_glasses()
	var player := main.find_child("Player", true, false) as Node2D
	player.global_position = Vector2(1560, 150)
	for c in main.find_children("*", "Camera2D", true, false):
		(c as Camera2D).enabled = false
	var cam := Camera2D.new()
	cam.global_position = Vector2(1590, 290)
	cam.zoom = Vector2(3.0, 3.0)
	main.add_child(cam)
	cam.make_current()

	var look := {"glass_var": "shaker_pint", "real_key": "shaker_pint", "liquid_oz": 14.0, "foam_oz": 1.6,
		"capacity_oz": 16.0, "beer_color": Color(0.93, 0.62, 0.16), "glass_h": 300.0, "base_hw": 52.0, "top_hw": 66.0}
	var stout := look.duplicate()
	stout["beer_color"] = Color(0.12, 0.06, 0.03)
	stout["glass_var"] = "nonic_pint"
	stout["real_key"] = "nonic_pint"
	var pints := [
		{"glass_id": "shaker_pint", "srm": 6.0, "look": look, "beer_quality": 93.0},
		{"glass_id": "nonic_pint", "srm": 38.0, "look": stout, "beer_quality": 35.0},
		{"glass_id": "shaker_pint", "srm": 6.0, "look": look, "beer_quality": 62.0},
	]
	var seats := [Vector2(1572, 258), Vector2(1616, 340), Vector2(1684, 340)]
	var ends := [0.0, 0.55, 0.0]     # the stout drinker gives up with half left
	var cust_scene: PackedScene = load("res://scenes/taproom/customer_base.tscn")
	var custs: Array = []
	for i in 3:
		var c = cust_scene.instantiate()
		main.add_child(c)
		c.set_seat(seats[i], seats[i])
		c.global_position = seats[i]
		c._state = c.CustomerState.DRINKING
		c._show_drinking_glass(pints[i], 6.0, ends[i])
		custs.append(c)
	await tree.create_timer(2.5).timeout
	await _shot(dir, "glass_1_drinking.png")
	await tree.create_timer(4.0).timeout
	for i in 3:
		custs[i]._put_glass_down()
	custs[1]._float_text("Not for me…", Color(1.0, 0.6, 0.45))
	for c in custs:
		c.queue_free()
	await tree.create_timer(0.4).timeout
	print("loose glasses: ", fi.loose_glasses.size(), "  fracs: ", fi.loose_glasses.map(func(e): return snappedf(float(e["frac"]), 0.01)))
	await _shot(dir, "glass_2_left.png")
	print("lace rings per glass (q93 bar, q35 stout, q62 table): ", fi.loose_glasses.map(func(e): return (e["pint"].get("lace", []) as Array).size()))
	cam.global_position = Vector2(1640, 300)
	cam.zoom = Vector2(9.0, 9.0)
	await tree.create_timer(0.3).timeout
	await _shot(dir, "glass_2b_closeup_table.png")
	cam.global_position = Vector2(1580, 195)
	await tree.create_timer(0.3).timeout
	await _shot(dir, "glass_2c_closeup_bar.png")
	cam.global_position = Vector2(1590, 290)
	cam.zoom = Vector2(3.0, 3.0)

	# bus the table: stand by Table 2, press E (VIM → LooseGlassesView)
	player.global_position = Vector2(1650, 395)
	await tree.create_timer(0.3).timeout
	var lg = main.find_child("LooseGlasses", true, false)
	lg.interact_from_manager()
	player.global_position = Vector2(1575, 262)
	await tree.create_timer(0.2).timeout
	lg.interact_from_manager()
	player.global_position = Vector2(1600, 330)
	await tree.create_timer(0.3).timeout
	print("carried: ", fi.carried_glasses.size(), "  still loose: ", fi.loose_glasses.size())
	await _shot(dir, "glass_3_carrying.png")

	# tip them into the glass sink
	var sink = main.find_child("Dishwasher", true, false)
	var dw = sink.find_children("*", "Area2D", true, false).filter(func(a): return a.has_method("_open_popup"))
	if sink.has_method("_open_popup"):
		dw = [sink]
	print("sink node: ", dw)
	dw[0]._open_popup()
	await tree.create_timer(0.3).timeout
	print("carried after sink: ", fi.carried_glasses.size(), "  dirty: ", dirty0, " -> ", fi.total_dirty_glasses())
	await _shot(dir, "glass_4_sink.png")
	tree.quit()
