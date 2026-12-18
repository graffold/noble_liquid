# tools/_still_hollow_shot.gd — the still's mountain hollow (user 12-02): from
# high up, the ravine + rockfall from the forest side, and the path once it's
# cleared. Uses the "Taproom test" save, read-only (never saves).
#   godot --path . res://tools/_still_hollow_shot.tscn -- <out_dir>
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
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	var ms = get_node("/root/MoonshineState")
	var lr = get_node("/root/LessonRunner")
	ms.reset()
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	ms.still_found = true
	tree.change_scene_to_file("res://scenes/forest.tscn")
	await _wait(60)
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	var cams: Array = forest.find_children("*", "Camera2D", true, false)
	var cam: Camera2D = cams[0] if not cams.is_empty() else get_viewport().get_camera_2d()
	cam.make_current()
	cam.position_smoothing_enabled = false
	cam.reparent(forest)
	cam.limit_left = -10000; cam.limit_top = -10000; cam.limit_right = 20000; cam.limit_bottom = 20000
	# 1 — the whole hollow from high up
	if player:
		player.global_position = Moonshine.STILL_POS + Vector2(60, 80)
	cam.global_position = Moonshine.STILL_POS + Vector2(-500, -100)
	cam.zoom = Vector2(0.27, 0.27)
	await _wait(20)
	await _shot(out.path_join("hollow_overview.png"))
	# 2 — up the ravine from the forest side, at the rockfall
	var gp: Vector2 = Moonshine.valley_gap_pos()
	if player:
		player.global_position = gp + Vector2(-170, 0)
	cam.global_position = gp + Vector2(-120, 0)
	cam.zoom = Vector2(1.0, 1.0)
	await _wait(20)
	await _shot(out.path_join("hollow_ravine_outside.png"))
	# 3 — cleared from the still side
	ms.valley_opened = true
	ms.changed.emit()
	cam.global_position = Moonshine.STILL_POS + Vector2(-260, 0)
	cam.zoom = Vector2(0.5, 0.5)
	await _wait(20)
	await _shot(out.path_join("hollow_cleared.png"))
	# 4 — climbing the south lookout trail, then standing on the lookout
	if player:
		player.global_position = Vector2(870, 5380)
	cam.global_position = Vector2(880, 5450)
	cam.zoom = Vector2(0.8, 0.8)
	await _wait(20)
	await _shot(out.path_join("mtn_trail.png"))
	get_tree().quit()
