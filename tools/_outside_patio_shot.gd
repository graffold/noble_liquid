# tools/_outside_patio_shot.gd — the outside map around the taproom's east side, from
# a real save (READ-ONLY, never saves): where the patio shows on the outside view.
#   godot --path . res://tools/_outside_patio_shot.tscn -- <out_dir> [slot] [cx cy zoom]
extends Node

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := "user://" if args.size() < 1 else args[0]
	var slot := 4 if args.size() < 2 else int(args[1])
	var cx := 2300.0 if args.size() < 3 else float(args[2])
	var cy := 100.0 if args.size() < 4 else float(args[3])
	var zm := 0.4 if args.size() < 5 else float(args[4])
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = slot
	ss.load_game()
	ss.active_slot = -1          # never write the save
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/outside.tscn")
	for i in 60:
		await tree.process_frame
	tree.paused = false
	var sc := tree.current_scene
	var dn = get_node_or_null("/root/DayNightCycle")
	if dn and "current_hour" in dn:
		dn.current_hour = 13.0
	for cam in sc.find_children("*", "Camera2D", true, false):
		(cam as Camera2D).enabled = false
	var c := Camera2D.new()
	c.position = Vector2(cx, cy)
	c.zoom = Vector2(zm, zm)
	sc.add_child(c)
	c.make_current()
	for i in 30:
		await tree.process_frame
	var op = sc.find_child("OutsidePatio", true, false)
	print("CHECK %s outside patio drawn %s" % ["PASS" if op != null else "FAIL", str(op)])
	if op:
		var ct := 0
		var tb := 0
		for s in op.find_children("*", "Sprite2D", true, false):
			var p: String = (s as Sprite2D).texture.resource_path if (s as Sprite2D).texture else ""
			if p.contains("container3_"):
				ct += 1
			if p.contains("/table_"):
				tb += 1
		print("CHECK %s outside patio shows the container (%d) + tables (%d)" % ["PASS" if ct >= 2 and tb >= 1 else "FAIL", ct, tb])
		print("CHECK %s outside patio has the reefer fan" % ["PASS" if op.find_child("ReeferFx", true, false) != null else "FAIL"])
		print("CHECK %s old OUTSIDE SEATING placeholder gone" % ["PASS" if sc.get_node_or_null("World/OutsideBar") == null else "FAIL"])
		var e: float = (op as Node2D).to_global(Vector2(2000.0, -890.0)).x
		print("CHECK %s outside patio stays west of the malt house  east edge x=%.0f" % ["PASS" if e < 2965.0 else "FAIL", e])
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("outside_patio.png"))
	print("saved")
	tree.quit()
