# tools/_plant_decor_shot.gd — forest plants + wood mosaics on the taproom back wall
# (12-03). Loads the "Taproom test" save (slot index 4) READ-ONLY (active_slot = -1),
# hangs baskets / planters / floor pots / a living wall / mosaics, shoots the open
# taproom + the Decorate screen, then walks the forest to a few plant patches.
# Windowed:  godot --path . res://tools/_plant_decor_shot.tscn -- <out_dir>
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
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as CharacterBody2D

	var ed0 := WallDecorEditor.new()       # only for its rules
	ed0._blocked = WallDecorEditor.blocked_rects(main)
	var deco: Array = []
	var specs := [
		["mosaic", {"pattern": "rounds", "wood": "mixed", "shape": "wide", "size": 1.6}, 1480.0, 82.0],
		["plant", {"plant": "sword_fern", "holder": "basket"}, 1420.0, 92.0],
		["plant", {"plant": "purple_wanderer", "holder": "basket"}, 1560.0, 96.0],
		["plant", {"plant": "golden_fern", "holder": "pot", "finish": "terracotta"}, 1640.0, 0.0],
		["greenwall", {"moss": "cushion_moss", "accents": ["painted_fern", "variegated_ivy", "red_coral", "midnight_fern", "forest_ivy", "plum_coral"], "size": 1.4}, 1960.0, 76.0],
		["plant", {"plant": "variegated_ivy", "holder": "planter"}, 2120.0, 92.0],
		["mosaic", {"pattern": "chevron", "wood": "oak", "shape": "tall", "size": 1.0}, 2230.0, 70.0],
		["mosaic", {"pattern": "endgrain", "wood": "cherry", "shape": "round", "size": 0.9}, 2340.0, 74.0],
		["plant", {"plant": "blue_hosta", "holder": "pot", "finish": "white"}, 2420.0, 0.0],
		["plant", {"plant": "copper_sedge", "holder": "pot", "finish": "terracotta"}, 2480.0, 0.0],
		["greenwall", {"moss": "ghost_moss", "accents": ["sword_fern", "purple_wanderer"], "size": 0.8}, 1800.0, 96.0],
	]
	for s in specs:
		var it := TaproomWallDecor.new_item(str(s[0]))
		for k in s[1]:
			it[k] = s[1][k]
		it["day"] = -100
		it["x"] = s[2]
		it["h"] = s[3]
		ed0._free_move(it, 0.0, 0.0)
		if not ed0._valid(it):
			ed0._place_free(it, float(s[2]))
		print("piece %s x %.0f h %.0f valid %s" % [str(s[0]), float(it["x"]), float(it["h"]), str(ed0._valid(it))])
		deco.append(it)
	ed0.free()
	gm.taproom_wall_decor = deco
	gm.wall_decor_changed.emit()

	player.global_position = Vector2(1650, 330)
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.3)
	var tl = main.get_node("World/TaproomLights")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	await _wait(1.0)
	for p in [Vector2(1900, 150), Vector2(1900, 420), Vector2(1900, 700)]:
		player.global_position = p
		pm.camera.reset_smoothing()
		await _frames(25)
		await _shot("plants_open_%d.png" % int(p.y))
	var cam := get_viewport().get_camera_2d()
	var z0: Vector2 = cam.zoom
	cam.zoom = z0 * 2.0
	for p in [Vector2(1900, 300), Vector2(1900, 560)]:
		player.global_position = p
		pm.camera.reset_smoothing()
		await _frames(25)
		await _shot("plants_zoom_%d.png" % int(p.y))
	cam.zoom = z0

	var eco = get_node("/root/EconomyManager")
	eco.money = maxf(float(eco.money), 1000.0)
	var ed := WallDecorEditor.open(main)
	await _frames(30)
	ed._select(4)
	await _frames(10)
	await _shot("plants_editor.png")
	ed._open_add_menu()
	await _frames(10)
	await _shot("plants_add_menu.png")
	ed._open_plant_menu(-1)
	await _frames(10)
	await _shot("plants_pick.png")
	ed._open_mosaic_menu()
	await _frames(10)
	await _shot("plants_mosaic_menu.png")
	# (12-08) the menu shows a preview of the mosaic before you make it
	var pv: Control = null
	for n in ed._popup.find_children("*", "Control", true, false):
		if n.get_script() != null and n.has_method("_draw") and "it" in n:
			pv = n
	print("CHECK %s mosaic menu has a preview" % ("PASS" if pv != null else "FAIL"))
	if pv:
		pv.it["shape"] = "round"
		pv.it["wood"] = "cherry"
		pv.it["pattern"] = "endgrain"
		pv.queue_redraw()
		await _frames(5)
		await _shot("plants_mosaic_preview_round.png")
	ed._close_popup()
	ed._close()
	await _frames(5)
	gm.leave_taproom()
	await _wait(1.0)

	# ── the forest ──
	get_node("/root/TimeManager").current_season = 2      # summer: everything in leaf
	tree.change_scene_to_file("res://scenes/forest.tscn")
	await _frames(120)
	var forest := tree.current_scene
	var layer = forest.get_node_or_null("World/ForestLife")
	var fplayer := forest.get_node_or_null("World/Player") as Node2D
	if layer and fplayer:
		var want := ["sword_fern", "golden_fern", "purple_wanderer", "midnight_fern"]
		for pid in want:
			for id in layer.plants:
				var n = layer.plants[id]
				if str(n.pid) == pid:
					fplayer.global_position = n.global_position + Vector2(-50, 30)
					var fc := forest.get_viewport().get_camera_2d()
					if fc:
						fc.reset_smoothing()
					await _frames(30)
					await _shot("forest_%s.png" % pid)
					break
	else:
		print("forest layer/player not found")
	print("SHOTS DONE")
	tree.quit()
