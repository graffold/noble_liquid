# Malt storage review shots (needs a window or xvfb): the floor, the storage menu, the weighing
# screen, the silo yard and its menu.
#   Godot --fixed-fps 60 --path . -s res://tools/_malt_storage_shot.gd -- <dir>
extends SceneTree

var _dir := "user://"

func _initialize() -> void:
	if not OS.get_cmdline_user_args().is_empty():
		_dir = OS.get_cmdline_user_args()[0] + "/"
	root.size = Vector2i(1280, 720)
	_go.call_deferred()

func _frames(n: int) -> void:
	RenderingServer.render_loop_enabled = false     # only the shots need drawing (run with --fixed-fps 60)
	for i in n:
		await process_frame

func _open(scene: String) -> void:
	change_scene_to_file(scene)
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	await _frames(3)

func _shot(n: String) -> void:
	await _frames(6)
	RenderingServer.render_loop_enabled = true
	for i in 4:
		await process_frame
	root.get_texture().get_image().save_png(_dir + n + ".png")
	print("[shot] " + n)

func _camera(at: Vector2, zoom: float) -> void:
	var cam := Camera2D.new()
	cam.zoom = Vector2.ONE * zoom
	current_scene.add_child(cam)
	cam.global_position = at
	cam.make_current()

func _go() -> void:
	await process_frame
	root.get_node("SaveSystem").active_slot = -1
	var fm := root.get_node("FixtureMover")
	var store := root.get_node("MaltStorage")
	var inv := root.get_node("IngredientInventory")
	await _open("res://scenes/main.tscn")
	root.get_node("TimeManager").spend_minutes(360)     # 6 AM to noon, so white reads as white
	_camera(Vector2(610, 250), 2.6)
	current_scene.find_child("Player", true, false).global_position = Vector2(690, 380)
	await _shot("floor-new-game")
	inv.two_row_lbs = 3000.0
	inv.munich_lbs = 700.0
	inv.black_patent_lbs = 500.0
	inv.inventory_changed.emit()
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	Gear.put(self, "malt_pallet", Vector2(760, 200), false)
	Gear.put(self, "malt_pallet", Vector2(760, 290), false)
	Gear.put(self, "malt_bins", Vector2(500, 330), false)
	Gear.put(self, "malt_rack", Vector2(590, 395), false)
	for v in ["two_row_lbs", "black_patent_lbs", "munich_lbs"]:
		store.set_sealed(v, true)
	await _shot("floor-more-storage")
	root.get_node("TimeManager").month += 3
	var spot = current_scene.find_child("MaltStagingInteraction", true, false)
	spot._open_staging_info()
	await _shot("storage-menu")
	for c in root.find_children("MaltStagingPanel", "", true, false):
		c.queue_free()
	await _frames(4)
	paused = false
	var game = load("res://scripts/brewing/weigh_grain_minigame.gd").new()
	current_scene.add_child(game)
	game.start([{"grain_name": "C-60", "weight_lbs": 18.0, "is_base": false},
		{"grain_name": "Black Patent", "weight_lbs": 26.0, "is_base": false}], false, "Shot Red", 5)
	game._on_grain_selected(0)
	if game._phase == 0:
		game._begin_weigh_phases()
	game._current_pour_speed = 8.0
	game._pour_button_held = true
	RenderingServer.render_loop_enabled = true
	while game._bucket_lbs < 12.0:
		await process_frame
	await _shot("weighing")
	game._pour_button_held = false
	game._on_close()
	var sm = root.get_node("SiloManager")
	sm.silos = []
	for s in ["small", "medium", "large", "small", "medium", "large", "small", "large"]:
		sm._add(s)
	sm.fill(sm.silos[0]["id"], "two_row_lbs", 21000.0)
	sm.fill(sm.silos[2]["id"], "munich_lbs", 120000.0)
	await _open("res://scenes/outside.tscn")
	RenderingServer.render_loop_enabled = true       # the barn paints itself over a few drawn frames
	for i in 15:
		await process_frame
	_camera(Vector2(330, 60), 0.9)
	await _shot("silos")
	_camera(Vector2(300, 260), 2.0)
	await _shot("silos-near")
	current_scene.find_child("SiloYard", true, false)._open_menu()
	await _shot("silo-menu")
	quit()
