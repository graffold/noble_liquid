# tools/_bar_end_shot.gd — screenshots of the bar end (sink, open/closed sign, bar glasses),
# closed + open (turned). Read-only load of a slot.
#   godot --path . res://tools/_bar_end_shot.tscn -- <out_dir> [slot]
extends Node

func _shot(out: String, name: String) -> void:
	for i in range(8):
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png(out + name + ".png")
	print("[bar] shot ", name)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://"
	var slot: int = int(args[1]) if args.size() > 1 else 4
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = slot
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
	var sign := main.get_node_or_null("World/TaproomSign") as Node2D
	var dw := main.find_child("Dishwasher", true, false) as Node2D
	var gs := main.find_child("GlassStorage", true, false) as Node2D
	print("[bar] sign ", sign.global_position if sign else null, " sink ", dw.global_position, " storage ", gs.global_position)
	for t in get_tree().get_nodes_in_group("taproom_signs"):
		print("[bar] sign node ", t.name, " ", (t as Node2D).global_position)
	var cam := Camera2D.new()
	main.add_child(cam)
	cam.zoom = Vector2(1.6, 1.6)
	cam.global_position = dw.global_position + Vector2(-120, 140)
	cam.make_current()
	await _shot(out, "bar_closed_sink")
	cam.global_position = sign.global_position + Vector2(0, -150)
	await _shot(out, "bar_closed_sign")
	var gm = get_node("/root/GameManager")
	if gm.has_method("set_taproom_open"):
		gm.set_taproom_open(true)
	elif "taproom_open" in gm:
		gm.taproom_open = true
	var tv = get_node("/root/TaproomView")
	tv.set_turned(true, false)
	for i in range(20):
		await tree.process_frame
	cam.rotation = tv.angle
	cam.ignore_rotation = false
	cam.global_position = dw.global_position + Vector2(-60, 120)
	await _shot(out, "bar_open_sink")
	cam.global_position = sign.global_position + Vector2(0, -150)
	await _shot(out, "bar_open_sign")
	cam.zoom = Vector2(0.75, 0.75)
	cam.global_position = tv.room_to_world(Vector2(1750, 260))
	await _shot(out, "bar_open_wide")
	cam.rotation = 0.0
	cam.global_position = tv.room_to_world(Vector2(1750, 260))
	await _shot(out, "bar_open_wide_unrot")
	tree.quit()
