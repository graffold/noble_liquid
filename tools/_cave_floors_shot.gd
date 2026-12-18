# tools/_cave_floors_shot.gd — the top-down cave (user 11-30): Floor 1 with a
# dug tunnel + a shaft, then a deep floor. Never saves.
#   godot --path . res://tools/_cave_floors_shot.tscn -- <out_dir>
extends Node

func _ready() -> void:
	var out_dir := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	var cs = get_node("/root/CaveState")
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	# a tunnel east from the pocket, a side branch, and a shaft down
	var y: int = cs.ENTRY_ROW
	var z0: int = cs.ENTRANCE_DEPTH_LO + 2
	for x in range(cs.ENTRANCE_COL_LO + 3, cs.ENTRANCE_COL_LO + 12):
		cs.force_hollow(Vector3i(x, y, z0))
	for z in range(z0 + 1, z0 + 5):
		cs.force_hollow(Vector3i(cs.ENTRANCE_COL_LO + 8, y, z))
	cs.force_hollow(Vector3i(cs.ENTRANCE_COL_LO + 11, y + 1, z0))
	cs.place_beam(cs.ENTRANCE_COL_LO + 6, y, z0)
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
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(Vector3i(cs.ENTRANCE_COL_LO + 7, y, z0)))
	for i in 30:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("cave_floor1.png"))
	# a deep floor: Floor 35 (Hot Vents)
	var deep: int = cs.row_of_floor(35)
	var c := Vector3i(48, deep, 32)
	for dx in range(-4, 5):
		cs.force_hollow(Vector3i(c.x + dx, deep, c.z))
	for dz in range(-3, 4):
		cs.force_hollow(Vector3i(c.x, deep, c.z + dz))
	ctrl._set_floor(deep, c)
	for i in 30:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("cave_floor35.png"))
	# a big yeast cavern on Floor 1, found
	var cav: Dictionary = {}
	for c2 in cs._cavern_defs():
		if int(c2["row"]) == cs.ENTRY_ROW:
			cav = c2
			break
	var e: Vector3i = cav["entrance"]
	cs.force_hollow(e)
	cs.check_discovery(cav["cells"][0].x, cav["cells"][0].y, cav["cells"][0].z)
	ctrl._set_floor(cs.ENTRY_ROW, e)
	for i in 30:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("cave_cavern.png"))
	# a whole Band 3 floor from far out: the irregular outline + pink manganese
	var b3: int = cs.row_of_floor(25)
	var rr: Rect2i = cs.floor_rect(b3)
	var mid := Vector3i(rr.position.x + rr.size.x / 2, b3, rr.position.y + rr.size.y / 2)
	cs.force_hollow(mid)
	ctrl._set_floor(b3, mid)
	var cam: Camera2D = player.find_child("PlayerCamera", true, false)
	if cam == null:
		for ch in player.get_children():
			if ch is Camera2D:
				cam = ch
	if cam:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(0.17, 0.17)
	for i in 30:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("cave_outline.png"))
	print("saved shots to ", out_dir)
	tree.quit()
