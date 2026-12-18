# tools/_inspection_shot.gd — screenshots of an inspection in the "Taproom test" save:
# mid-walk (inspector + check marks) and the report card. Adds a spill on the
# walkway + a keg left out so there's something to write up. Read-only (never saves).
#   godot --path . res://tools/_inspection_shot.tscn -- <out.png>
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
	var st = get_node("/root/InspectionState")
	st.reset()
	st.routine_year_booked = 999   # no random visit during the shot
	# something to write up: a spill on the guests' walkway + an old one by the tanks
	var mm = get_node("/root/MessManager")
	var route: Array = st.walkway_route(main)
	mm.spawn((route[1] as Vector2).lerp(route[2], 0.4), 0, 0.2, 1.0, "Beer spill")
	print("stops preview: ", st.run_checks(main, ["health", "safety"]).size())
	var walk = st.start_visit({"kinds": ["health", "safety"], "reason": "routine", "day": st.today(), "hour": 10})
	walk._ff = true
	for i in range(150):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	walk._skip()
	for i in range(10):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	var out2 := out.replace(".png", "_report.png")
	get_viewport().get_texture().get_image().save_png(out2)
	print("saved ", out2)
	for s in walk._stops:
		print(" stop: ", s.kind, " ", s.what, " ok=", s.ok, " ", s.severity, " ", s.note)
	tree.quit()
