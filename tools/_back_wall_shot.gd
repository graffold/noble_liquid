# tools/_back_wall_shot.gd — the taproom back wall in the OPEN (turned) view (user 12-03):
# wall face per bar style, hidden while closed, solid (player stops at the floor line),
# and the wall decor (posters / logo sign / chalkboard).
# Loads the "Taproom test" save (slot index 4) READ-ONLY (active_slot = -1).
# Windowed:  godot --path . res://tools/_back_wall_shot.tscn -- <out_dir>
extends Node

const SLOT := 4
var _out := "user://"
var _fails := 0

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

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
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as CharacterBody2D
	var wall := main.get_node_or_null("World/Taproom/TaproomBackWall") as Node2D
	_check("back wall exists", wall != null)
	_check("closed: wall face hidden", not wall.get_node("WallFace").visible)

	player.global_position = Vector2(1650, 330)
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.3)
	var tl = main.get_node("World/TaproomLights")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	_check("open: wall face shown", wall.get_node("WallFace").visible)
	# walk east (screen up) into the wall: the player must stop at the floor line
	player.global_position = Vector2(1880, 560)
	await _frames(3)
	for i in 60:
		player.move_and_collide(Vector2(4, 0))
	var room := main.get_node("World/Taproom") as Node2D
	var ry: float = room.to_local(player.global_position).y
	_check("player stops in front of the wall", ry > TaproomBackWall.FLOOR_LINE - 4.0, "player room y %.1f (floor line %.0f)" % [ry, TaproomBackWall.FLOOR_LINE])
	for p in [Vector2(1900, 250), Vector2(1900, 560), Vector2(1900, 880)]:
		player.global_position = p
		pm.camera.reset_smoothing()
		await _frames(25)
		await _shot("wall_open_%d.png" % int(p.y))
	var style0: String = str(gm.bar_style)
	player.global_position = Vector2(1900, 250)
	await _frames(20)
	for st in ["rustic", "industrial", "pub", "modern", "deco", "barrel"]:
		gm.bar_style = st
		gm.bar_style_changed.emit(st)
		await _frames(6)
		await _shot("wall_style_%s.png" % st)
	gm.bar_style = style0
	gm.bar_style_changed.emit(style0)
	gm.leave_taproom()
	await _wait(TaproomView.DIM_IN_SEC + TaproomView.SWING_SEC + TaproomView.LIGHTS_UP_SEC + 0.4)
	_check("closed again: wall face hidden", not wall.get_node("WallFace").visible)
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()
