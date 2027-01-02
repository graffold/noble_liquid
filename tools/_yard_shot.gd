# Screenshots of the yard at midday (needs a window; never saves): the loading dock and the garage
# with a few cars, roof tanks on the brewery, and the dock again after the brewery has grown.
#   Godot --fixed-fps 60 --path . -s res://tools/_yard_shot.gd -- <out_dir> [grown | farm]
extends SceneTree

var _dir := ""
var _cam: Camera2D

func _initialize() -> void:
	_go()

func _go() -> void:
	await process_frame
	_dir = OS.get_cmdline_user_args()[0]
	var grid := root.get_node("SiteGrid")
	var dr := root.get_node("DeliveryRoutes")
	dr.owned_cars = ["Velvet Bubble", "Sky-Wagon", "Co-op", "Grand Outlaw", "Vector Aero", "SLIV"]
	dr.car_paint["Sky-Wagon"] = { "body": "3f7d6a" }
	root.get_node("TimeManager")._running = false
	root.get_node("TimeManager").hour = 12
	var cells := [Vector2i(5, -2), Vector2i(7, -2), Vector2i(9, 2), Vector2i(10, 2)]
	for c in cells:
		grid.retrofit_tank_roof("brewery", c)
	var RT = load("res://scripts/brewing/roof_tank.gd")      # not by name: it needs the autoloads
	var list: Array = []
	for i in 3:
		var at: Vector2 = grid.interior_cell_rect("brewery", cells[i]).get_center()
		var d := { "capacity_bbl": [400, 1000, 500][i], "footprint_tiles": [3.47, 5.47, 4.17][i], "position_x": at.x }
		d["position_y"] = at.y - RT.OUTLET["fv"] * RT.scale_of(d["footprint_tiles"]) - RT.HEADROOM
		list.append(d)
	root.get_node("SaveSystem")._pending_scene_data["fermentor_tanks"] = list.slice(0, 2)
	root.get_node("SaveSystem")._pending_scene_data["bright_tanks"] = [list[2]]
	var sc: Node = load("res://scenes/outside.tscn").instantiate()
	root.add_child(sc)
	current_scene = sc
	for i in 20:                     # drawn: the building and the cars take their 3D pictures now
		await process_frame
	for c in root.find_children("*", "CanvasLayer", true, false):
		c.hide()
	var pl := sc.find_child("Player", true, false) as Node2D
	pl.set_physics_process(false)
	pl.global_position = Vector2(760, 800)
	_cam = Camera2D.new()
	sc.add_child(_cam)
	if OS.get_cmdline_user_args().has("farm"):
		for i in 5:                  # one port stays empty: its lid
			load("res://scripts/brewing/cellar_slots.gd").buy(Vector2i.ZERO, i, "bbt" if i % 2 else "fv", [250, 500, 1000][i % 3])
		sc.get_node("World/TankFarmPlacer")._spawn_wing(Vector2(2300, -700))
		for c in root.find_children("*", "CanvasLayer", true, false):
			c.hide()
		await _shot("farm", Rect2(2150, -1000, 1200, 675))
		quit()
		return
	var only := OS.get_cmdline_user_args().slice(1)
	if only.has("grown"):
		await _grow(grid)
		quit()
		return
	await _shot("yard", Rect2(250, 330, 1920, 1080))
	await _shot("dock", Rect2(300, 330, 800, 450))
	await _shot("garage", Rect2(540, 860, 900, 506))
	await _shot("roof", Rect2(200, -1150, 2200, 1240))
	quit()

func _grow(grid: Node) -> void:
	for c in [Vector2i(5, 4), Vector2i(6, 4)]:
		grid.claim_square("brewery", c, "blank", "wood")
	for i in 16:
		await process_frame
	await _shot("dock_grown", Rect2(250, 330, 1100, 619))

func _shot(n: String, r: Rect2) -> void:
	for c in root.find_children("*", "CanvasModulate", true, false):
		c.hide()
	for i in 4:
		_cam.global_position = r.get_center()
		_cam.zoom = Vector2.ONE * (root.get_visible_rect().size.x / r.size.x)
		_cam.make_current()
		_cam.reset_smoothing()
		await process_frame
	root.get_texture().get_image().save_png(_dir.path_join(n + ".png"))
	print("saved ", n)
