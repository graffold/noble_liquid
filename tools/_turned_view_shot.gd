# tools/_turned_view_shot.gd — checks + screenshots for the turned taproom (TaproomView:
# camera turns 90° while open; World/Taproom is turned so the taps are on the EAST wall).
# Loads the "Taproom test" save (slot index 4) READ-ONLY (active_slot = -1 before
# enter_taproom, which autosaves), then prints CHECK lines and saves:
#   closed.png   normal view: taps / lane / bar as one strip on the east wall
#   swing.png    halfway through the 90° swing
#   open.png     turned view (east wall at the top) with guests at the bar + a table
#   closed_again.png after leave_taproom
# Windowed:  godot --path . res://tools/_turned_view_shot.tscn -- <out_dir>
extends Node

const SLOT := 4
var _out := "user://"
var _fails := 0

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := _out.path_join(name)
	img.save_png(p)
	print("saved ", p)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

func _near(a: Vector2, b: Vector2, tol := 2.0) -> bool:
	return a.distance_to(b) <= tol

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1          # never write the test save
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := tree.current_scene
	var tv = get_node("/root/TaproomView")
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as Node2D
	var room := main.get_node("World/Taproom") as Node2D

	# ── layout: the old back-bar frame now lands on the east wall ──
	var t1 := room.get_node("TapHandle1") as Node2D
	_check("tap 1 on the east wall", _near(t1.global_position, Vector2(1950, 95)), "at %s" % t1.global_position)
	var gs := room.get_node("GlassStorage") as Node2D
	_check("glass storage on the north wall", _near(gs.global_position, Vector2(1600, 42), 3.0) and str(gs.get("facing")) == "east",
			"at %s facing %s" % [gs.global_position, gs.get("facing")])
	var dw := room.get_node("Dishwasher") as Node2D
	_check("glass sink at the lane's north end", _near(dw.global_position, Vector2(1880, 40), 3.0), "at %s" % dw.global_position)
	var on_tap := 0
	for t in get_tree().get_nodes_in_group("tap_handles"):
		var ts = t.get("tap_slot")
		if ts != null and ts.get("connected_keg") != null:
			on_tap += 1
	_check("saved kegs reconnected to the moved taps", on_tap >= 2, "%d taps have kegs" % on_tap)
	_check("closed view uses small side taps", t1.call("_bb_small") == true)
	var art := gs.get_node_or_null("StorageArt")
	_check("glass shelf shows its front while closed", art != null and str(art.call("_facing")) == "south",
			"facing on screen %s" % (art.call("_facing") if art else "?"))

	player.global_position = Vector2(1700, 330)
	pm.camera.reset_smoothing()
	await _frames(20)
	await _shot("closed.png")

	gm.enter_taproom()
	await get_tree().create_timer(TaproomView.SWING_SEC * 0.5).timeout
	await _shot("swing.png")
	await get_tree().create_timer(TaproomView.SWING_SEC + TaproomView.LIGHTS_UP_SEC + 0.4).timeout
	_check("turned after open", absf(tv.angle - PI * 0.5) < 0.001 and tv.turned)
	_check("open view uses the full back-bar bays", t1.call("_bb_small") == false)
	_check("glass shelf shows its side while open", art != null and str(art.call("_facing")) == "east")

	# ── pour / serve split survives the turn ──
	var cust_scene: PackedScene = load("res://scenes/taproom/customer_base.tscn")
	var stool := room.to_global(Vector2(1452, 258))          # bar seat 2
	var c := cust_scene.instantiate() as Node2D
	main.add_child(c)
	c.setup(0, 0)
	c.global_position = stool
	c.set("is_bar_seat", true)
	c.process_mode = Node.PROCESS_MODE_DISABLED
	var serve_spot := room.to_global(Vector2(1452, 190))
	var pour_spot := room.to_global(Vector2(1475, 130))
	var probe := Node2D.new()
	main.add_child(probe)
	probe.global_position = serve_spot
	_check("can serve a stool from the bar side", c.player_in_serve_reach(probe) == true)
	probe.global_position = pour_spot
	_check("can't serve from the tap side", c.player_in_serve_reach(probe) == false)
	probe.queue_free()
	player.global_position = pour_spot
	await _frames(12)
	_check("standing at tap 2 reaches its pour zone", room.get_node("TapHandle2").get("_player_nearby") == true)

	# a few frozen guests for the shot: stools 4 + 6, a party at table 2
	for p in [Vector2(1572, 258), Vector2(1692, 258), Vector2(1616, 340), Vector2(1684, 340), Vector2(1650, 306)]:
		var g := cust_scene.instantiate() as Node2D
		main.add_child(g)
		g.setup(1 + randi() % 3, 0)
		g.global_position = room.to_global(p)
		g.process_mode = Node.PROCESS_MODE_DISABLED
		g.rotation = tv.angle
		g.add_to_group("_test_guest")
	c.rotation = tv.angle
	player.global_position = room.to_global(Vector2(1600, 160))
	await _frames(30)
	await _shot("open.png")

	c.queue_free()
	for g in get_tree().get_nodes_in_group("_test_guest"):
		g.queue_free()
	gm.leave_taproom()
	await get_tree().create_timer(TaproomView.DIM_IN_SEC + TaproomView.SWING_SEC + TaproomView.LIGHTS_UP_SEC + 0.4).timeout
	_check("back to normal", absf(tv.angle) < 0.001 and not tv.turned and not pm.camera.top_level)
	_check("small taps again after closing", t1.call("_bb_small") == true)
	player.global_position = Vector2(1700, 330)
	await _frames(20)
	await _shot("closed_again.png")
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()
