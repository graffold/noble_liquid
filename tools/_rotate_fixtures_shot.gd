# tools/_rotate_fixtures_shot.gd — glass storage + glass sink in every facing, plus a real
# move-and-rotate through VesselMoveManager (Taproom test save, read-only):
#   godot --path . res://tools/_rotate_fixtures_shot.tscn -- <out_dir>
extends Node

const SLOT := 4

func _shot(out: String, name: String) -> void:
	for i in range(6):
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png(out + name + ".png")
	print("[rot] shot ", name)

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
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	if main.has_method("_apply_mode_lighting"):
		main._apply_mode_lighting(true)
	print("[rot] staging rack gone: ", main.find_child("GlassStaging1", true, false) == null)
	var gs := main.get_node("World/Taproom/GlassStorage") as Node2D
	var dw := main.get_node("World/Taproom/Dishwasher") as Node2D
	print("[rot] storage script=", gs.get_script() != null, " facing=", gs.get("facing"), " pos=", gs.global_position)
	print("[rot] sink script=", dw.get_script() != null, " facing=", dw.get("facing"), " pos=", dw.global_position)
	var cam := Camera2D.new()
	main.add_child(cam)
	cam.zoom = Vector2(float(args[1]) if args.size() > 1 else 3.2, float(args[1]) if args.size() > 1 else 3.2)
	cam.global_position = Vector2(1840, 140)
	cam.make_current()
	await _shot(out, "rot_default")
	# park both in the open middle of the staff lane and spin them
	gs.global_position = Vector2(1790, 140)
	dw.global_position = Vector2(1900, 150)
	for fc in ["south", "west", "north", "east"]:
		gs.set_facing(fc)
		dw.set_facing(fc)
		await _shot(out, "rot_" + fc)
	# real move: pick up the sink, R twice, drop it somewhere new
	gs.global_position = Vector2(1890, 74.1); gs.set_facing("south")
	dw.global_position = Vector2(1978, 150); dw.set_facing("west")
	var vmm = get_node("/root/VesselMoveManager")
	var fm = get_node("/root/FixtureMover")
	dw.add_to_group("movable_fixtures")
	vmm.start_move(dw, vmm.ROOM_BOUNDS)
	var ev := InputEventKey.new(); ev.keycode = KEY_R; ev.pressed = true
	vmm._input(ev); vmm._input(ev)
	var target := Vector2(1800, 190)
	print("[rot] after 2x R facing=", dw.get("facing"), " ghost=", vmm._ghost.size if vmm._ghost else null,
		" valid=", vmm._is_placement_valid(target), " reason=", vmm._reject_reason)
	vmm.confirm_move(target)
	print("[rot] placed at ", dw.global_position, " saved=", fm.get_save_data())
	var vis := dw.get_node("Visual") as CanvasItem
	print("[rot] placeholder still hidden=", not vis.visible, " art visible=", dw.get_node("GlassSinkArt").visible)
	cam.global_position = Vector2(1840, 160)
	cam.make_current()
	await _shot(out, "rot_moved")
	tree.quit()
