# tools/_water_shot.gd — screenshot of the Water Station (HLT, CLT, manifold) + its menu.
# mid-walk (inspector + check marks) and the report card. Adds a spill on the
# walkway + a keg left out so there's something to write up. Read-only (never saves).
#   godot --path . res://tools/_water_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _ready() -> void:
	var out := "user://inspection_shot.png"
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
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	var ws = get_node("/root/WaterState")
	ws.reset()
	ws.connect_source("gypsum")
	ws.connect_source("soft")
	ws.select_inlet("gypsum")
	ws.fill("hlt")
	ws.select_inlet("soft")
	ws.fill("clt")
	ws.draw_for_knockout(3.0)
	var st = main.find_child("WaterStation", true, false)
	print("station at ", st.global_position if st else "MISSING")
	for c in main.find_children("*", "Camera2D", true, false):
		(c as Camera2D).enabled = false
	var cam := Camera2D.new()
	cam.global_position = st.global_position + Vector2(140, 40)
	cam.zoom = Vector2(1.6, 1.6)
	main.add_child(cam)
	cam.make_current()
	for i in range(20):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	st.open_water_menu()
	for i in range(10):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	var out2 := out.replace(".png", "_menu.png")
	get_viewport().get_texture().get_image().save_png(out2)
	print("saved ", out2)
	tree.quit()
