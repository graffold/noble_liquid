# tools/_add_taps_test.gd — add taps on the back / east / west walls through TapLayout,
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
	var back: Node2D = await _place(main, Vector2(1428, 90))
	var east: Node2D = await _place(main, Vector2(1985, 300))
	var east2: Node2D = await _place(main, Vector2(1985, 350))
	var west: Node2D = await _place(main, Vector2(1365, 150))
	var dup = await _place(main, Vector2(1985, 300))      # same spot again → blocked
	print("[taps] after: taps=", get_tree().get_nodes_in_group("tap_handles").size(), " handles left=", fi.in_storage("tap_handle"),
		" money=", get_node("/root/EconomyManager").money)
	# a keg into the east-wall tap
	if east:
		var slot = east.get_node("TapSlot")
		for k in get_tree().get_nodes_in_group("beer_kegs"):
			if not bool(k.is_on_tap) and k.state == BeerKeg.KegState.FULL:
				k.global_position = slot.global_position
				print("[taps] keg into east tap: ", slot.snap_loose_keg(k))
				break
		var pl := main.find_child("Player", true, false) as Node2D
		pl.global_position = east.get_node("InteractZone").global_position if east.get_node_or_null("InteractZone") else east.global_position + Vector2(-40, 0)
		await _frames(6)
		print("[taps] player at east tap: nearby=", east.get("_player_nearby"), " nearest=", east._is_nearest_tap(),
			" has keg=", slot.connected_keg != null)
		east.call("_open_pour_minigame")
		await _frames(4)
		print("[taps] pour minigame open=", east.get("_minigame") != null)
		if east.get("_minigame") != null:
			east._minigame.queue_free()
			east._minigame = null
		east.set("_is_pouring", true)
		east.queue_redraw()
	await _shot(out, "taps_east", Vector2(1960, 300), 6.0)
	if east:
		east.set("_is_pouring", false)
	await _shot(out, "taps_west", Vector2(1400, 150), 5.0)
	await _shot(out, "taps_back", Vector2(1500, 110), 3.0)
	# reload: added taps come back
	main = await _load_main()
	var names := []
	for t in get_tree().get_nodes_in_group("tap_handles"):
		names.append("%s(%s)" % [t.name, t.get("bb_facing")])
	print("[taps] after reload: ", names)
	get_tree().quit()
