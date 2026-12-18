# tools/_workshops_shot.gd — the 3 workshops in the real brewery (Taproom test save,
# read-only): default spot, then every facing, then a real move + R + drop.
#   godot --path . res://tools/_workshops_shot.tscn -- <out_dir>
extends Node

func _shot(out: String, nm: String, at: Vector2, z: float) -> void:
	var cam := Camera2D.new()
	get_tree().current_scene.add_child(cam)
	cam.global_position = at
	cam.zoom = Vector2(z, z)
	cam.make_current()
	for i in 8:
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png(out + nm + ".png")
	cam.queue_free()

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 4
	ss.load_game()
	ss.active_slot = -1
	get_node("/root/GameManager").is_new_game = false
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	get_tree().change_scene_to_file("res://scenes/main.tscn")
	for i in 90:
		await get_tree().process_frame
	var main := get_tree().current_scene
	if main.has_method("_apply_mode_lighting"):
		main._apply_mode_lighting(false)
	var shops := []
	for n in ["WoodworkingBench", "MetalShop", "GlassStation"]:
		var r := main.find_child(n, true, false) as Node2D
		shops.append(r)
		print("[ws] ", n, " art=", r.get_node_or_null("WorkshopArt") != null, " facing=", r.get("facing"), " pos=", r.global_position)
	await _shot(out, "ws_default", Vector2(1580, 1060), 1.5)
	await _shot(out, "ws_glass_close", Vector2(1856, 1060), 3.5)
	for fc in ["west", "north", "east"]:
		for r in shops:
			r.set_facing(fc)
		await _shot(out, "ws_" + fc, Vector2(1580, 1060), 1.5)
	for r in shops:
		r.set_facing("south")
	# real move: pick up the metal shop, R once, drop it in the open floor
	var ms: Node2D = shops[1]
	var vmm = get_node("/root/VesselMoveManager")
	ms.add_to_group("movable_fixtures")
	vmm.start_move(ms, vmm.ROOM_BOUNDS)
	var ev := InputEventKey.new(); ev.keycode = KEY_R; ev.pressed = true
	vmm._input(ev)
	var target := Vector2(1500, 900)
	print("[ws] after R facing=", ms.get("facing"), " ghost=", vmm._ghost.size if vmm._ghost else null,
		" valid=", vmm._is_placement_valid(target), " ", vmm._reject_reason)
	vmm.confirm_move(target)
	print("[ws] placed ", ms.global_position, " saved=", get_node("/root/FixtureMover").get_save_data().get("facings"))
	await _shot(out, "ws_moved", Vector2(1500, 960), 1.6)
	get_tree().quit()
