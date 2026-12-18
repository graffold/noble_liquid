# tools/_still_valley_shot.gd — screenshots of the mythical still (user 11-25):
# Theo's reveal in the cave, the rock valley from above (broken still, brush in
# the west gap), the broken still's menu, the fixed still's water/pump rows, and
# the valley with the gap cleared.
# Uses the "Taproom test" save, read-only (never saves).
#   godot --path . res://tools/_still_valley_shot.tscn -- <out.png>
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
	var out := "user://still_valley_shot.png"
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
	var ms = get_node("/root/MoonshineState")
	var lr = get_node("/root/LessonRunner")
	ms.reset()
	lr.completed.erase("theo_mythical_still")
	lr.completed.erase("theo_still_howto")
	# ── Theo's reveal, in the cave ─────────────────────────────────────────
	tree.change_scene_to_file("res://scenes/cave.tscn")
	await _wait(30)
	var cave := tree.current_scene
	cs.discover_spring()
	cave._on_spring_found()
	await _wait(30)
	await _shot(out.replace(".png", "_theo.png"))
	# skip the dialogue for the rest of the shots
	PortraitDialogue.set("visible", false)   # leave the coroutine parked; just hide it
	lr._running = ""
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	ms.still_found = true
	# ── the valley from above ──────────────────────────────────────────────
	tree.change_scene_to_file("res://scenes/forest.tscn")
	await _wait(60)
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	if player:
		player.global_position = Moonshine.CAVE_EXIT_POS + Moonshine.CAVE_EXIT_SPAWN_OFFSET
	var cams: Array = forest.find_children("*", "Camera2D", true, false)
	var cam: Camera2D = cams[0] if not cams.is_empty() else get_viewport().get_camera_2d()
	if cam:
		cam.make_current()
		cam.position_smoothing_enabled = false
	if cam:
		cam.reparent(forest)
		cam.global_position = Moonshine.STILL_POS + Vector2(-80, -40)
		cam.zoom = Vector2(0.45, 0.45)
		cam.limit_left = -10000; cam.limit_top = -10000; cam.limit_right = 20000; cam.limit_bottom = 20000
	await _wait(20)
	await _shot(out)
	# ── the broken still's menu ────────────────────────────────────────────
	var still = forest.find_child("MoonshineStill", true, false)
	still.interact_from_manager()
	await _wait(10)
	await _shot(out.replace(".png", "_broken.png"))
	still._close()
	# ── fixed, piped, pump in ──────────────────────────────────────────────
	ms.still_fixed = true
	ms.cave_water_piped = true
	ms.cave_pump = true
	ms.cave_pump_charge = 70.0
	ms.changed.emit()
	still.interact_from_manager()
	await _wait(10)
	await _shot(out.replace(".png", "_fixed.png"))
	still._close()
	# ── the gap: choked with brush, then cleared ───────────────────────────
	if cam:
		cam.global_position = Moonshine.valley_gap_pos() + Vector2(60, 0)
		cam.zoom = Vector2(0.9, 0.9)
	await _wait(20)
	await _shot(out.replace(".png", "_brush.png"))
	ms.valley_opened = true
	ms.changed.emit()
	await _wait(20)
	await _shot(out.replace(".png", "_gap.png"))
	get_tree().quit()
