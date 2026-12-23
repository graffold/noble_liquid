# tools/_cave_vent_ducts_shot.gd — the yeast vents as air duct (user 12-22):
# a piped cavern, the duct through the cave mouth and the blower + manifold
# header at the Cave Entrance Manifold, vents off then on. Never saves.
#   xvfb-run -a godot --path . --resolution 1280x720 -s res://tools/_cave_vent_ducts_shot.gd -- <out_dir>
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _shot(path: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(path)
	print("saved ", path)

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://"
	var cs = root.get_node("/root/CaveState")
	var lr = root.get_node("/root/LessonRunner")
	var al = root.get_node("/root/CaveAirline")
	var ci = root.get_node("/root/CraftingInventory")
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})
	lr.flags["yeast_vents_unlocked"] = true
	lr.completed["brad_wren_yeast_vents"] = true
	var first := {}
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
				if first.is_empty():
					first = {"cid": cid, "inside": n}
				break
	ci.add("pipe", 200)
	var plan: Dictionary = cs.plan_yeast_route(int(first.cid))
	print("[shot] route ok=", plan.ok, " cost=", plan.cost, " attach=", plan.attach)
	cs.lay_or_queue_yeast_route(plan, int(plan.cost))
	for e in plan.cells:
		if int(e["part"]) == 3:
			cs.set_valve_percent(e["cell"].x, e["cell"].y, e["cell"].z, 60)   # amber: part way open
			print("[shot] valve at ", e["cell"])
	var dummy := Node.new()
	root.add_child(dummy)
	current_scene = dummy
	change_scene_to_file("res://scenes/cave.tscn")
	for i in 40:
		await process_frame
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	var player: Node2D = ctrl._player_node()
	var mf: Node2D = current_scene.find_child("CaveEntranceManifold", true, false)
	print("[shot] feed squares: ", ctrl.vent_feed_cells())
	player.global_position = mf.global_position + Vector2(-20, 128)   # on a duct square, beside the duct
	var cam: Camera2D = root.get_viewport().get_camera_2d()
	if cam:
		cam.global_position = mf.global_position + Vector2(260, 90)
	await _shot(out + "/vents_off.png")
	root.get_node("/root/CraftingInventory").add("cave_battery", 3)
	print("[shot] turn on: ", al.turn_on())
	for i in 20:
		await process_frame
	await _shot(out + "/vents_on.png")
	var duct_pos: Vector2 = ctrl.uv_to_world_center(ctrl.world_to_uv(mf.global_position)) + Vector2(0, 64 * 2)
	for i in 20:
		player.global_position = duct_pos
		await process_frame
	await _shot(out + "/behind_duct.png")
	for e in plan.cells:
		if int(e["part"]) == 3:
			ctrl._vent_snoozed[int(first.cid)] = ctrl._vent_today()
			var vp: Vector2 = ctrl.uv_to_world_center(ctrl._uv_of(e["cell"]))
			for i in 30:
				player.global_position = vp + Vector2(-64, 64)
				await process_frame
			if cam:
				cam.global_position = vp
			await _shot(out + "/valve.png")
	quit()
