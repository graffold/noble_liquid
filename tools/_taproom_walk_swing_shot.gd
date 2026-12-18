# tools/_taproom_walk_swing_shot.gd — step 3 of the turned taproom (TaproomView):
#   * opening: the room lights come on one by one (TaproomLights.play_lights_up)
#   * walking out to the brewery while open swings the view back (and in again),
#     and a held direction keeps its way through the swing (input_angle)
#   * the walk-in cold room counts as brewery
# Loads the "Taproom test" save (slot index 4) READ-ONLY (active_slot = -1).
# Windowed:  godot --path . res://tools/_taproom_walk_swing_shot.tscn -- <out_dir>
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
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := tree.current_scene
	var gm = get_node("/root/GameManager")
	var tv = get_node("/root/TaproomView")
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as Node2D
	var tl = main.get_node("World/TaproomLights")

	# ── opening: lights in order ──
	player.global_position = Vector2(1650, 330)
	await _frames(10)
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.05)
	_check("light-up starts after the swing", tl.intro_playing())
	await _wait(0.25)
	await _shot("lights_1_taps.png")
	await _wait(0.45)
	await _shot("lights_2_bar.png")
	await _wait(0.7)
	await _shot("lights_3_tables.png")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	_check("light-up finishes", not tl.intro_playing(), "%.1f s after" % ((Time.get_ticks_msec() - t0) / 1000.0))
	await _frames(10)
	await _shot("lights_4_done.png")
	_check("turned while in the taproom", tv.turned)

	# ── walk out west (screen DOWN while turned) ──
	player.global_position = Vector2(1260, 470)
	await _frames(30)
	var y0 := player.global_position.y
	Input.action_press("move_down")
	var crossed := false
	var swing_shot := false
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2500:
		await _frames(1)
		if not swing_shot and tv.angle > 0.2 and tv.angle < 1.3:
			swing_shot = true
			await _shot("walk_out_swing.png")
		if not tv.turned and absf(tv.angle) < 0.001:
			crossed = true
			break
	_check("walking west into the brewery swings the view back", crossed, "x=%.0f" % player.global_position.x)
	await _wait(0.35)
	var p1 := player.global_position
	_check("held key keeps walking WEST through the swing", p1.x < 1100.0 and absf(p1.y - y0) < 30.0, "at %s (start y %.0f)" % [p1, y0])
	Input.action_release("move_down")
	await _frames(5)
	_check("input angle catches up once let go", absf(tv.input_angle) < 0.001)
	await _shot("walk_out_done.png")

	# ── walk back in east (screen RIGHT now) ──
	Input.action_press("move_right")
	crossed = false
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2500:
		await _frames(1)
		if tv.turned and absf(tv.angle - PI * 0.5) < 0.001:
			crossed = true
			break
	await _wait(0.3)
	var p2 := player.global_position
	_check("walking back in turns the view again", crossed, "x=%.0f" % p2.x)
	_check("held key keeps walking EAST through the swing", p2.x > 1200.0 and absf(p2.y - y0) < 30.0, "at %s" % p2)
	Input.action_release("move_right")
	await _frames(20)
	await _shot("walk_in_done.png")

	# ── the walk-in cold room is brewery ──
	player.global_position = Vector2(1260, 200)
	await _wait(0.9)
	_check("standing in the walk-in = normal view", not tv.turned and absf(tv.angle) < 0.001)
	player.global_position = Vector2(1650, 330)
	await _wait(0.9)
	_check("back in the taproom = turned", tv.turned)

	# ── no flapping on the line ──
	player.global_position = Vector2(1150, 470)
	await _wait(0.9)
	var a: bool = tv.turned
	player.global_position = Vector2(1160, 470)
	await _wait(0.3)
	player.global_position = Vector2(1140, 470)
	await _wait(0.3)
	_check("standing on the line doesn't flip back and forth", tv.turned == a)

	gm.leave_taproom()
	await _wait(TaproomView.DIM_IN_SEC + TaproomView.SWING_SEC + TaproomView.LIGHTS_UP_SEC + 0.4)
	_check("closing: normal view", not tv.turned and absf(tv.angle) < 0.001 and not tl.intro_playing())
	player.global_position = Vector2(1650, 330)
	await _wait(0.6)
	_check("closed: walking into the taproom doesn't turn", not tv.turned)
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()
