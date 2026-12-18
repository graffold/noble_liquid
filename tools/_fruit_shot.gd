# tools/_fruit_shot.gd — seasonal fruit patches (user 11-26): the forest in
# spring (blossoms + spring fruit) and summer with the player beside a fruiting
# bush showing the quarter-pick prompt; then the greenhouse beds. Never saves.
#   godot --path . res://tools/_fruit_shot.tscn -- <out.png>
extends Node

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://fruit.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	var tm = get_node("/root/TimeManager")
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	for season in [FruitDB.SPRING, FruitDB.SUMMER]:
		tm.month = [2, 5, 8, 11][season]
		tm.current_season = season
		tree.change_scene_to_file("res://scenes/forest.tscn")
		for i in 40:
			await tree.process_frame
		var forest := tree.current_scene
		var player := forest.find_child("Player", true, false) as Node2D
		var cam: Camera2D = forest.find_children("*", "Camera2D", true, false)[0]
		cam.position_smoothing_enabled = false
		# stand by the in-season patch with the most patches around it
		var best: Node2D = null
		var best_n := -1
		var patches: Array = forest.find_children("Forage*", "Area2D", true, false).filter(func(n): return n.is_patch() and n.in_season())
		for p in patches:
			var c := 0
			for q in forest.find_children("Forage*", "Area2D", true, false):
				if q.global_position.distance_to(p.global_position) < 380.0:
					c += 1
			if c > best_n:
				best_n = c
				best = p
		if best:
			player.global_position = best.global_position + Vector2(0, 6)
			for i in 12:
				await tree.process_frame
			if season == FruitDB.SUMMER:
				best.interact_from_manager()
			for i in 6:
				await tree.process_frame
		await _shot(out.replace(".png", "_%s.png" % FruitDB.SEASON_NAMES[season]))
		if season == FruitDB.SUMMER:
			var vols: Array = forest.find_children("Volunteer*", "Area2D", true, false)
			if not vols.is_empty():
				player.global_position = vols[0].global_position + Vector2(0, 6)
				for i in 14:
					await tree.process_frame
				await _shot(out.replace(".png", "_volunteer.png"))
	var gs = get_node("/root/GreenhouseState")
	gs.reset()
	get_node("/root/EconomyManager").add_money(2000.0)
	var today: int = int(tm.total_day_count())
	get_node("/root/CraftingInventory").add("sapling_apricot", 1)
	for i in 5:
		var k: String = ["sugarcane", "banana", "orange", "pineapple", "mango", "fig"][i]
		gs.plant(i, k)
		gs.beds[i].planted = today - (30 if i % 2 == 0 else 3)
	tree.change_scene_to_file("res://scenes/hop_nursery.tscn")
	for i in 20:
		await tree.process_frame
	await _shot(out.replace(".png", "_greenhouse.png"))
	tree.current_scene.find_children("Bed*", "Area2D", true, false)[5].open_menu()
	for i in 6:
		await tree.process_frame
	await _shot(out.replace(".png", "_greenhouse_menu.png"))
	tree.quit()
