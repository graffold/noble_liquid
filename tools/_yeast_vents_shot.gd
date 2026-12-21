# tools/_yeast_vents_shot.gd — screenshots of the yeast vents UI (user 12-21):
# the cavern prompt, the route picker, and the valve panel. Never saves.
#   xvfb-run -a godot --path . -s res://tools/_yeast_vents_shot.gd -- <out_dir>
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _shot(path: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(path)
	print("saved ", path)

func _run() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var cs = root.get_node("/root/CaveState")
	var lr = root.get_node("/root/LessonRunner")
	var ci = root.get_node("/root/CraftingInventory")
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})
	lr.flags["yeast_vents_unlocked"] = true
	var caverns: Array = []
	for cid in cs.cavern_count():
		if int(cs._cavern_defs()[cid]["row"]) != CaveState.ENTRY_ROW:
			continue
		var p: Array = cs.shortest_pathway_to_cavern(cid)
		for c in p:
			cs.force_hollow(c)
		for off in CaveState.NEIGHBOR_OFFSETS:
			var n: Vector3i = p[-1] + off
			if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == cid:
				cs.force_hollow(n)
				cs.check_discovery(n.x, n.y, n.z)
				caverns.append({"cid": cid, "inside": n})
				break
	var a: Dictionary = caverns[0]
	var b: Dictionary = caverns[1]
	var pa: Dictionary = cs.plan_yeast_route(int(a.cid))
	cs.lay_or_queue_yeast_route(pa, 999)
	ci.remove("pipe", ci.get_count("pipe"))
	ci.add("pipe", 12)
	var dummy := Node.new()
	root.add_child(dummy)
	current_scene = dummy
	change_scene_to_file("res://scenes/cave.tscn")
	for i in 40:
		await process_frame
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	var cmap = ctrl.get("_cave_map")
	ctrl.show_yeast_vent_prompt(int(b.cid))
	await _shot(out + "/1_prompt.png")
	ctrl._close_vent_prompt()
	cmap.start_route_picker(int(b.cid))
	cmap.set("_cam_yaw", -30.0)
	cmap.set("_cam_pitch", -55.0)
	var tgt = cmap._normalized(b.inside, cs)
	cmap.set("_cam_target", tgt)
	cmap.set("_cam_distance", 0.22)
	cmap.set("_cam_distance_target", 0.22)
	cmap._update_camera_position()
	await _shot(out + "/2_route_picker.png")
	cmap._on_route_lay()
	ci.add("pipe", 100)
	ctrl._continue_pending_vent_routes()
	cmap.enter_builder_mode()
	var plan_b_cell: Vector3i = Vector3i.ZERO
	for c in cs.piped_cells():
		if cs.pipe_part_at(c.x, c.y, c.z) == CaveState.PipePartType.VALVE and cs.cavern_id_at(c.x, c.y, c.z) == int(b.cid):
			plan_b_cell = c
	cmap.open_valve_panel(plan_b_cell)
	(cmap.get("_valve_slider") as HSlider).value = 35
	cmap.set("_cam_target", tgt)
	cmap.set("_cam_distance", 0.22)
	cmap._update_camera_position()
	await _shot(out + "/3_valve_panel.png")
	quit()
