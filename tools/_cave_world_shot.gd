# tools/_cave_world_shot.gd — the cave under the real map (user 12-02): the
# Main Entrance Floor zoomed out (haulage way, cave-ins, lanterns, the OG's
# lift), the lift close up, Upper Level 2 with the old pipe to the still exit,
# a Band 3 floor, and the 3D map. Never saves.
#   godot --path . res://tools/_cave_world_shot.tscn -- <out_dir>
extends Node

var _out := "user://"

func _snap(name: String) -> void:
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	var cs = get_node("/root/CaveState")
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	cs.discover_spring()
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
	# 1 — the Main Entrance Floor from far out
	var mid := Vector3i(cs.F1X + 12, cs.ENTRY_ROW, cs.F1Z + 30)
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(mid))
	if cam:
		cam.zoom = Vector2(0.28, 0.28)
	await _snap("world_main_floor.png")
	# 2 — the OG's lift + the haulage way's north end, close
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(Vector3i(cs.F1X + 2, cs.ENTRY_ROW, cs.F1Z + 41)))
	if cam:
		cam.zoom = Vector2(0.75, 0.75)
	await _snap("world_og_lift.png")
	# 3 — Upper Level 2: the pipe from the shaft to the still's back exit
	var up := Vector3i(cs.LIFT_COL - 1, 0, cs.LIFT_DEPTH)
	ctrl._set_floor(0, up)
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(Vector3i(100, 0, 70)))
	if cam:
		cam.zoom = Vector2(0.24, 0.24)
	await _snap("world_upper2.png")
	# 4 — a Band 3 floor (under the farm)
	var b3: int = cs.row_of_floor(25)
	var rr: Rect2i = cs.floor_rect(b3)
	var c3 := Vector3i(rr.position.x + rr.size.x / 2, b3, rr.position.y + rr.size.y / 2)
	cs.force_hollow(c3)
	ctrl._set_floor(b3, c3)
	if cam:
		cam.zoom = Vector2(0.12, 0.12)
	await _snap("world_band3.png")
	# 5 — the 3D map
	ctrl._set_floor(cs.ENTRY_ROW, cs.lift_cell(cs.ENTRY_ROW))
	if cam:
		cam.zoom = Vector2(1, 1)
	if map:
		map.visible = true
		if map.has_method("enter_builder_mode"):
			map.enter_builder_mode()
	await _snap("world_map.png")
	get_tree().quit()
