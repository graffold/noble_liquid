# tools/_cave_water_shot.gd — screenshots of the cave's secret limestone spring:
# the old pipe up the crawlway to the back exit (cave, front view depth 0), the
# Deepstone Dark spring pool (depth 3), the forest back exit beside the still
# with the cave pipe hooked up, and the still's menu.
# Uses the "Taproom test" save, read-only (never saves).
#   godot --path . res://tools/_cave_water_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _wait(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _ready() -> void:
	var out := "user://cave_water_shot.png"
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
	var cs = get_node("/root/CaveState")
	cs.discover_spring()
	var ms = get_node("/root/MoonshineState")
	# ── cave: crawlway + back exit ─────────────────────────────────────────
	tree.change_scene_to_file("res://scenes/cave.tscn")
	await _wait(40)
	var cave := tree.current_scene
	var player := cave.find_child("Player", true, false) as Node2D
	var cam := get_viewport().get_camera_2d()
	if player:
		player.global_position = cave.back_exit_spawn() + Vector2(0, 256)
	if cam:
		cam.zoom = Vector2(0.9, 0.9)
	await _wait(20)
	await _shot(out)
	# ── the spring itself (front view at its depth) ────────────────────────
	cave._fixed_depth = cs.SPRING_CELL.z
	cave._paint_all()
	cave._refresh_spring_features()
	if player:
		player.global_position = cave.uv_to_world_center(Vector2i(cs.SPRING_CELL.x - 1, cs.SPRING_CELL.y))
	await _wait(20)
	await _shot(out.replace(".png", "_spring.png"))
	# ── forest: back exit beside the still, cave water hooked up ───────────
	ms.cave_water_piped = true
	tree.change_scene_to_file("res://scenes/forest.tscn")
	await _wait(60)
	var forest := tree.current_scene
	var fplayer := forest.find_child("Player", true, false) as Node2D
	if fplayer:
		fplayer.global_position = Moonshine.CAVE_EXIT_POS + Moonshine.CAVE_EXIT_SPAWN_OFFSET + Vector2(40, 40)
	cam = get_viewport().get_camera_2d()
	if cam:
		cam.zoom = Vector2(1.2, 1.2)
	await _wait(20)
	await _shot(out.replace(".png", "_forest.png"))
	var still = forest.find_child("MoonshineStill", true, false)
	if still:
		still.interact_from_manager()
		await _wait(10)
		await _shot(out.replace(".png", "_still.png"))
	get_tree().quit()
