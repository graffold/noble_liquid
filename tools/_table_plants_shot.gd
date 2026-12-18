# tools/_table_plants_shot.gd — potted plants on the taproom tables + the bar top between
# seats (TablePlants, 12-03). Loads the "Taproom test" save (slot index 4) READ-ONLY,
# pots a plant on every table and on a few bar gaps, shoots the open taproom (wide +
# close-ups), the closed view, and the Decorate screen's spot menu.
# Windowed:  godot --path . res://tools/_table_plants_shot.tscn -- <out_dir>
extends Node

const SLOT := 4
var _out := "user://"

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1          # never write the test save
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var fp = get_node("/root/ForestPlants")
	for pid in fp.ORDER:
		fp.give(pid, 3)
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := tree.current_scene
	var room := main.get_node("World/Taproom") as Node2D
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as CharacterBody2D

	var spots: Array = TablePlants.spots(room)
	print("spots: ", spots.size())
	var pick := ["sword_fern", "purple_wanderer", "blue_hosta", "red_coral", "midnight_fern", "variegated_ivy",
			"copper_sedge", "ghost_moss", "golden_fern", "plum_coral", "painted_fern", "cushion_moss"]
	var tp := {}
	var i := 0
	for s in spots:
		if str(s["kind"]) == "bar" and i % 2 == 1:
			i += 1
			continue
		tp[str(s["id"])] = {"plant": pick[i % pick.size()], "pot": "white" if i % 3 == 1 else "terracotta"}
		print("  ", s["id"], " ", s["label"], " → ", pick[i % pick.size()])
		i += 1
	var hang_pick := ["sword_fern", "variegated_ivy", "painted_fern", "purple_wanderer", "midnight_fern", "golden_fern", "forest_ivy", "plum_coral"]
	var j := 0
	for s in TablePlants.spots(room, true):
		if str(s["id"]) in ["hang:table:Table2", "hang:table:Table4"] or (str(s["id"]).begins_with("hang:bar") and j % 2 == 1):
			j += 1
			continue
		tp[str(s["id"])] = {"plant": hang_pick[j % hang_pick.size()], "pot": "macrame" if j % 2 == 0 else "rattan"}
		print("  ", s["id"], " ", s["label"], " → ", hang_pick[j % hang_pick.size()])
		j += 1
	gm.taproom_table_plants = tp
	gm.table_plants_changed.emit()

	player.global_position = room.to_global(Vector2(1650, 420))
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.3)
	var tl = main.get_node("World/TaproomLights")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	await _wait(1.0)
	player.global_position = room.to_global(Vector2(1650, 420))
	pm.camera.reset_smoothing()
	await _frames(25)
	await _shot("tp_open_wide.png")
	var cam := get_viewport().get_camera_2d()
	var z0: Vector2 = cam.zoom
	cam.zoom = z0 * 2.5
	for f in [["tp_open_bar.png", Vector2(1600, 300)], ["tp_open_tables_a.png", Vector2(1570, 360)], ["tp_open_tables_b.png", Vector2(1650, 520)]]:
		player.global_position = room.to_global(f[1])
		pm.camera.reset_smoothing()
		await _frames(25)
		await _shot(str(f[0]))
	cam.zoom = z0

	var ed := WallDecorEditor.open(main)
	await _frames(20)
	ed._open_spot_menu()
	await _frames(10)
	await _shot("tp_spot_menu.png")
	ed._open_spot_menu(true)
	await _frames(10)
	await _shot("tp_hang_menu.png")
	ed._open_spot(str(spots[0]["id"]), str(spots[0]["label"]))
	await _frames(10)
	await _shot("tp_spot_edit.png")
	ed._close_popup()
	ed._close()
	await _frames(5)

	gm.leave_taproom()
	await _wait(TaproomView.SWING_SEC + 1.0)
	player.global_position = room.to_global(Vector2(1650, 420))
	pm.camera.reset_smoothing()
	await _frames(25)
	cam = get_viewport().get_camera_2d()
	cam.zoom = cam.zoom * 2.0
	await _frames(10)
	await _shot("tp_closed.png")
	print("SHOTS DONE")
	tree.quit()
