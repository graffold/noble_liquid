# tools/_finds_shot.gd — living forest step 3 (12-02): the finds, a windfall across a
# trail and the beaver's dam. Uses the "Taproom test" save,
# read-only (nothing is saved).
#   godot --path . res://tools/_finds_shot.tscn -- <out_dir>
extends Node

const SLOT := 4

func _wait(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	get_node("/root/TimeManager").current_season = 2
	var fl = get_node("/root/ForestLife")
	var today: int = fl.today()
	fl.dam_start = today - 10
	fl.pending_storms = [{"day": today - 1}]
	# a trunk down across a trail, near its middle
	var tid: String = str(Trails.TRAILS.keys()[0])
	var path: Array = Trails.TRAILS[tid].path
	var tp: Vector2 = path[path.size() / 2]
	var a := tp + Vector2(-55, -25)
	fl.windfalls.append({"id": "wf_shot", "tree": "", "x": a.x, "y": a.y, "ang": 0.35, "species": "Oak", "wood": "oak_wood", "n": 8,
			"day": today - 1, "blocks": fl.blocks_trail(a, a + Vector2.from_angle(0.35) * fl.WINDFALL_LEN)})
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/forest.tscn")
	await _wait(60)
	var forest := tree.current_scene
	var world := forest.find_child("World", false, false)
	var player := forest.find_child("Player", true, false) as Node2D
	var cams: Array = forest.find_children("*", "Camera2D", true, false)
	var cam: Camera2D = cams[0] if not cams.is_empty() else get_viewport().get_camera_2d()
	cam.make_current()
	cam.position_smoothing_enabled = false
	cam.reparent(forest)
	cam.limit_left = -10000; cam.limit_top = -10000; cam.limit_right = 20000; cam.limit_bottom = 20000
	var layer: ForestLifeLayer = world.get_node("ForestLife")
	var shots := []
	var mc: Vector2 = (fl.find_pos("old_mine") + fl.find_pos("og_camp")) * 0.5
	shots.append(["camp_mine", mc, 1.1])
	shots.append(["marker", fl.find_pos("og_marker"), 1.6])
	shots.append(["hop", fl.find_pos("hop_glade"), 1.6])
	shots.append(["hive", fl.find_pos("hive_old"), 1.4])
	shots.append(["stand", fl.find_pos("stand"), 1.2])
	shots.append(["orchard", fl.find_pos("orchard"), 1.1])
	shots.append(["dam", fl.dam_site().pos, 1.0])
	shots.append(["windfall_trail", a, 1.3])
	for k in layer.windfall_nodes:
		if str(k) != "wf_shot":
			shots.append(["windfall_storm", (layer.windfall_nodes[k] as Node2D).global_position, 1.3])
			break
	for s in shots:
		var at: Vector2 = s[1]
		if player:
			player.global_position = at + Vector2(0, 330)
		cam.global_position = at
		cam.zoom = Vector2(s[2], s[2])
		await _wait(20)
		await _shot(out.path_join("finds_%s.png" % s[0]))
		print("[finds shot] ", s[0], " at ", at)
	get_tree().quit()
