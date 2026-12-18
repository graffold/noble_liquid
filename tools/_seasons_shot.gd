# tools/_seasons_shot.gd — cave seasons shots (cavern bloom at peak, a flooded
# spring channel, the frozen waterfall, the Cave Log + a plate). Never saves.
#   godot --path . res://tools/_seasons_shot.tscn -- <out_dir>
extends Node

func _shot(path: String) -> void:
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func _set_day(tm, total_day: int) -> void:
	var doy: int = posmod(total_day - 1, 364)
	tm.year = (total_day - 1) / 364 + 1
	tm.month = doy / 28 + 1
	tm.day = doy % 28 + 1

func _go(ctrl, cs, cell: Vector3i) -> void:
	ctrl._set_floor(cell.y, cell)
	var cam: Camera2D = get_viewport().get_camera_2d()
	if cam:
		cam.reset_smoothing()

func _ready() -> void:
	var out := "user://"
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	var tree := get_tree()
	var cs = get_node("/root/CaveState")
	var sea = get_node("/root/CaveSeasons")
	var tm = get_node("/root/TimeManager")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	sea.reset()
	await tree.process_frame
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await tree.process_frame
	tree.paused = false
	var ctrl = tree.current_scene
	# 1) a cavern at its peak, found
	var cid := -1
	for c in cs._cavern_defs():
		if int(c.row) == cs.ENTRY_ROW:
			cid = int(c.id)
			break
	var cav: Dictionary = cs._cavern_defs()[cid]
	cs._cavern_discovered[cid] = true
	_set_day(tm, int(sea.strain(cid).peak_day))
	_go(ctrl, cs, cav.cells[cav.cells.size() / 2])
	await _shot(out.path_join("season_bloom_peak.png"))
	_set_day(tm, int(sea.strain(cid).peak_day) + 180)
	_go(ctrl, cs, cav.cells[cav.cells.size() / 2])
	await _shot(out.path_join("season_bloom_dormant.png"))
	# 2) a flooded channel on a wet spring day
	var wet := -1
	for d in range(3 * 28 + 8, 6 * 28):
		if sea.is_wet(d):
			wet = d
			break
	_set_day(tm, wet)
	var ch: Vector3i = cs._channels.keys()[0]
	cs.force_hollow(ch + Vector3i(0, 0, 0))
	_go(ctrl, cs, ch)
	await _shot(out.path_join("season_flood.png"))
	# 3) the frozen waterfall from the lip
	_set_day(tm, 28 + 5)
	_go(ctrl, cs, cs.waterfall_top)
	await _shot(out.path_join("season_icefall.png"))
	# 4) the Cave Log with a read plate
	var inv = get_node("/root/CraftingInventory")
	inv.add("agar_plate", 2)
	inv.add("lcsm_plate", 30)
	var pk: int = int(sea.strain(cid).peak_day)
	for dd in [-35, -24, -14, -6, 3, 12, 24]:   # last year, the whole bloom
		_set_day(tm, pk + dd)
		sea.set_plate(cid, "lcsm_plate", 30)
		sea.mark_read(int(sea.plates[-1].id))
	for dd in [-30, -20, -12, -5]:               # this year, climbing
		_set_day(tm, pk + 364 + dd)
		sea.set_plate(cid, "lcsm_plate", 30)
		sea.mark_read(int(sea.plates[-1].id))
	_set_day(tm, pk + 364 - 3)
	sea.set_plate(cid, "agar_plate", 30)
	_set_day(tm, pk + 364)
	sea.note_seen(cid)
	var m := CaveLogMenu.new()
	tree.current_scene.add_child(m)
	await tree.process_frame
	m._read(sea.plates[-1])
	await _shot(out.path_join("season_cavelog.png"))
	print("saved season shots to ", out)
	tree.quit()
