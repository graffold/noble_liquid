# tools/_life_shot.gd — living forest step 2 (12-02): old growth, saplings + young
# trees, a clear-cut (stumps, a dug stump, mud), birds sitting and flying up.
# Uses the "Taproom test" save, read-only (nothing is saved).
#   godot --path . res://tools/_life_shot.tscn -- <out_dir>
extends Node

const SLOT := 4

func _wait(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func _cluster(trees: Array, avoid: Array) -> Array:
	var best: Array = []
	for t in trees:
		var p: Vector2 = (t as Node2D).global_position
		if p.distance_to(Moonshine.STILL_POS) < 1500.0 or int(t.stage) != 2:
			continue
		var bad := false
		for a in avoid:
			if p.distance_to(a) < 900.0:
				bad = true
		if bad:
			continue
		var near: Array = []
		for u in trees:
			if (u as Node2D).global_position.distance_to(p) < 230.0:
				near.append(u)
		if near.size() > best.size():
			best = near
	return best

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	get_node("/root/TimeManager").current_season = 2
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/forest.tscn")
	await _wait(60)
	var forest := tree.current_scene
	var world := forest.find_child("World", false, false)
	var player := forest.find_child("Player", true, false) as Node2D
	var cams: Array = forest.find_children("*", "Camera2D", true, false)
	var cam: Camera2D = cams[0] if not cams.is_empty() else get_viewport().get_camera_2d()
	cam.make_current()
	cam.position_smoothing_enabled = false
	cam.reparent(forest)
	cam.limit_left = -10000; cam.limit_top = -10000; cam.limit_right = 20000; cam.limit_bottom = 20000
	var fs = get_node("/root/ForestState")
	var today: int = fs._today()
	var trees: Array = []
	for n in world.get_children():
		if n is TreeNode:
			trees.append(n)
	var shots := []
	# old growth
	for z in ForestGround.ZONES:
		if str(z.id) == "oldgrowth":
			shots.append(["oldgrowth", (z.rect as Rect2).get_center(), 0.6])
	# a grove regrowing: saplings + young trees
	var grove := _cluster(trees, [])
	for i in grove.size():
		fs.born[grove[i].node_id] = today - (5 if i % 2 == 0 else 60)
		grove[i]._stage_day = -999999
	var gc: Vector2 = (grove[0] as Node2D).global_position
	shots.append(["regrowth", gc, 0.9])
	# a clear-cut: stumps, one dug out, mud
	var cut := _cluster(trees, [gc])
	for t in cut:
		fs.fell(t.node_id, fs.STUMP_DAYS, (t as Node2D).global_position)
	fs.dig_stump(cut[0].node_id)
	var cc: Vector2 = (cut[0] as Node2D).global_position
	shots.append(["clearcut", cc, 0.9])
	print("[life shot] grove %d trees, cut %d trees, mud cells %d" % [grove.size(), cut.size(), ForestGround._eroded.size()])
	var birds: ForestBirds = world.get_node("ForestBirds")
	var flock: Dictionary = {}
	for f in birds.flocks:
		if (f.pos as Vector2).distance_to(gc) > 1200.0 and (f.pos as Vector2).distance_to(cc) > 1200.0 and (f.pos as Vector2).distance_to(Moonshine.STILL_POS) > 1500.0:
			flock = f
			break
	shots.append(["birds_sit", flock.pos, 1.6])
	for s in shots:
		var at: Vector2 = s[1]
		if player:
			player.global_position = at + Vector2(0, 260)
		cam.global_position = at
		cam.zoom = Vector2(s[2], s[2])
		await _wait(20)
		await _shot(out.path_join("life_%s.png" % s[0]))
		print("[life shot] ", s[0], " at ", at)
	birds.flush(flock, (flock.pos as Vector2) + Vector2(-120, 60), false)
	cam.zoom = Vector2(1.0, 1.0)
	cam.global_position = (flock.pos as Vector2) + Vector2(120, -60)
	for k in 3:
		await _wait(12)
		await _shot(out.path_join("life_birds_fly%d.png" % k))
	print("[life shot] birds flying, t=", flock.t)
	get_tree().quit()
