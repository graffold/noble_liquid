# tools/_twelve_taps_test.gd — fill the back wall to 12 taps through TapLayout
# load a keg into a side tap, stand at it, then reload the scene and check they respawn.
# Taproom test save, read-only:  godot --path . res://tools/_add_taps_test.tscn -- <out_dir>
extends Node

const SLOT := 4

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(out: String, nm: String, at: Vector2, zoom: float) -> void:
	var cam := Camera2D.new()
	get_tree().current_scene.add_child(cam)
	cam.global_position = at
	cam.zoom = Vector2(zoom, zoom)
	cam.make_current()
	await _frames(6)
	get_tree().root.get_texture().get_image().save_png(out + nm + ".png")
	cam.queue_free()
	print("[taps] shot ", nm)

func _load_main() -> Node:
	var tree := get_tree()
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := tree.current_scene
	if main.has_method("_apply_mode_lighting"):
		main._apply_mode_lighting(true)
	return main

func _place(main: Node, near: Vector2) -> Node2D:
	var s: Dictionary = TapLayout.best_slot(main, near)
	print("[taps] slot near ", near, " -> ", s.get("pos"), " ", s.get("facing"), " ok=", s.get("ok"), " ", s.get("why", ""))
	if s.is_empty() or not s["ok"]:
		return null
	var tl := TapLayout.new()
	main.get_node("World").add_child(tl)
	tl._slot = s
	tl._try_place()
	await _frames(3)
	var fm = get_node("/root/FixtureMover")
	var nm: String = str(fm.added_taps.back()["name"])
	return main.get_node("World/Taproom/" + nm)

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1            # read-only from here
	get_node("/root/GameManager").is_new_game = false
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	var main: Node = await _load_main()
	get_node("/root/EconomyManager").money = 5000.0
	var fi = get_node("/root/FloorInventory")
	print("[taps] start: taps=", get_tree().get_nodes_in_group("tap_handles").size(), " handles=", fi.in_storage("tap_handle"),
		" reason='", TapLayout.cant_add_reason(main), "'")
	get_node("/root/FloorInventory").add_to_storage("tap_handle", 8)
	var slots := TapLayout.all_slots(main)
	print("[taps] back-wall slots: ", slots.size(), " first x=", slots[0]["pos"].x, " last x=", slots[-1]["pos"].x)
	for s in slots:
		await _place(main, TapLayout.footprint(s["pos"], s["facing"]).get_center())
	print("[taps] total taps=", get_tree().get_nodes_in_group("tap_handles").size())
	var sign := main.get_node("World/Taproom/BarSign") as Node2D
	print("[taps] sign at ", sign.global_position)
	await _shot(out, "twelve", Vector2(1680, 150), 1.9)
	await _shot(out, "twelve_sign", Vector2(1420, 80), 5.0)
	# reload: added taps come back
	main = await _load_main()
	var names := []
	for t in get_tree().get_nodes_in_group("tap_handles"):
		names.append("%s(%s)" % [t.name, t.get("bb_facing")])
	print("[taps] after reload: ", names)
	get_tree().quit()
