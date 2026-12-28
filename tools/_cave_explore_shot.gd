# tools/_cave_explore_shot.gd — fog of war, the pickaxe swing, bloom clues, the
# Echo Fork's rings and dial (user 12-28). Never saves.
#   godot --path . res://tools/_cave_explore_shot.tscn -- <out_dir>
extends Node

var _out := "user://"

func _snap(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(file))

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	var tree := get_tree()
	var cs = get_node("/root/CaveState")
	var inv = get_node("/root/CraftingInventory")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	inv.add("echo_fork_fine", 1)
	inv.add("iron_pickaxe", 1)
	inv.add("iron_ore", 1)
	await tree.process_frame
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	reparent(tree.root)
	tree.change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await tree.process_frame
	var ctrl = tree.get_first_node_in_group("pad_right_stick_camera")
	var player = tree.current_scene.find_child("Player", true, false)
	var pm = get_node("/root/PlayerMover")
	var row: int = cs.ENTRY_ROW
	for ch in player.get_children():
		if ch is Camera2D:
			ch.position_smoothing_enabled = false
	# 1 — walking up the haulage way
	for z in range(cs.HAULAGE_LO, cs.HAULAGE_LO + 5):
		player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(Vector3i(cs.F1X + 2, row, z)))
		await _wait(0.1)
	await _wait(1.0)
	await _snap("1_fog.png")
	# 2 — the swing: raised, landing, chips
	var swing = ctrl._pick_swing
	for z in range(cs.HAULAGE_LO + 4, cs.HAULAGE_HI):
		var rock: Dictionary = cs.get_cell(cs.F1X + 3, row, z)
		if cs.is_hollow(cs.F1X + 2, row, z) and int(rock.get("hits_required", 0)) >= 3 and int(rock["hardness"]) <= 1:
			player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(Vector3i(cs.F1X + 2, row, z))) + Vector2(14, 0)
			break
	pm.last_facing = Vector2.RIGHT
	await _wait(0.4)
	swing._begin(false)
	while swing._phase != swing.STRIKE:
		await tree.process_frame
	await _snap("2_raised.png")
	while swing.is_swinging():
		await tree.process_frame
	swing._begin(true)
	swing._clean = true
	while swing._phase != swing.RECOVER:
		await tree.process_frame
	await _wait(0.06)
	await _snap("3_landed.png")
	await _wait(0.8)
	# 3 — bloom near the starter cavern's way in, down a tunnel that passes it
	var cav: Dictionary = {}
	for c in cs._cavern_defs():
		if int(c["row"]) == row and not bool(c.get("grotto", false)):
			cav = c
			break
	var e: Vector3i = cav["entrance"]
	var mid := Vector3i((cav["lo"].x + cav["hi"].x) / 2, row, (cav["lo"].z + cav["hi"].z) / 2)
	var out := Vector3i(signi(e.x - mid.x), 0, 0) if absi(e.x - mid.x) > absi(e.z - mid.z) else Vector3i(0, 0, signi(e.z - mid.z))
	for i in range(3, 0, -1):   # any further and this seed walks out of the cave mouth
		var c := e + out * i
		cs.force_hollow(c)
		ctrl._on_cell_changed(c.x, c.y, c.z)
		player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(c))
		await _wait(0.1)
	await _wait(0.8)
	await _snap("4_bloom.png")
	# 4 — the fork: yeast, iron
	await _wait(3.0)   # the toast goes
	ctrl.strike_echo_fork()
	await _wait(0.5)
	await _snap("5_echo_ring.png")
	await _wait(2.5)
	await _snap("6_echo_yeast.png")
	cs.explore.tune("iron_ore")
	ctrl.strike_echo_fork()
	await _wait(1.6)
	await _snap("7_echo_iron.png")
	ctrl.open_echo_menu()
	for i in 5:
		await tree.process_frame
	await _snap("8_dial.png")
	tree.quit()
