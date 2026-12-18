# tools/_wear_shot.gd — walk-worn tracks in the forest: bent grass → trampled →
# dirt → gravel / boardwalk, snow prints, and the T menu. Read-only.
#   godot --path . res://tools/_wear_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://wear.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	var ts = get_node("/root/TrailState")
	ts.reset()
	get_node("/root/WeatherManager").condition = 1
	# five strips heading east from near the door: bent, trampled, dirt, gravel, boardwalk
	var base := Vector2(700, 5250)
	var passes := [1, 4, 8, 8, 8]
	for row in 5:
		for n in passes[row]:
			for i in 61:
				ts.walk(base + Vector2(i * 10.0, row * 90.0), Vector2.RIGHT)
	ts.get_node("/root/CraftingInventory").add("gravel", 200)
	ts.get_node("/root/CraftingInventory").add("oak_wood", 200)
	ts.surface_track(base + Vector2(300, 270), "gravel")
	ts.surface_track(base + Vector2(300, 360), "boardwalk")
	for i in 14:
		ts.snow_prints.append([base.x + 680 + i * 26.0, base.y + 40 + sin(i * 0.7) * 30.0, 0])
	ts.wear_changed.emit()
	tree.change_scene_to_file("res://scenes/forest.tscn")
	for i in range(60):
		await tree.process_frame
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	player.global_position = base + Vector2(330, 185)
	var cam := get_viewport().get_camera_2d()
	if cam:
		cam.zoom = Vector2(1.0, 1.0)
	for i in range(30):
		await tree.process_frame
	await _shot(out)
	var ev := InputEventAction.new()
	ev.action = "track_menu"
	ev.pressed = true
	forest._unhandled_input(ev)
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_menu.png"))
	get_tree().quit()
