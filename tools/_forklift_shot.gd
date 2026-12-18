# tools/_forklift_shot.gd — Blender forklift + pallet jack (user 12-03).
#   • forklift: player seated (Driver sprite), pallet picked up ON the forks (back edge at
#     the carriage face, lifted), draw order by heading, z restored on drop
#   • pallet jack: lift a pallet, draw order by heading, player z
#   • the open taproom's turned view
# Loads the "Taproom test" save (slot index 4) READ-ONLY (active_slot = -1).
# Windowed:  godot --path . res://tools/_forklift_shot.tscn -- <out_dir>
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

## Move a pallet for the test (AnimatableBody2D + sync_to_physics would snap it back).
func _place(p: Node2D, pos: Vector2, rot: float) -> void:
	p.set("sync_to_physics", false)
	p.global_position = pos
	p.rotation = rot
	await get_tree().physics_frame
	await get_tree().physics_frame
	p.global_position = pos
	p.rotation = rot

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
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as Node2D
	var fl := main.find_child("Forklift1", true, false) as Node2D
	_check("forklift uses the Blender art", fl.get("_art") != null and fl.get_node_or_null("ForkliftBody") == null)

	# open floor to work in: clear the other pallets out of the way of the test pallet
	var pal := main.find_child("Pallet1", true, false) as Node2D
	var spot := pal.global_position + Vector2(0, 60)   # logistics area, clear of the neighbours
	await _place(pal, spot, 0.0)

	# ── forklift ── (park the jack out of the way first)
	var jk0 := tree.get_first_node_in_group("pallet_jacks") as Node2D
	if jk0:
		jk0.global_position = Vector2(1500, 1000)
	fl.global_position = spot + Vector2(0, fl.FORK_DISTANCE)
	fl.rotation = 0.0
	pm._enter_forklift(fl)
	await _frames(10)
	var cam := get_viewport().get_camera_2d()
	if cam:
		cam.zoom = Vector2(2.2, 2.2)
	await _frames(10)
	var drv := fl.get("_driver") as Sprite2D
	_check("driver visible while driving", drv != null and drv.visible and drv.texture != null)
	await _shot("fl_empty_up.png")
	print("pallet at ", pal.global_position, " forklift at ", fl.global_position)
	fl.interact_fork()
	await _wait(0.5)
	_check("picked the pallet up", fl.get("carried_pallet") == pal)
	var back_d: float = (pal.global_position - fl.global_position).dot(Vector2.UP) - pal.call("_pd") * 0.5
	_check("pallet back edge at the carriage face (not over the truck)", absf(back_d - fl.CARRIAGE_FACE) < 12.0, "back edge %.1f px from centre" % back_d)
	var art = fl.get("_art")
	var zb: int = art.sprite("back").z_index + fl.z_index
	_check("forks up: pallet drawn behind the body", pal.z_index < zb, "pallet z %d, body z %d" % [pal.z_index, zb])
	await _shot("fl_carry_up.png")
	for deg in [45, 90, 135, 180, 225, 270, 315]:
		fl.rotation = deg_to_rad(deg)
		fl.drive(0.0, 0.0, 0.016)
		await _frames(6)
		await _shot("fl_carry_%03d.png" % deg)
		if deg == 180:
			zb = art.sprite("back").z_index + fl.z_index
			_check("forks down: pallet drawn in front of the body", pal.z_index > zb, "pallet z %d, body z %d" % [pal.z_index, zb])
	fl.rotation = 0.0
	fl.drive(0.0, 0.0, 0.016)
	await _frames(4)
	fl.interact_fork()           # set it down
	await _wait(0.4)
	_check("dropped", fl.get("carried_pallet") == null)
	_check("pallet z restored after the drop", pal.z_index == 0, "z %d" % pal.z_index)
	pm._exit_forklift()
	await _frames(10)
	_check("driver hidden after getting out", not drv.visible)
	await _shot("fl_parked.png")

	# ── pallet jack ──
	var jack := tree.get_first_node_in_group("pallet_jacks") as Node2D
	_check("pallet jack uses the Blender art", jack != null and jack.get("_art") != null and jack.get_node_or_null("JackBody") == null)
	fl.global_position = Vector2(1880, 900)
	for h in [Vector2.UP, Vector2.DOWN, Vector2.RIGHT]:
		await _place(pal, spot, 0.0 if h.x == 0.0 else PI * 0.5)
		player.global_position = spot - h * (jack.GRIP_DIST + jack.PALLET_CENTER)
		jack.global_position = player.global_position + h * jack.GRIP_DIST
		await _frames(3)
		pm._grab_jack(jack)
		jack.heading = h
		jack._apply_pose()
		await _frames(3)
		var ok: bool = jack.try_lift()
		await _wait(0.4)
		_check("jack lifted the pallet (%s)" % str(h), ok and jack.get("attached_pallet") == pal)
		var jb: int = jack.get("_art").sprite("body").z_index + jack.z_index
		if h == Vector2.UP:
			_check("jack forks up: pallet behind the jack body, player in front", pal.z_index < jb and player.z_index > jb,
					"pallet %d body %d player %d" % [pal.z_index, jb, player.z_index])
		if h == Vector2.DOWN:
			_check("jack forks down: pallet in front of the jack body", pal.z_index > jb, "pallet %d body %d" % [pal.z_index, jb])
		await _frames(4)
		await _shot("jack_%s.png" % ("up" if h == Vector2.UP else ("down" if h == Vector2.DOWN else "right")))
		jack.lower_pallet()
		pm._release_jack()
		await _frames(4)
	_check("jack: pallet + player z restored", pal.z_index == 0 and player.z_index == 0, "pallet %d player %d" % [pal.z_index, player.z_index])

	# ── turned (open taproom) view ──
	var gm = get_node("/root/GameManager")
	player.global_position = Vector2(1650, 330)
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.3)
	var tl = main.get_node("World/TaproomLights")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	fl.global_position = spot + Vector2(0, fl.FORK_DISTANCE)
	fl.rotation = 0.0
	await _place(pal, spot, 0.0)
	pm._enter_forklift(fl)
	await _frames(6)
	fl.interact_fork()
	await _wait(0.5)
	fl.rotation = deg_to_rad(30)
	fl.drive(0.0, 0.0, 0.016)
	await _frames(10)
	var tv = get_node("/root/TaproomView")
	var want: int = posmod(int(round((fl.rotation - float(tv.angle)) / HeadingArt.STEP)), 32)
	_check("turned view: frame picked by the on-screen heading", art.frame_index() == want, "frame %d want %d" % [art.frame_index(), want])
	await _shot("fl_turned.png")
	fl.rotation = 0.0
	fl.drive(0.0, 0.0, 0.016)
	await _frames(4)
	fl.interact_fork()
	pm._exit_forklift()
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()
