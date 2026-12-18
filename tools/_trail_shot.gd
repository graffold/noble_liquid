# tools/_trail_shot.gd — screenshots of the forest trails: a zoomed-out overview
# of the whole forest, a close look at the farm trail (connector path, hidden
# fridge with litter + trash cans, the Haze Hollow spring), and a spot's menu.
# Uses the "Taproom test" save, read-only (never saves).
#   godot --path . res://tools/_trail_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://trail_shot.png"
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
	ts.connected = {"farm": true}
	ts.stops["farm_creek"] = ts._new_stop("farm_creek")
	ts.stops["farm_creek"]["fridge"] = {"Hoppy Trail": {"cans": 30, "q": 82.0}}
	ts.stops["farm_creek"]["trash_cans"] = 2
	ts.stops["farm_creek"]["trash"] = 60
	ts.stops["farm_creek"]["litter"] = 7
	ts.stops["farm_creek"]["cash"] = 23.5
	ts.stops["farm_creek"]["ranger_known"] = true
	ts.stops["farm_creek"]["last_served"] = 9
	ts.carried = {"Hoppy Trail": {"cans": 24, "q": 82.0}}
	tree.change_scene_to_file("res://scenes/forest.tscn")
	for i in range(60):
		await tree.process_frame
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	var cam := get_viewport().get_camera_2d()
	# overview
	if cam:
		cam.reparent(forest)
		cam.global_position = Vector2(4890, 3000)
		cam.zoom = Vector2(0.12, 0.12)
		cam.limit_left = -10000; cam.limit_top = -10000; cam.limit_right = 10000; cam.limit_bottom = 10000
	for i in range(20):
		await tree.process_frame
	await _shot(out)
	# farm trail close-up
	if cam:
		cam.global_position = Vector2(1200, 3950)
		cam.zoom = Vector2(0.8, 0.8)
	if player:
		player.global_position = Vector2(1300, 3740)
	for i in range(20):
		await tree.process_frame
	await _shot(out.replace(".png", "_farm.png"))
	var spot = forest.find_child("TrailSpot_farm_creek", true, false)
	spot.open_menu()
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_menu.png"))
	spot._close()
	var th = forest.find_child("Trailhead_national", true, false)
	th.open_menu()
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_trailhead.png"))
	get_tree().quit()
