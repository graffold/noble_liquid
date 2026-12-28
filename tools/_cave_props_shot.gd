# tools/_cave_props_shot.gd — every fixed thing in the cave, one picture each: the
# pool, the cellar corner, the lift, the spring, the doors, the haulage way, a camp,
# mud and a stream bed, the waterfall running and frozen. Never saves.
#   godot --fixed-fps 60 --path . res://tools/_cave_props_shot.tscn -- <out_dir>
extends Node

var _out := "user://"

## Nothing is drawn while the cave settles (needs --fixed-fps), then a few frames for the shot.
func _shot(what: String) -> void:
	for i in 25:
		await get_tree().process_frame
	RenderingServer.render_loop_enabled = true
	for i in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().get_region(Rect2i(320, 100, 640, 480)).save_png(_out.path_join(what + ".png"))
	RenderingServer.render_loop_enabled = false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	var cs = get_node("/root/CaveState")
	var sea = get_node("/root/CaveSeasons")
	var tm = get_node("/root/TimeManager")
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	tm.hour = 12
	cs._spring_found = true
	await get_tree().process_frame
	RenderingServer.render_loop_enabled = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await tree.process_frame
	var ctrl = tree.get_first_node_in_group("pad_right_stick_camera")
	var spots := {
		"pool": cs.pool_room_center(), "cellar": cs.cellar_room_center(), "lift": cs.lift_cell(cs.ENTRY_ROW),
		"spring": cs.SPRING_CELL, "back_exit": cs.BACK_EXIT_CELL, "pantry_door": cs.PANTRY_DOOR_CELL,
		"haulage": cs.haulage_lanterns()[1], "waterfall": cs.waterfall_top,
	}
	for k in cs._mud_seams:
		spots["mud"] = k
		break
	for k in cs._channels:
		spots["bed"] = k
		break
	spots["camp"] = cs.camp_center(2)   # last: finding it opens a note
	for what in spots:
		var c: Vector3i = spots[what]
		for d in [Vector3i.ZERO, Vector3i(0, 0, -1), Vector3i(1, 0, -1), Vector3i(1, 0, 0)]:
			if what != "mud" or d.z != 0:
				cs.force_hollow(c + d)
		ctrl._set_floor(c.y, c + Vector3i(0, 0, -1))
		var cam := get_viewport().get_camera_2d()
		if cam:
			cam.position_smoothing_enabled = false
			cam.reset_smoothing()
		if what == "camp":
			for i in 10:
				await tree.process_frame
			for n in ctrl.get_children():
				if n is CanvasLayer and n.name != "CaveMap":
					n.visible = false
		if what in ["mud", "bed"]:   # as they are, then on a wet spring day
			await _shot(what)
			for d in range(3 * 28 + 8, 6 * 28):
				if sea.is_wet(d):
					tm.month = (d - 1) / 28 + 1
					tm.day = (d - 1) % 28 + 1
					break
			ctrl._paint_all()
			await _shot(what + "_wet")
			tm.month = 1
			tm.day = 1
			continue
		if what == "waterfall":
			tm.month = 7   # thawed; the icefall below is the same spot in deep winter
			ctrl._paint_all()
		await _shot(what)
		if what == "waterfall":
			tm.month = 2   # deep winter
			tm.day = 5
			ctrl._paint_all()
			await _shot("icefall")
			tm.month = 1
			tm.day = 1
	print("saved shots to ", _out, "  frozen: ", sea.is_frozen())
	tree.quit()
