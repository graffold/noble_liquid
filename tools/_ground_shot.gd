# tools/_ground_shot.gd — forest ground (12-02): Blender-baked grass, brambles,
# reeds, rocks, creek crossings. Uses the "Taproom test" save, read-only.
#   godot --path . res://tools/_ground_shot.tscn -- <out_dir>
extends Node

const SLOT := 4

func _wait(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func _first_cell(kind: int, zone: String) -> Vector2:
	ForestGround.ensure_built()
	var best := Vector2(-1, -1)
	var best_n := -1
	for cy in ForestGround.ROWS:
		for cx in ForestGround.COLS:
			var c := Vector2i(cx, cy)
			var p := ForestGround.cell_center(c)
			if ForestGround.ground_at_cell(c) != kind or not _zone_rect(zone).has_point(p):
				continue
			var n := 0   # pick the cell with the most same-kind neighbours
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var d := Vector2i(cx + dx, cy + dy)
					if d.x >= 0 and d.y >= 0 and d.x < ForestGround.COLS and d.y < ForestGround.ROWS and ForestGround.ground_at_cell(d) == kind:
						n += 1
			if n > best_n:
				best_n = n
				best = p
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
	if args.size() > 1:   # optional season override: 0 winter .. 3 fall
		get_node("/root/TimeManager").current_season = int(args[1])
	var tag: String = ("_s" + args[1]) if args.size() > 1 else ""
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/forest.tscn")
	await _wait(60)
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	var cams: Array = forest.find_children("*", "Camera2D", true, false)
	var cam: Camera2D = cams[0] if not cams.is_empty() else get_viewport().get_camera_2d()
	cam.make_current()
	cam.position_smoothing_enabled = false
	cam.reparent(forest)
	cam.limit_left = -10000; cam.limit_top = -10000; cam.limit_right = 20000; cam.limit_bottom = 20000
	print("[ground shot] art sprites: ", ForestGround._art_tex.size(), " season ", ForestGround._season())
	var shots := []
	for c in ForestGround.crossings():
		if str(c.kind) == "bridge":
			shots.append(["bridge", c.pos, 0.8]); break
	for c in ForestGround.crossings():
		if str(c.kind) == "ford":
			shots.append(["ford", c.pos, 0.8]); break
	for c in ForestGround.crossings():
		if str(c.kind) == "stones":
			shots.append(["stones", c.pos, 0.8]); break
	shots.append(["meadow", _first_cell(ForestGround.G.MEADOW, "meadow"), 0.8])
	shots.append(["tallgrass", _first_cell(ForestGround.G.TALL, "glade"), 0.8])
	shots.append(["brambles", _first_cell(ForestGround.G.THICKET, "oldgrowth"), 0.8])
	shots.append(["rocks", _first_cell(ForestGround.G.ROCK, "crag"), 0.8])
	shots.append(["pond", ForestGround.POND.c, 0.55])
	shots.append(["overview", Vector2(4800, 3300), 0.22])
	for s in shots:
		var at: Vector2 = s[1]
		if player:
			player.global_position = at + Vector2(0, 160)
		cam.global_position = at
		cam.zoom = Vector2(s[2], s[2])
		await _wait(20)
		await _shot(out.path_join("ground_%s%s.png" % [s[0], tag]))
		print("[ground shot] ", s[0], " at ", at)
	get_tree().quit()

func _zone_rect(id: String) -> Rect2:
	for z in ForestGround.ZONES:
		if str(z.id) == id:
			return z.rect
	return Rect2()
