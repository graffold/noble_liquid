# tools/_forest_z_shot.gd — the player stands ON ground art (a water spring, the
# cleared path into the still valley, a trail) and should draw over it (user
# 11-26: "walks under the path and the water sources"). Never saves.
#   godot --path . res://tools/_forest_z_shot.tscn -- <out.png>
extends Node

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://forest_z.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var ms = get_node("/root/MoonshineState")
	var cs = get_node("/root/CaveState")
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242})
	cs.discover_spring()
	ms.reset()
	ms.still_found = true
	ms.valley_opened = true
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/forest.tscn")
	for i in 40:
		await tree.process_frame
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	var cam: Camera2D = forest.find_children("*", "Camera2D", true, false)[0]
	cam.position_smoothing_enabled = false
	var spring: Node2D = null
	for n in forest.find_children("*", "Area2D", true, false):
		if n.get_script() and str(n.get_script().resource_path).ends_with("water_spring.gd"):
			spring = n
			break
	var spots := [["spring", spring.global_position if spring else Vector2(800, 800)],
			["path", Moonshine.valley_gap_pos() + Vector2(-40, 0)],
			["hatch", Moonshine.CAVE_EXIT_POS + Vector2(-120, -20)]]
	for s in spots:
		player.global_position = s[1]
		for i in 12:
			await tree.process_frame
		await _shot(out.replace(".png", "_%s.png" % s[0]))
	tree.quit()
