# tools/_cooler_turned_shot.gd — taproom OPEN, player walks into the walk-in cooler:
# the view must STAY turned (user 12-08) and the kegs / shelves must read right.
#   godot --path . res://tools/_cooler_turned_shot.tscn -- <out_dir> [slot]
extends Node

var fails := 0

func _check(ok: bool, what: String) -> void:
	print("[cool] CHECK %s: %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1

func _shot(out: String, name: String) -> void:
	for i in range(8):
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png(out + name + ".png")
	print("[cool] shot ", name)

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
	var gm = get_node("/root/GameManager")
	var tv = get_node("/root/TaproomView")
	var sg = get_node("/root/SiteGrid")
	var pm = get_node("/root/PlayerMover")
	var player := pm.get("player") as Node2D
	var cold: Rect2 = sg.cold_box_rect()
	print("[cool] cold box ", cold)
	# stand in the taproom, open up
	player.global_position = Vector2(1500, 300)
	if not gm.is_taproom_mode():
		gm.enter_taproom()
	await tree.create_timer(3.0).timeout
	_check(bool(tv.turned), "open taproom is turned")
	# walk into the cooler (middle of the box)
	player.global_position = cold.get_center()
	await tree.create_timer(1.5).timeout
	_check(bool(tv.turned), "still turned inside the walk-in cooler")
	await _shot(out, "cooler_open_inside")
	player.global_position = cold.position + Vector2(40, 40)
	await tree.create_timer(1.5).timeout
	_check(bool(tv.turned), "still turned in the cooler's far (west) corner")
	await _shot(out, "cooler_open_corner")
	# out the south door into the brewery → back to the brewery view
	player.global_position = Vector2(cold.position.x + 40, cold.end.y + 120)
	await tree.create_timer(1.5).timeout
	_check(not bool(tv.turned), "brewery floor (outside the cooler, west of the line) swings back")
	print("[cool] CHECKS DONE fails=%d" % fails)
	tree.quit()
