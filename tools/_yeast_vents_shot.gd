# tools/_yeast_vents_shot.gd — screenshots of the yeast vents UI (user 12-21):
# the cavern prompt, the Walk it trail + 'Lay pipe here?', and the pipe menu
# (valve % slider, T direction pick). Never saves.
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
	var player: Node2D = ctrl._player_node()
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(b.inside))
	ctrl.show_yeast_vent_prompt(int(b.cid))
	await _shot(out + "/1_prompt.png")
	ctrl._close_vent_prompt()
	# Walk it: trail partway along the shortest way.
	var plan_b: Dictionary = cs.plan_yeast_route(int(b.cid))
	var walk: Array = []
	for i in range(plan_b.cells.size() - 1, -1, -1):
		walk.append(plan_b.cells[i].cell)
	walk.append(plan_b.attach)
	ctrl.start_route_walk(int(b.cid))
	var stop_at: int = mini(10, walk.size() - 2)
	for i in range(1, stop_at + 1):
		ctrl.walk_step(walk[i])
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(walk[stop_at]))
	ctrl.set("_walk_last", walk[stop_at])
	await _shot(out + "/2_walk_trail.png")
	for i in range(stop_at + 1, walk.size() - 1):
		ctrl.walk_step(walk[i])
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(walk[-1]))
	ctrl.set("_walk_last", walk[-1])
	ctrl.walk_step(walk[-1])
	await _shot(out + "/3_lay_here.png")
	var confirm = ctrl.get("_walk_confirm")
	for bt in confirm.find_children("*", "Button", true, false):
		if bt.text == "Lay pipe":
			bt.pressed.emit()
	ci.add("pipe", 100)
	ctrl._continue_pending_vent_routes()
	await process_frame
	var bv: Vector3i = plan_b.cells[-1].cell
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(bv)) + Vector2(0, -130)
	for i in 30:
		await process_frame
	ctrl.open_pipe_menu(bv)
	(ctrl.get("_pipe_menu").find_children("*", "HSlider", true, false)[0] as HSlider).value = 35
	await _shot(out + "/4_valve_menu.png")
	ctrl.close_pipe_menu()
	var straight: Vector3i = plan_b.cells[2].cell
	for e in plan_b.cells:
		if cs.pipe_part_at(e.cell.x, e.cell.y, e.cell.z) == 0 and (cs.linked_ports(e.cell) as Array).size() == 2:
			straight = e.cell
			break
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(straight)) + Vector2(0, -130)
	for i in 30:
		await process_frame
	ctrl.open_pipe_menu(straight)
	ctrl._on_pipe_menu_part(1)
	await _shot(out + "/5_t_direction.png")
	quit()
