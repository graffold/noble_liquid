# tools/_cellar_shot.gd — the cave cellar: barrels racked by the entrance, a
# chimney, a draft door, and the T cellar menu. Read-only.
#   godot --path . res://tools/_cellar_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://cellar.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	var cc = get_node("/root/CaveCellarState")
	var ms = get_node("/root/MoonshineState")
	var ci = get_node("/root/CraftingInventory")
	cc.reset()
	ms.add_jars("bourbon", 4, 60)
	ms.add_jars("rye_whiskey", 3, 20)
	ci.add("wooden_barrel", 4)
	ci.add("cask_15", 4)
	ci.add("cask_5", 6)
	ci.add("charred_wood", 30)
	ci.add("pipe", 40)
	ci.add("oak_wood", 10)
	ms.add_jars("bourbon", 4, 400)
	var cs = get_node("/root/CaveState")
	var c0 := Vector3i(cs.ENTRANCE_COL_LO, cs.ENTRY_ROW, cs.ENTRANCE_DEPTH_LO + 1)
	var cells := [c0, c0 + Vector3i(1, 0, 0), c0 + Vector3i(2, 0, 0), c0 + Vector3i(0, 0, 1)]
	var plan := [[53], [15, 15], [5, 5, 5, 5], [15, 5, 5]]
	for i in cells.size():
		for g in plan[i]:
			var why: String = cc.fill_barrel(cells[i], "bourbon", 4, -1, int(g))
			if why != "":
				print("[cellar shot] fill ", cells[i], " ", g, ": ", why)
	if not cc.rack(cells[0]).is_empty():
		cc.rack(cells[0])[0]["start_day"] = get_node("/root/TimeManager").total_day_count() - 90
	cc.build_chimney(c0 + Vector3i(1, 0, 1))
	cc.build_door("entrance")
	cc.set_door("entrance", false)
	tree.change_scene_to_file("res://scenes/cave.tscn")
	for i in range(60):
		await tree.process_frame
	var cave := tree.current_scene
	var player := cave.find_child("Player", true, false) as Node2D
	if player:
		var ctl = cave.find_child("CellarOverlay", true, false).ctrl
		player.global_position = ctl.uv_to_world_center(ctl._uv_of(c0 + Vector3i(1, 0, 0))) + Vector2(0, 90)
		var cam := get_viewport().get_camera_2d()
		if cam:
			cam.zoom = Vector2(2, 2)
	for i in range(30):
		await tree.process_frame
	await _shot(out)
	var m := CellarMenu.new()
	m.name = "CellarMenu"
	m.cell = c0
	cave.add_child(m)
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_menu.png"))
	get_tree().quit()
