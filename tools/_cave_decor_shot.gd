# tools/_cave_decor_shot.gd — screenshots of the cave stone & copper taproom decor (Blender
# art from tools/blender/build_cave_decor_assets.py): each bar top (copper, slate, marble,
# cave rock mosaic) on the counter with the quartz/copper accents, a wider serving station, a longer counter, the
# closed (side) view and the catalog screen. Loads the "Taproom test" save (slot index 4)
# READ-ONLY (make it first with tools/make_taproom_save.gd).
#   godot --path . --resolution 1600x900 res://tools/_cave_decor_shot.tscn -- <out_dir>
extends Node

const SLOT := 4
const TOPS := ["hammered_copper_bar_top", "slate_copper_inlay_bar_top", "veined_cave_marble_flight_rail", "cave_rock_mosaic"]
var _out := "user://"
var _fails := 0

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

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
	gm.taproom_cave_decor = []
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := tree.current_scene
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as CharacterBody2D
	var view := main.get_node_or_null("World/Taproom/TaproomBarArt/CaveTaproomDecorView") as CaveTaproomDecorView
	_check("view lives in the bar art (turns with the room)", view != null)
	var bar := main.get_node("World/Taproom/TaproomBarArt/BarSprite")
	_check("view draws right after the bar sprite", view != null and view.get_index() == bar.get_index() + 1)
	var counter := main.get_node("World/Taproom/BarCounter") as Node2D

	# rules: one top at a time
	gm.taproom_cave_decor = ["hammered_copper_bar_top"]
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		for mat in ["slate", "copper", "marble", "quartz", "quartz_crystal", "limestone"]:
			inv.add(mat, 50)
	var why := CaveTaproomDecor.craft_and_place("slate_copper_inlay_bar_top")
	_check("a second bar top is refused", why.begins_with("The bar has one top"), why)
	_check("slot lookup", CaveTaproomDecor.placed_in_slot("bar_top") == "hammered_copper_bar_top")
	why = CaveTaproomDecor.craft_and_place("cave_rock_mosaic")
	_check("the mosaic is a bar top too (one at a time)", why.begins_with("The bar has one top"), why)

	player.global_position = Vector2(1650, 330)
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.3)
	var tl = main.get_node("World/TaproomLights")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	await _wait(1.5)
	player.global_position = counter.global_position + Vector2(-120, 60)
	pm.camera.reset_smoothing()
	gm.taproom_cave_decor = []
	gm.cave_decor_changed.emit()
	await _frames(25)
	await _shot("open_00_plain_bar.png")
	for id in TOPS:
		gm.taproom_cave_decor = [id, "raw_quartz_copper_accents"]
		gm.cave_decor_changed.emit()
		await _frames(20)
		await _shot("open_%s.png" % id)
	# a wider serving station still shows over the top
	var slots0: int = gm.serving_slots
	gm.serving_slots = 3                   # its setter tells the station + the decor
	await _frames(20)
	await _shot("open_station_3_slots.png")
	gm.serving_slots = slots0
	# a different counter length: the top + runner follow the counter itself (here its
	# Visual rect is cut 120 px shorter on the left, in memory only)
	var vis := counter.get_node("Visual") as ColorRect
	var p0 := vis.position
	var s0 := vis.size
	vis.position.x += 120.0
	vis.size.x -= 120.0
	view.refresh()
	await _frames(20)
	await _shot("open_shorter_bar.png")
	vis.position = p0
	vis.size = s0
	view.refresh()

	# closed view: the room turns back, the counter runs down the screen
	gm.taproom_cave_decor = ["cave_rock_mosaic", "raw_quartz_copper_accents"]
	gm.cave_decor_changed.emit()
	gm.leave_taproom()
	await _wait(TaproomView.DIM_IN_SEC + TaproomView.SWING_SEC + TaproomView.LIGHTS_UP_SEC + 0.6)
	player.global_position = counter.global_position + Vector2(80, 0)
	pm.camera.reset_smoothing()
	await _frames(30)
	await _shot("closed_mosaic.png")
	gm.taproom_cave_decor = ["hammered_copper_bar_top", "raw_quartz_copper_accents"]
	gm.cave_decor_changed.emit()
	await _frames(20)
	await _shot("closed_copper.png")

	gm.taproom_cave_decor = ["cave_rock_mosaic"]
	CaveDecorCatalog.open(main)
	await _frames(30)
	await _shot("catalog.png")
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()
