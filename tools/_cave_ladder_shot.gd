# tools/_cave_ladder_shot.gd — ladders + climb prompts (user 12-09): standing
# over a hole you dug (▼ prompt), down below on the same ladder (▲ prompt), and
# the early yeast cavern near the mouth. Never saves.
#   godot --path . res://tools/_cave_ladder_shot.tscn -- <out_dir>
extends Node

var _out := "user://"

func _snap(name: String, frames: int = 25) -> void:
	for i in frames:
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
	# a short tunnel east off the pocket, then a shaft down at its end
	var y: int = cs.ENTRY_ROW
	var z0: int = cs.ENTRANCE_DEPTH_LO + 1
	for x in range(cs.ENTRANCE_COL_LO + 3, cs.ENTRANCE_COL_LO + 9):
		cs.force_hollow(Vector3i(x, y, z0))
	var shaft := Vector3i(cs.ENTRANCE_COL_LO + 8, y, z0)
	cs.force_hollow(shaft + Vector3i(0, 1, 0))
	cs.force_hollow(shaft + Vector3i(1, 1, 0))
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
	for ch in player.get_children():
		if ch is Camera2D:
			ch.position_smoothing_enabled = false
	var map = ctrl.get("_cave_map")
	if map:
		map.visible = false
	# 1 — on top of the hole
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(shaft))
	await _snap("ladder_top.png")
	# 2 — down below, on the same ladder
	ctrl._set_floor(y + 1, shaft + Vector3i(0, 1, 0))
	await _snap("ladder_bottom.png")
	# 3 — the starter cavern near the mouth
	ctrl._set_floor(y, cs.entrance_pocket_cells()[1])
	var cav: Dictionary = {}
	for c in cs._cavern_defs():
		if int(c["row"]) == y:
			cav = c
			break
	if not cav.is_empty():
		for cell in cs._starter_route(cav, false):
			cs.force_hollow(cell)
		var e: Vector3i = cav["entrance"]
		player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(e))
		for ch in player.get_children():
			if ch is Camera2D:
				ch.zoom = Vector2(0.55, 0.55)
	await _snap("starter_cavern.png", 40)
	get_tree().quit()
