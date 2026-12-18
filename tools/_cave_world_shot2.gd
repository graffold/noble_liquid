# tools/_cave_world_shot2.gd — the 12-02 cave pieces up close: the broken OG
# lift's menu, Theo's upgrade ideas, a landing with the headlamp meter, the OG's
# camp popup, the Haze Hollow spring underground, Upper Level 2's back exit.
# Never saves.   godot --path . res://tools/_cave_world_shot2.tscn -- <out_dir>
extends Node

var _out := "user://"

func _snap(name: String, frames: int = 20) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))

func _close_menus() -> void:
	var sc := get_tree().current_scene
	for n in ["LiftMenu", "OGCamp", "FreightMenu"]:
		var m = sc.find_child(n, false, false)
		if m:
			var ms = get_node_or_null("/root/MenuStack")
			if ms:
				ms.pop()
			m.queue_free()
	await get_tree().process_frame

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	var cs = get_node("/root/CaveState")
	var ci = get_node("/root/CraftingInventory")
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	cs.discover_spring()
	for item in ["beam", "iron_hoop", "steel_sheet"]:
		ci.add(item, 10)
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await tree.process_frame
	var ctrl = tree.get_first_node_in_group("pad_right_stick_camera")
	var player = tree.current_scene.find_child("Player", true, false)
	var cam: Camera2D = null
	for ch in player.get_children():
		if ch is Camera2D:
			cam = ch
	if cam:
		cam.position_smoothing_enabled = false
	var map = ctrl.get("_cave_map")
	if map:
		map.visible = false
	# 1 — haulage way: a cave-in up close
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(Vector3i(cs.F1X + 2, cs.ENTRY_ROW, cs.HAULAGE_CAVE_INS[0] - 3)))
	await _snap("w2_cave_in.png")
	# 2 — the broken OG lift's menu
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(cs.lift_cell(cs.ENTRY_ROW)))
	ctrl._open_lift_menu()
	await _snap("w2_lift_broken.png")
	await _close_menus()
	# 3 — Theo fixed it: rides + his first upgrade idea
	cs.fix_og_lift()
	ctrl._refresh_lift()
	ctrl._open_lift_menu()
	await _snap("w2_lift_fixed.png")
	await _close_menus()
	# 4 — Upper Level 2: the back exit by the still
	ctrl._set_floor(0, cs.BACK_EXIT_CELL + Vector3i(0, 0, -2))
	await _snap("w2_back_exit.png")
	# 5 — Lower Level 25 landing (Band 3, dark): headlamp meter on
	var land: int = cs.row_of_floor(26)
	cs._level_unlocked = 5
	ctrl._set_floor(land, cs.lift_cell(land) + Vector3i(1, 0, 1))
	var hl = get_node("/root/HeadlampState")
	ci.add("portable_battery", 2)
	hl.refill()
	hl.drain(95.0)
	ctrl._update_status_label()
	await _snap("w2_landing_headlamp.png")
	# 6 — the OG's first camp (Lower Level 9)
	var cc: Vector3i = cs.camp_center(1)
	ctrl._set_floor(cc.y, cc + Vector3i(-1, 0, 0))
	await _snap("w2_camp_popup.png", 30)
	await _close_menus()
	await _snap("w2_camp_floor.png")
	# 7 — Haze Hollow water underground (Band 2)
	var rs: Vector3i = cs.cave_spring_cell("round")
	for i in 8:
		if bool(cs.dig(rs.x, rs.y, rs.z, rs + Vector3i(1, 0, 0)).get("done", false)):
			break
	cs.force_hollow(rs + Vector3i(1, 0, 0))
	cs.force_hollow(rs + Vector3i(2, 0, 0))
	ctrl._set_floor(rs.y, rs + Vector3i(2, 0, 0))
	ctrl._refresh_cave_springs()
	await _snap("w2_haze_spring.png")
	get_tree().quit()
